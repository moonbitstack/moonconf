// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A value as it was written, before references are resolved.
priv enum Raw {
  Null
  Bool(Bool)
  Number(String)
  Str(String)
  Arr(Array[Item])
  Obj(Array[(String, Item)])
  Concat(Array[Item])
  Ref(String, Bool)
  Space
  Fallback(Item, Item)
}

///|
priv struct Item {
  raw : Raw
  at : At
}

///|
fn is_space(c : Int32) -> Bool {
  c == ' '.to_int() || c == '\t'.to_int() || c == '\f'.to_int()
}

///|
fn is_break(c : Int32) -> Bool {
  c == '\n'.to_int() || c == '\r'.to_int()
}

///|
fn is_key_end(c : Int32) -> Bool {
  c == '.'.to_int() ||
  c == '='.to_int() ||
  c == ':'.to_int() ||
  c == '+'.to_int() ||
  c == '{'.to_int() ||
  c == '}'.to_int() ||
  c == '['.to_int() ||
  c == ']'.to_int() ||
  c == ','.to_int() ||
  c == '#'.to_int() ||
  c == '"'.to_int() ||
  is_space(c) ||
  is_break(c)
}

///|
priv struct Parser {
  src : StringView
  read : (String, String) -> String?
  depth : Int32
  mut i : Int32
}

///|
fn Parser::at(self : Parser, index : Int32) -> Int32 {
  if index < self.src.length() {
    self.src.at(index).to_int()
  } else {
    -1
  }
}

///|
fn Parser::here(self : Parser) -> Int32 {
  self.at(self.i)
}

///|
fn Parser::spot(self : Parser, index : Int32) -> At {
  let mut line = 1
  let mut column = 1
  let mut i = 0
  while i < index && i < self.src.length() {
    if self.src.at(i).to_int() == 0x0A {
      line += 1
      column = 1
    } else {
      column += 1
    }
    i += 1
  }
  { at: index, line, column, }
}

///|
fn Parser::idle(self : Parser) -> Unit {
  while true {
    let c = self.here()
    if is_space(c) || is_break(c) || c == ','.to_int() {
      self.i += 1
      continue
    }
    if c == '#'.to_int() {
      while self.here() != -1 && !is_break(self.here()) {
        self.i += 1
      }
      continue
    }
    if c == '/'.to_int() && self.at(self.i + 1) == '/'.to_int() {
      while self.here() != -1 && !is_break(self.here()) {
        self.i += 1
      }
      continue
    }
    return
  }
}

///|
fn Parser::string(self : Parser) -> String raise Refused {
  let start = self.i
  if self.here() == '"'.to_int() &&
    self.at(self.i + 1) == '"'.to_int() &&
    self.at(self.i + 2) == '"'.to_int() {
    self.i += 3
    let out = StringBuilder()
    while true {
      if self.i >= self.src.length() {
        raise Unclosed(at=self.spot(start), got="\"\"\"")
      }
      if self.here() == '"'.to_int() {
        let mut run = 0
        while self.at(self.i + run) == '"'.to_int() {
          run += 1
        }
        if run >= 3 {
          for _ in 0..<(run - 3) {
            out.write_char('"')
          }
          self.i += run
          return out.to_string()
        }
        for _ in 0..<run {
          out.write_char('"')
        }
        self.i += run
        continue
      }
      out.write_char(self.here().unsafe_to_char())
      self.i += 1
    }
  }
  self.i += 1
  let out = StringBuilder()
  while true {
    let c = self.here()
    if c == -1 || is_break(c) {
      raise Unclosed(at=self.spot(start), got="\"")
    }
    if c == '"'.to_int() {
      self.i += 1
      return out.to_string()
    }
    if c == '\\'.to_int() {
      let next = self.at(self.i + 1)
      match next {
        0x6E => out.write_char('\n')
        0x74 => out.write_char('\t')
        0x72 => out.write_char('\r')
        0x62 => out.write_char('\u{08}')
        0x66 => out.write_char('\u{0C}')
        0x22 => out.write_char('"')
        0x5C => out.write_char('\\')
        0x2F => out.write_char('/')
        0x75 => {
          let mut value = 0
          let mut k = 0
          while k < 4 {
            let digit = hex(self.at(self.i + 2 + k))
            match digit {
              Some(digit) => value = value * 16 + digit
              None => raise Unclosed(at=self.spot(self.i), got="\\u")
            }
            k += 1
          }
          out.write_char(value.unsafe_to_char())
          self.i += 4
        }
        _ => {
          out.write_char('\\')
          out.write_char(next.unsafe_to_char())
        }
      }
      self.i += 2
      continue
    }
    out.write_char(c.unsafe_to_char())
    self.i += 1
  }
  out.to_string()
}

///|
fn hex(c : Int32) -> Int32? {
  if c >= '0'.to_int() && c <= '9'.to_int() {
    Some(c - '0'.to_int())
  } else if c >= 'a'.to_int() && c <= 'f'.to_int() {
    Some(c - 'a'.to_int() + 10)
  } else if c >= 'A'.to_int() && c <= 'F'.to_int() {
    Some(c - 'A'.to_int() + 10)
  } else {
    None
  }
}

///|
fn Parser::key(self : Parser) -> Array[String] raise Refused {
  let parts = []
  let segment : Array[String] = []
  while true {
    let gap_start = self.i
    while is_space(self.here()) {
      self.i += 1
    }
    let gap = self.src[gap_start:self.i].to_owned()
    let token = if self.here() == '"'.to_int() {
      self.string()
    } else {
      let start = self.i
      while self.here() != -1 && !is_key_end(self.here()) {
        self.i += 1
      }
      if self.i == start {
        raise Unexpected(at=self.spot(self.i), got=self.describe_here())
      }
      self.src[start:self.i].to_owned()
    }
    if !segment.is_empty() {
      segment.push(gap)
    }
    segment.push(token)
    let mut probe = self.i
    while probe < self.src.length() && is_space(self.src.at(probe).to_int()) {
      probe += 1
    }
    let next = if probe < self.src.length() {
      self.src.at(probe).to_int()
    } else {
      -1
    }
    if next == '.'.to_int() {
      parts.push(segment.join(""))
      segment.clear()
      self.i = probe + 1
      continue
    }
    if next == -1 || is_key_end(next) {
      parts.push(segment.join(""))
      return parts
    }
  }
  parts
}

///|
fn Parser::describe_here(self : Parser) -> String {
  let c = self.here()
  if c == -1 {
    "the end"
  } else if is_break(c) {
    "a line ending"
  } else {
    c.unsafe_to_char().to_string()
  }
}

///|
fn Parser::peek_after_spaces(self : Parser) -> Int32 {
  let mut i = self.i
  while i < self.src.length() && is_space(self.src.at(i).to_int()) {
    i += 1
  }
  self.at(i)
}

///|
fn Parser::peek_sign(self : Parser) -> Int32 {
  let mut i = self.i
  while i < self.src.length() && is_space(self.src.at(i).to_int()) {
    i += 1
  }
  if i < self.src.length() && self.src.at(i).to_int() == '+'.to_int() {
    return self.at(i + 1)
  }
  -1
}

///|
fn Parser::describe_path(self : Parser, path : Array[String]) -> String {
  ignore(self)
  path.join(".")
}

///|
fn Parser::idle_after_key(self : Parser) -> Unit {
  while is_space(self.here()) {
    self.i += 1
  }
}

///|
fn is_number(text : String) -> Bool {
  let view = text[:]
  if view.length() == 0 {
    return false
  }
  let mut i = 0
  if view.at(0).to_int() == '-'.to_int() || view.at(0).to_int() == '+'.to_int() {
    i = 1
  }
  let mut digits = 0
  while i < view.length() {
    let c = view.at(i).to_int()
    if c >= '0'.to_int() && c <= '9'.to_int() {
      digits += 1
      i += 1
      continue
    }
    if c == '.'.to_int() ||
      c == 'e'.to_int() ||
      c == 'E'.to_int() ||
      c == '-'.to_int() ||
      c == '+'.to_int() {
      i += 1
      continue
    }
    return false
  }
  digits > 0
}

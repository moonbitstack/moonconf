// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct P {
  src : StringView
  ctx : Context
  source : String
  depth : Int32
  mut i : Int32
}

///|
fn is_space(c : Int32) -> Bool {
  c == ' '.to_int() ||
  c == '\t'.to_int() ||
  c == '\r'.to_int() ||
  c == '\n'.to_int()
}

///|
fn is_name_start(c : Int32) -> Bool {
  (c >= 'a'.to_int() && c <= 'z'.to_int()) ||
  (c >= 'A'.to_int() && c <= 'Z'.to_int()) ||
  c == '_'.to_int()
}

///|
fn is_name_part(c : Int32) -> Bool {
  is_name_start(c) ||
  (c >= '0'.to_int() && c <= '9'.to_int()) ||
  c == '-'.to_int()
}

///|
fn P::at(self : P, index : Int32) -> Int32 {
  if index < self.src.length() {
    self.src.at(index).to_int()
  } else {
    -1
  }
}

///|
fn P::here(self : P) -> Int32 {
  self.at(self.i)
}

///|
fn P::spot(self : P, index : Int32) -> At {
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
fn P::error(self : P, index : Int32) -> Refused {
  let c = self.at(index)
  if c == -1 {
    Unclosed(at=self.spot(index), got="the text")
  } else {
    Unexpected(at=self.spot(index), got=c.unsafe_to_char().to_string())
  }
}

///|
/// Past whitespace and comments.
fn P::space(self : P) -> Unit {
  while true {
    if is_space(self.here()) {
      self.i += 1
      continue
    }
    if self.here() == '#'.to_int() ||
      (self.here() == '/'.to_int() && self.at(self.i + 1) == '/'.to_int()) {
      while self.here() != -1 && self.here() != '\n'.to_int() {
        self.i += 1
      }
      continue
    }
    if self.here() == '/'.to_int() && self.at(self.i + 1) == '*'.to_int() {
      self.i += 2
      while self.here() != -1 &&
            !(self.here() == '*'.to_int() && self.at(self.i + 1) == '/'.to_int()) {
        self.i += 1
      }
      self.i += 2
      continue
    }
    return
  }
}

///|
fn P::name(self : P) -> String raise Refused {
  let from = self.i
  if !is_name_start(self.here()) {
    raise self.error(self.i)
  }
  self.i += 1
  while is_name_part(self.here()) {
    self.i += 1
  }
  self.src[from:self.i].to_owned()
}

///|
fn P::word(self : P, text : String) -> Bool {
  let mut i = 0
  while i < text.length() {
    if self.at(self.i + i) != text.at(i).to_int() {
      return false
    }
    i += 1
  }
  if is_name_part(self.at(self.i + text.length())) {
    return false
  }
  self.i += text.length()
  true
}

///|
fn P::describe(self : P, index : Int32) -> String {
  let c = self.at(index)
  if c == -1 {
    "the end"
  } else {
    c.unsafe_to_char().to_string()
  }
}

///|
/// A quoted string: its escapes decoded, then its `${…}` and `%{…}` forms
/// expanded.
fn P::quoted(self : P) -> String raise Refused {
  let start = self.i
  self.i += 1
  let raw = StringBuilder()
  while true {
    let c = self.here()
    if c == -1 || c == '\n'.to_int() {
      raise Unclosed(at=self.spot(start), got="\"")
    }
    if c == '"'.to_int() {
      self.i += 1
      return expand_template(
        raw.to_string(),
        self.ctx,
        self.source,
        self.spot(start),
      )
    }
    if c == '\\'.to_int() {
      let next = self.at(self.i + 1)
      if next == 'u'.to_int() || next == 'U'.to_int() {
        let digits = if next == 'u'.to_int() { 4 } else { 8 }
        let mut value = 0
        let mut k = 0
        while k < digits {
          let digit = hex_at(self.at(self.i + 2 + k))
          match digit {
            Some(digit) => value = value * 16 + digit
            None => raise self.error(self.i + 2 + k)
          }
          k += 1
        }
        raw.write_char(value.unsafe_to_char())
        self.i += 2 + digits
        continue
      }
      let decoded = match next {
        0x6E => '\n'
        0x74 => '\t'
        0x72 => '\r'
        0x22 => '"'
        0x5C => '\\'
        0x24 => '$'
        _ => next.unsafe_to_char()
      }
      raw.write_char(decoded)
      self.i += 2
      continue
    }
    raw.write_char(c.unsafe_to_char())
    self.i += 1
  }
  raw.to_string()
}

///|
fn hex_at(c : Int32) -> Int32? {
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
fn render(node : @moonconf.Node) -> String {
  match node.value {
    @moonconf.Value::Null => ""
    @moonconf.Value::Bool(flag) => flag.to_string()
    @moonconf.Value::Int(n) => n.to_string()
    @moonconf.Value::Real(x) => x.to_string()
    @moonconf.Value::Text(text) => text
    @moonconf.Value::List(items) => {
      let parts = items.map(fn(item) { render(item) })
      "[" + parts.join(", ") + "]"
    }
    @moonconf.Value::Map(_) => "{…}"
  }
}

// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A body: attributes and blocks, up to the closing brace or the end of the text.
fn P::body(self : P, braced : Bool) -> Body raise Refused {
  if self.depth > 64 {
    raise TooDeep(at=self.spot(self.i), limit=64)
  }
  let attributes : Array[(String, @moonconf.Node)] = []
  let blocks : Array[Block] = []
  while true {
    self.space()
    let c = self.here()
    if c == -1 {
      if braced {
        raise Unclosed(at=self.spot(self.i), got="{")
      }
      return { attributes, blocks, }
    }
    if c == '}'.to_int() {
      if !braced {
        raise Unexpected(at=self.spot(self.i), got="}")
      }
      self.i += 1
      return { attributes, blocks, }
    }
    let at = self.spot(self.i)
    if !is_name_start(c) {
      raise BadBody(at~, got=c.unsafe_to_char().to_string())
    }
    let key = self.name()
    self.space()
    if self.here() == '='.to_int() {
      self.i += 1
      let value = self.expression()
      attributes.push((key, value))
      continue
    }
    let labels : Array[String] = []
    while true {
      self.space()
      if self.here() == '"'.to_int() {
        labels.push(self.quoted())
        continue
      }
      if is_name_start(self.here()) {
        labels.push(self.name())
        continue
      }
      break
    }
    self.space()
    if self.here() != '{'.to_int() {
      raise BadBody(at~, got=self.describe(self.i))
    }
    self.i += 1
    let inner = self.body(true)
    blocks.push({ kind: key, labels, body: inner, at, })
  }
  { attributes, blocks, }
}

///|
fn P::primary(self : P) -> @moonconf.Node raise Refused {
  self.space()
  let start = self.i
  let c = self.here()
  if c == '"'.to_int() {
    return @moonconf.Node::str(
      self.quoted(),
      self.source,
      at=root_at(self.spot(start)),
    )
  }
  if c == '['.to_int() {
    self.i += 1
    self.space()
    if self.starts("for") {
      return self.for_list(start)
    }
    let items = []
    while true {
      self.space()
      if self.here() == ']'.to_int() {
        self.i += 1
        return @moonconf.Node::seq(
          items,
          self.source,
          at=root_at(self.spot(start)),
        )
      }
      if self.here() == -1 {
        raise Unclosed(at=self.spot(start), got="[")
      }
      items.push(self.expression())
      self.space()
      if self.here() == ','.to_int() {
        self.i += 1
      }
    }
  }
  if c == '{'.to_int() {
    self.i += 1
    self.space()
    if self.starts("for") {
      return self.for_object(start)
    }
    let table = @moonconf.Table::new()
    while true {
      self.space()
      if self.here() == '}'.to_int() {
        self.i += 1
        return @moonconf.Node::new(
          @moonconf.Value::Map(table),
          self.source,
          root_at(self.spot(start)),
        )
      }
      if self.here() == -1 {
        raise Unclosed(at=self.spot(start), got="{")
      }
      let key = if self.here() == '"'.to_int() {
        self.quoted()
      } else {
        self.name()
      }
      self.space()
      if self.here() == '='.to_int() || self.here() == ':'.to_int() {
        self.i += 1
      } else {
        raise self.error(self.i)
      }
      let value = self.expression()
      table.set(key, value)
      self.space()
      if self.here() == ','.to_int() {
        self.i += 1
      }
    }
  }
  if c == '('.to_int() {
    self.i += 1
    let value = self.expression()
    self.space()
    if self.here() != ')'.to_int() {
      raise self.error(self.i)
    }
    self.i += 1
    return value
  }
  if c == '-'.to_int() || (c >= '0'.to_int() && c <= '9'.to_int()) {
    return self.number()
  }
  if self.word("true") {
    return @moonconf.Node::flag(true, self.source, at=root_at(self.spot(start)))
  }
  if self.word("false") {
    return @moonconf.Node::flag(
      false,
      self.source,
      at=root_at(self.spot(start)),
    )
  }
  if self.word("null") {
    return @moonconf.Node::new(
      @moonconf.Value::Null,
      self.source,
      root_at(self.spot(start)),
    )
  }
  if c == '<'.to_int() && self.at(self.i + 1) == '<'.to_int() {
    return self.heredoc()
  }
  if is_name_start(c) {
    let name = self.name()
    self.space()
    if self.here() == '('.to_int() {
      return self.call(name, start)
    }
    return self.lookup(name, start)
  }
  raise self.error(self.i)
}

///|
/// Read an HCL body in the native syntax.
pub fn parse(
  text : StringView,
  context? : Context,
  source~ : String = "",
) -> Body raise Refused {
  let parser : P = {
    src: text,
    ctx: context.unwrap_or(Context::new()),
    source,
    depth: 0,
    i: 0,
  }
  parser.body(false)
}

///|
/// Read an HCL body in the JSON syntax.
pub fn parse_json(
  text : StringView,
  source~ : String = "",
) -> Body raise Refused {
  let root = @moonconf.of_json(text, source~) catch {
    refused => raise BadOperation(why=refused.to_string(), at=nowhere)
  }
  from_json(root, source)
}

///|
fn P::starts(self : P, word : String) -> Bool {
  let view = word[:]
  let mut i = 0
  while i < view.length() {
    if self.at(self.i + i) != view.at(i).to_int() {
      return false
    }
    i += 1
  }
  !is_name_part(self.at(self.i + view.length()))
}

///|
fn P::matching(self : P, from : Int32, open : Int32, close : Int32) -> Int32 {
  let mut depth = 1
  let mut i = from
  while i < self.src.length() {
    let c = self.at(i)
    if c == '"'.to_int() {
      i += 1
      while i < self.src.length() && self.at(i) != '"'.to_int() {
        if self.at(i) == '\\'.to_int() {
          i += 1
        }
        i += 1
      }
      i += 1
      continue
    }
    if c == open {
      depth += 1
    } else if c == close {
      depth -= 1
      if depth == 0 {
        return i
      }
    }
    i += 1
  }
  self.src.length()
}

///|
fn P::top_level(self : P, from : Int32, to : Int32, stop : Int32) -> Int32 {
  let mut depth = 0
  let mut i = from
  while i < to {
    let c = self.at(i)
    if c == '"'.to_int() {
      i += 1
      while i < to && self.at(i) != '"'.to_int() {
        if self.at(i) == '\\'.to_int() {
          i += 1
        }
        i += 1
      }
      i += 1
      continue
    }
    if c == '['.to_int() || c == '{'.to_int() || c == '('.to_int() {
      depth += 1
    } else if c == ']'.to_int() || c == '}'.to_int() || c == ')'.to_int() {
      depth -= 1
    } else if depth == 0 && c == stop {
      return i
    }
    i += 1
  }
  -1
}

///|
fn P::top_level_if(self : P, from : Int32, to : Int32) -> Int32 {
  let mut depth = 0
  let mut i = from
  while i + 4 <= to {
    let c = self.at(i)
    if c == '"'.to_int() {
      i += 1
      while i < to && self.at(i) != '"'.to_int() {
        if self.at(i) == '\\'.to_int() {
          i += 1
        }
        i += 1
      }
      i += 1
      continue
    }
    if c == '['.to_int() || c == '{'.to_int() || c == '('.to_int() {
      depth += 1
    } else if c == ']'.to_int() || c == '}'.to_int() || c == ')'.to_int() {
      depth -= 1
    } else if depth == 0 &&
      is_blank(c) &&
      self.at(i + 1) == 'i'.to_int() &&
      self.at(i + 2) == 'f'.to_int() &&
      is_blank(self.at(i + 3)) {
      return i
    }
    i += 1
  }
  -1
}

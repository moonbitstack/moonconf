// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One value: a run of atoms joined by nothing but whitespace.
fn Parser::value(self : Parser, level : Int32) -> Item raise Refused {
  if level > self.depth {
    raise TooDeep(at=self.spot(self.i), limit=self.depth)
  }
  let start = self.i
  let atoms : Array[Item] = []
  let mut gap = false
  while true {
    while is_space(self.here()) {
      self.i += 1
      gap = true
    }
    let spaced = gap && atoms.length() > 0
    gap = false
    let c = self.here()
    if c == -1 ||
      is_break(c) ||
      c == ','.to_int() ||
      c == '}'.to_int() ||
      c == ']'.to_int() {
      break
    }
    if c == '#'.to_int() {
      break
    }
    if c == '/'.to_int() && self.at(self.i + 1) == '/'.to_int() {
      break
    }
    if c == '{'.to_int() {
      let item = self.object(level + 1)
      if spaced {
        atoms.push({ raw: Space, at: item.at, })
      }
      atoms.push(item)
      continue
    }
    if c == '['.to_int() {
      let item = self.array(level + 1)
      if spaced {
        atoms.push({ raw: Space, at: item.at, })
      }
      atoms.push(item)
      continue
    }
    if c == '"'.to_int() {
      let at = self.spot(self.i)
      let item = splice(self.string(), at)
      if spaced {
        atoms.push({ raw: Space, at, })
      }
      atoms.push(item)
      continue
    }
    if c == '$'.to_int() && self.at(self.i + 1) == '{'.to_int() {
      let item = self.reference()
      if spaced {
        atoms.push({ raw: Space, at: item.at, })
      }
      atoms.push(item)
      continue
    }
    let from = self.i
    while self.here() != -1 &&
          !is_space(self.here()) &&
          !is_break(self.here()) &&
          self.here() != ','.to_int() &&
          self.here() != '}'.to_int() &&
          self.here() != ']'.to_int() &&
          self.here() != '{'.to_int() &&
          self.here() != '['.to_int() &&
          self.here() != '$'.to_int() &&
          self.here() != '#'.to_int() &&
          !(self.here() == '/'.to_int() && self.at(self.i + 1) == '/'.to_int()) {
      self.i += 1
    }
    let token = self.src[from:self.i].to_owned()
    let after = self.peek_after_spaces()
    if atoms.length() == 0 &&
      (
        after == '='.to_int() ||
        after == ':'.to_int() ||
        (after == '+'.to_int() && self.peek_sign() == '='.to_int())
      ) {
      self.i = from
      break
    }
    let at = self.spot(from)
    if spaced {
      atoms.push({ raw: Space, at, })
    }
    match token {
      "true" => atoms.push({ raw: Bool(true), at, })
      "false" => atoms.push({ raw: Bool(false), at, })
      "null" => atoms.push({ raw: Null, at, })
      _ => atoms.push({ raw: Number(token), at, })
    }
  }
  if atoms.length() == 0 {
    raise MissingValue(at=self.spot(start), got=self.describe_here())
  }
  if atoms.length() == 1 {
    let only = atoms[0]
    match only.raw {
      Number(text) =>
        if is_number(text) {
          only
        } else {
          { raw: Str(text), at: only.at, }
        }
      _ => only
    }
  } else {
    { raw: Concat(atoms), at: self.spot(start), }
  }
}

///|
/// A quoted string with the references inside it pulled out.
fn splice(text : String, at : At) -> Item {
  if !text.contains("${") {
    return { raw: Str(text), at, }
  }
  let view = text[:]
  let atoms : Array[Item] = []
  let mut i = 0
  let mut plain = 0
  while i < view.length() {
    if view.at(i).to_int() == '$'.to_int() &&
      i + 1 < view.length() &&
      view.at(i + 1).to_int() == '{'.to_int() {
      if i > plain {
        atoms.push({ raw: Str(view[plain:i].to_owned()), at, })
      }
      let mut stop = i + 2
      let mut optional = false
      if stop < view.length() && view.at(stop).to_int() == '?'.to_int() {
        optional = true
        stop += 1
      }
      let from = stop
      while stop < view.length() && view.at(stop).to_int() != '}'.to_int() {
        stop += 1
      }
      if stop >= view.length() {
        atoms.push({ raw: Str(view[i:stop].to_owned()), at, })
        plain = stop
        i = stop
        continue
      }
      atoms.push({ raw: Ref(view[from:stop].to_owned(), optional), at, })
      i = stop + 1
      plain = i
      continue
    }
    i += 1
  }
  if plain < view.length() {
    atoms.push({ raw: Str(view[plain:].to_owned()), at, })
  }
  if atoms.length() == 1 {
    return atoms[0]
  }
  { raw: Concat(atoms), at, }
}

///|
/// `${path}` and `${?path}`.
fn Parser::reference(self : Parser) -> Item raise Refused {
  let start = self.i
  self.i += 2
  let optional = self.here() == '?'.to_int()
  if optional {
    self.i += 1
  }
  let body = StringBuilder()
  while true {
    let c = self.here()
    if c == -1 || is_break(c) {
      raise Unclosed(at=self.spot(start), got="${")
    }
    if c == '}'.to_int() {
      self.i += 1
      break
    }
    body.write_char(c.unsafe_to_char())
    self.i += 1
  }
  let path = body.to_string()
  if path == "" {
    raise Unexpected(at=self.spot(start), got="${}")
  }
  { raw: Ref(path, optional), at: self.spot(start), }
}

///|
/// `{ … }`.
fn Parser::object(self : Parser, level : Int32) -> Item raise Refused {
  self.i += 1
  self.members(level, true)
}

///|
/// `[ … ]`.
fn Parser::array(self : Parser, level : Int32) -> Item raise Refused {
  if level > self.depth {
    raise TooDeep(at=self.spot(self.i), limit=self.depth)
  }
  let start = self.i
  self.i += 1
  let items : Array[Item] = []
  while true {
    self.idle()
    if self.here() == -1 {
      raise Unclosed(at=self.spot(start), got="[")
    }
    if self.here() == ']'.to_int() {
      self.i += 1
      return { raw: Arr(items), at: self.spot(start), }
    }
    items.push(self.value(level + 1))
  }
  { raw: Arr(items), at: self.spot(start), }
}

///|
/// Whether an `include` starts here.
fn Parser::is_include(self : Parser) -> Bool {
  let word = "include"
  let mut i = 0
  while i < word.length() {
    if self.at(self.i + i) != word.at(i).to_int() {
      return false
    }
    i += 1
  }
  let next = self.at(self.i + word.length())
  is_space(next) || next == '"'.to_int() || next == '('.to_int()
}

///|
/// `include "name"`, `include required(file("name"))` and the other wrappers.
fn Parser::include_at(
  self : Parser,
  pairs : Array[(String, Item)],
  level : Int32,
) -> Unit raise Refused {
  let start = self.i
  self.i += 7
  let mut required = false
  let mut kind = "file"
  while true {
    while is_space(self.here()) || is_break(self.here()) {
      self.i += 1
    }
    if self.here() == '"'.to_int() {
      break
    }
    if self.here() == -1 {
      raise Unclosed(at=self.spot(start), got="include")
    }
    let from = self.i
    while self.here() != -1 &&
          !is_space(self.here()) &&
          self.here() != '('.to_int() &&
          self.here() != '"'.to_int() {
      self.i += 1
    }
    let word = self.src[from:self.i].to_owned()
    if word == "required" {
      required = true
    } else if word == "file" || word == "url" || word == "classpath" {
      kind = word
    }
    while is_space(self.here()) {
      self.i += 1
    }
    if self.here() == '('.to_int() {
      self.i += 1
    }
  }
  let name = self.string()
  while true {
    while is_space(self.here()) {
      self.i += 1
    }
    if self.here() == ')'.to_int() {
      self.i += 1
      continue
    }
    break
  }
  let text = match (self.read)(kind, name) {
    Some(text) => text
    None =>
      if required {
        raise MissingInclude(name~, at=self.spot(start))
      } else {
        return
      }
  }
  let nested : Parser = {
    src: text[:],
    read: self.read,
    depth: self.depth,
    i: 0,
  }
  let included = nested.document(level + 1)
  match included.raw {
    Obj(inner) =>
      for pair in inner {
        insert(pairs, [pair.0], 0, pair.1, false)
      }
    _ => ()
  }
}

///|
/// A whole document: an object, with or without its braces.
fn Parser::document(self : Parser, level : Int32) -> Item raise Refused {
  self.idle()
  if self.here() == '{'.to_int() {
    let item = self.object(level)
    self.idle()
    if self.here() != -1 {
      raise Unexpected(at=self.spot(self.i), got=self.describe_here())
    }
    return item
  }
  self.members(level, false)
}

///|
/// The members of an object, up to the closing brace or the end of the text.
fn Parser::members(
  self : Parser,
  level : Int32,
  braced : Bool,
) -> Item raise Refused {
  if level > self.depth {
    raise TooDeep(at=self.spot(self.i), limit=self.depth)
  }
  let start = self.i
  let pairs : Array[(String, Item)] = []
  while true {
    self.idle()
    if self.here() == -1 {
      if braced {
        raise Unclosed(at=self.spot(start), got="{")
      }
      return { raw: Obj(pairs), at: self.spot(start), }
    }
    if self.here() == '}'.to_int() {
      if !braced {
        raise Unexpected(at=self.spot(self.i), got="}")
      }
      self.i += 1
      return { raw: Obj(pairs), at: self.spot(start), }
    }
    if self.is_include() {
      self.include_at(pairs, level)
      continue
    }
    let path = self.key()
    self.idle_after_key()
    let mut append = false
    match self.here() {
      c if c == '='.to_int() => self.i += 1
      c if c == ':'.to_int() => self.i += 1
      c if c == '+'.to_int() && self.at(self.i + 1) == '='.to_int() => {
        self.i += 2
        append = true
      }
      c if c == '{'.to_int() => ()
      _ =>
        raise MissingValue(at=self.spot(self.i), got=self.describe_path(path))
    }
    let item = self.value(level + 1)
    insert(pairs, path, 0, item, append)
  }
  { raw: Obj(pairs), at: self.spot(start), }
}

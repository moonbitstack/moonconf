// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// `<<EOF`, `<<-EOF`: a string that runs to a line of its own.
fn P::heredoc(self : P) -> @moonconf.Node raise Refused {
  let start = self.i
  self.i += 2
  let mut strip = false
  if self.here() == '-'.to_int() {
    strip = true
    self.i += 1
  }
  let marker = self.name()
  if marker == "" {
    raise self.error(start)
  }
  while self.here() != -1 && self.here() != '\n'.to_int() {
    self.i += 1
  }
  if self.here() == '\n'.to_int() {
    self.i += 1
  }
  let lines : Array[String] = []
  while true {
    if self.i >= self.src.length() {
      raise Unclosed(at=self.spot(start), got="<<")
    }
    let from = self.i
    while self.i < self.src.length() && self.here() != '\n'.to_int() {
      self.i += 1
    }
    let mut stop = self.i
    if stop > from && self.at(stop - 1) == '\r'.to_int() {
      stop -= 1
    }
    let line = self.src[from:stop]
    if trimmed(line) == marker {
      if self.here() == '\n'.to_int() {
        self.i += 1
      }
      break
    }
    lines.push(line.to_owned())
    if self.here() == '\n'.to_int() {
      self.i += 1
    }
  }
  let body = if strip { dedented(lines) } else { lines.join("\n") }
  let text = if body == "" { body } else { body + "\n" }
  @moonconf.Node::str(
    expand_template(text, self.ctx, self.source, self.spot(start)),
    self.source,
    at=root_at(self.spot(start)),
  )
}

///|
/// The lines with the indentation they share taken away, for `<<-`.
fn dedented(lines : Array[String]) -> String {
  let mut least = -1
  for line in lines {
    let view = line[:]
    let mut indent = 0
    while indent < view.length() && is_blank(view.at(indent).to_int()) {
      indent += 1
    }
    if indent < view.length() {
      if least < 0 || indent < least {
        least = indent
      }
    }
  }
  let cut = if least < 0 { 0 } else { least }
  let out = []
  for line in lines {
    let view = line[:]
    let mut start = 0
    while start < cut &&
          start < view.length() &&
          is_blank(view.at(start).to_int()) {
      start += 1
    }
    out.push(view[start:].to_owned())
  }
  out.join("\n")
}

///|
/// `key => value...`: the trailing `...` and whether it was there.
fn strip_group(text : String) -> (String, Bool) {
  let view = text[:]
  let mut to = view.length()
  while to > 0 && is_blank(view.at(to - 1).to_int()) {
    to -= 1
  }
  if to >= 3 &&
    view.at(to - 1).to_int() == '.'.to_int() &&
    view.at(to - 2).to_int() == '.'.to_int() &&
    view.at(to - 3).to_int() == '.'.to_int() {
    (trimmed(view[0:to - 3]), true)
  } else {
    (trimmed(view[0:to]), false)
  }
}

///|
/// `[for x in xs : expr]`, `[for i, x in xs : expr if cond]`.
fn P::for_list(self : P, start : Int32) -> @moonconf.Node raise Refused {
  self.i += 3
  self.space()
  let first = self.name()
  self.space()
  let mut second : String? = None
  if self.here() == ','.to_int() {
    self.i += 1
    self.space()
    second = Some(self.name())
    self.space()
  }
  if !self.starts("in") {
    raise self.error(self.i)
  }
  self.i += 2
  let from = self.i
  let close = self.matching(from + 1, '['.to_int(), ']'.to_int())
  let colon = self.top_level(from, close, ':'.to_int())
  if colon < 0 {
    raise self.error(from)
  }
  let collection = eval_fragment(
    self.src[from:colon].to_owned(),
    self.ctx,
    self.source,
  )
  let body_from = colon + 1
  let test_at = self.top_level_if(body_from, close)
  let body_to = if test_at < 0 { close } else { test_at }
  let body = self.src[body_from:body_to].to_owned()
  let filter = if test_at < 0 {
    ""
  } else {
    self.src[test_at + 4:close].to_owned()
  }
  self.i = close + 1
  let items : Array[@moonconf.Node] = []
  let each = fn(node : @moonconf.Node, index : Int32) -> Unit raise Refused {
    let scope = self.ctx
    match second {
      Some(name) => {
        ignore(
          scope.bind(first, @moonconf.Node::num(index.to_int64(), self.source)),
        )
        ignore(scope.bind(name, node))
      }
      None => ignore(scope.bind(first, node))
    }
    if filter == "" || truth(eval_fragment(filter, scope, self.source)) {
      items.push(eval_fragment(body, scope, self.source))
    }
  }
  match collection.value {
    @moonconf.Value::List(entries) => {
      let mut index = 0
      for entry in entries {
        each(entry, index)
        index += 1
      }
    }
    @moonconf.Value::Map(table) => {
      let mut index = 0
      for pair in table.items() {
        match second {
          Some(_) => each(@moonconf.Node::str(pair.0, self.source), index)
          None => each(pair.1, index)
        }
        index += 1
      }
    }
    _ =>
      raise BadOperation(
        why="a for wants a list or a mapping",
        at=self.spot(start),
      )
  }
  @moonconf.Node::seq(items, self.source, at=root_at(self.spot(start)))
}

///|
/// `{for k, v in m : k => v}`.
fn P::for_object(self : P, start : Int32) -> @moonconf.Node raise Refused {
  self.i += 3
  self.space()
  let first = self.name()
  self.space()
  let mut second : String? = None
  if self.here() == ','.to_int() {
    self.i += 1
    self.space()
    second = Some(self.name())
    self.space()
  }
  if !self.starts("in") {
    raise self.error(self.i)
  }
  self.i += 2
  let from = self.i
  let close = self.matching(from + 1, '{'.to_int(), '}'.to_int())
  let colon = self.top_level(from, close, ':'.to_int())
  if colon < 0 {
    raise self.error(from)
  }
  let collection = eval_fragment(
    self.src[from:colon].to_owned(),
    self.ctx,
    self.source,
  )
  let arrow = self.top_level(colon + 1, close, '='.to_int())
  if arrow < 0 {
    raise self.error(colon + 1)
  }
  let key_src = self.src[colon + 1:arrow].to_owned()
  let (value_src, grouped) = strip_group(self.src[arrow + 2:close].to_owned())
  self.i = close + 1
  let table = @moonconf.Table::new()
  let each = fn(
    bound : @moonconf.Node,
    value : @moonconf.Node,
  ) -> Unit raise Refused {
    let scope = self.ctx
    ignore(scope.bind(first, bound))
    match second {
      Some(name) => ignore(scope.bind(name, value))
      None => ()
    }
    let made = render(eval_fragment(key_src, scope, self.source))
    let value = eval_fragment(value_src, scope, self.source)
    if grouped {
      match table.get(made) {
        Some(existing) =>
          match existing.value {
            @moonconf.Value::List(items) => items.push(value)
            _ =>
              table.set(
                made,
                @moonconf.Node::seq([existing, value], self.source),
              )
          }
        None => table.set(made, @moonconf.Node::seq([value], self.source))
      }
    } else {
      table.set(made, value)
    }
  }
  match collection.value {
    @moonconf.Value::List(entries) => {
      let mut index = 0
      for entry in entries {
        match second {
          Some(_) =>
            each(@moonconf.Node::num(index.to_int64(), self.source), entry)
          None => each(entry, entry)
        }
        index += 1
      }
    }
    @moonconf.Value::Map(items) =>
      for pair in items.items() {
        match second {
          Some(_) => each(@moonconf.Node::str(pair.0, self.source), pair.1)
          None => each(pair.1, pair.1)
        }
      }
    _ =>
      raise BadOperation(
        why="a for wants a list or a mapping",
        at=self.spot(start),
      )
  }
  @moonconf.Node::new(
    @moonconf.Value::Map(table),
    self.source,
    root_at(self.spot(start)),
  )
}

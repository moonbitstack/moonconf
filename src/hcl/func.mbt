// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
fn spread(value : @moonconf.Node, source : String) -> @moonconf.Node {
  match value.value {
    @moonconf.Value::List(_) => value
    @moonconf.Value::Map(table) => {
      let out = []
      for pair in table.items() {
        out.push(pair.1)
      }
      @moonconf.Node::seq(out, source)
    }
    _ => @moonconf.Node::seq([value], source)
  }
}

///|
fn project(
  value : @moonconf.Node,
  name : String,
  at : At,
) -> @moonconf.Node raise Refused {
  match value.value {
    @moonconf.Value::List(items) => {
      let out = []
      for item in items {
        out.push(get_member(item, name, at))
      }
      @moonconf.Node::seq(out, "")
    }
    _ => get_member(value, name, at)
  }
}

///|
fn project_index(
  value : @moonconf.Node,
  index : @moonconf.Node,
  at : At,
) -> @moonconf.Node raise Refused {
  match value.value {
    @moonconf.Value::List(items) => {
      let out = []
      for item in items {
        out.push(index_into(item, index, at))
      }
      @moonconf.Node::seq(out, "")
    }
    _ => index_into(value, index, at)
  }
}

///|
fn get_member(
  value : @moonconf.Node,
  name : String,
  at : At,
) -> @moonconf.Node raise Refused {
  match value.value {
    @moonconf.Value::Map(table) =>
      match table.get(name) {
        Some(found) => found
        None => raise UnknownName(name~, at~)
      }
    _ =>
      raise BadOperation(
        why="a " + value.kind() + " has no member " + name,
        at~,
      )
  }
}

///|
fn index_into(
  value : @moonconf.Node,
  index : @moonconf.Node,
  at : At,
) -> @moonconf.Node raise Refused {
  match (value.value, index.value) {
    (@moonconf.Value::List(items), @moonconf.Value::Int(n)) => {
      let position = n.to_int()
      if position < 0 || position >= items.length() {
        raise BadOperation(
          why="index " + n.to_string() + " is outside the list",
          at~,
        )
      }
      items[position]
    }
    (@moonconf.Value::Map(table), @moonconf.Value::Text(key)) =>
      match table.get(key) {
        Some(found) => found
        None => raise UnknownName(name=key, at~)
      }
    _ =>
      raise BadOperation(
        why="a " + value.kind() + " is not indexed by a " + index.kind(),
        at~,
      )
  }
}

///|
fn P::number(self : P) -> @moonconf.Node raise Refused {
  let start = self.i
  let out = StringBuilder()
  if self.here() == '-'.to_int() {
    out.write_char('-')
    self.i += 1
  }
  while true {
    let c = self.here()
    if (c >= '0'.to_int() && c <= '9'.to_int()) ||
      c == '.'.to_int() ||
      c == 'e'.to_int() ||
      c == 'E'.to_int() ||
      c == '+'.to_int() ||
      c == '-'.to_int() {
      out.write_char(c.unsafe_to_char())
      self.i += 1
      continue
    }
    break
  }
  let text = out.to_string()
  if text.contains(".") || text.contains("e") || text.contains("E") {
    match @moonconf.decimal(text[:]) {
      Some(value) =>
        @moonconf.Node::of_real(
          value,
          self.source,
          at=root_at(self.spot(start)),
        )
      None => raise self.error(start)
    }
  } else {
    match @moonconf.whole(text[:]) {
      Some(value) =>
        @moonconf.Node::num(value, self.source, at=root_at(self.spot(start)))
      None => raise self.error(start)
    }
  }
}

///|
fn P::lookup(
  self : P,
  name : String,
  start : Int32,
) -> @moonconf.Node raise Refused {
  match self.ctx.names.get(name) {
    Some(value) => value
    None => raise UnknownName(name~, at=self.spot(start))
  }
}

///|
fn P::call(
  self : P,
  name : String,
  start : Int32,
) -> @moonconf.Node raise Refused {
  self.i += 1
  let args = []
  while true {
    self.space()
    if self.here() == ')'.to_int() {
      self.i += 1
      break
    }
    args.push(self.expression())
    self.space()
    if self.here() == ','.to_int() {
      self.i += 1
      continue
    }
    if self.here() == ')'.to_int() {
      self.i += 1
      break
    }
    raise self.error(self.i)
  }
  match self.ctx.functions.get(name) {
    Some(body) => body(args)
    None => raise UnknownFunction(name~, at=self.spot(start))
  }
}

///|
fn from_json(node : @moonconf.Node, source : String) -> Body raise Refused {
  let attributes : Array[(String, @moonconf.Node)] = []
  let blocks : Array[Block] = []
  match node.value {
    @moonconf.Value::Map(table) =>
      for pair in table.items() {
        match label_chain(pair.1) {
          Some((labels, inner)) =>
            blocks.push({
              kind: pair.0,
              labels,
              body: from_json(inner, source),
              at: here_at(pair.1.at),
            })
          None => attributes.push(pair)
        }
      }
    _ => raise BadOperation(why="a body must be an object", at=here_at(node.at))
  }
  { attributes, blocks, }
}

///|
fn label_chain(node : @moonconf.Node) -> (Array[String], @moonconf.Node)? {
  let labels : Array[String] = []
  let mut here = node
  while true {
    match here.value {
      @moonconf.Value::Map(table) =>
        if table.length() == 0 {
          return Some((labels, here))
        } else {
          let mut all_maps = true
          for pair in table.items() {
            if !pair.1.is_map() {
              all_maps = false
            }
          }
          if !all_maps {
            return Some((labels, here))
          }
          let first = table.items()[0]
          labels.push(first.0)
          here = first.1
        }
      _ => return None
    }
  }
  None
}

///|
fn eval_fragment(
  text : String,
  ctx : Context,
  source : String,
) -> @moonconf.Node raise Refused {
  let parser : P = { src: text[:], ctx, source, depth: 0, i: 0, }
  let value = parser.expression()
  parser.space()
  if parser.i < text.length() {
    raise Unexpected(at=parser.spot(parser.i), got=parser.describe(parser.i))
  }
  value
}

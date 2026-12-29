// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One expression, evaluated as it is read.
fn P::expression(self : P) -> @moonconf.Node raise Refused {
  let condition = self.binary(0)
  self.space()
  if self.here() == '?'.to_int() {
    self.i += 1
    let yes = self.expression()
    self.space()
    if self.here() != ':'.to_int() {
      raise self.error(self.i)
    }
    self.i += 1
    let no = self.expression()
    return if truth(condition) { yes } else { no }
  }
  condition
}

///|
fn truth(node : @moonconf.Node) -> Bool {
  match node.value {
    @moonconf.Value::Bool(flag) => flag
    @moonconf.Value::Null => false
    @moonconf.Value::Int(n) => n != 0L
    @moonconf.Value::Real(x) => x != 0.0
    @moonconf.Value::Text(text) => text != ""
    @moonconf.Value::List(items) => items.length() > 0
    @moonconf.Value::Map(_) => true
  }
}

///|
/// The operators, weakest first: `||`, `&&`, equality, comparison, `+ -`, `* / %`.
fn P::binary(self : P, level : Int32) -> @moonconf.Node raise Refused {
  if level >= 6 {
    return self.unary()
  }
  let mut left = self.binary(level + 1)
  while true {
    self.space()
    let op = self.operator(level)
    if op == "" {
      return left
    }
    let right = self.binary(level + 1)
    left = apply(op, left, right, self.spot(self.i))
  }
  left
}

///|
fn P::operator(self : P, level : Int32) -> String {
  let pairs = match level {
    0 => [("||", "||")]
    1 => [("&&", "&&")]
    2 => [("==", "=="), ("!=", "!=")]
    3 => [("<=", "<="), (">=", ">="), ("<", "<"), (">", ">")]
    4 => [("+", "+"), ("-", "-")]
    _ => [("*", "*"), ("/", "/"), ("%", "%")]
  }
  for pair in pairs {
    let text = pair.0
    let mut matches = true
    let mut i = 0
    while i < text.length() {
      if self.at(self.i + i) != text.at(i).to_int() {
        matches = false
      }
      i += 1
    }
    if matches {
      if text.length() == 1 {
        let next = self.at(self.i + 1)
        if next == '='.to_int() || next == '>'.to_int() {
          matches = false
        }
      }
      if matches {
        self.i += text.length()
        return pair.1
      }
    }
  }
  ""
}

///|
fn apply(
  op : String,
  left : @moonconf.Node,
  right : @moonconf.Node,
  at : At,
) -> @moonconf.Node raise Refused {
  match op {
    "||" =>
      @moonconf.Node::flag(truth(left) || truth(right), "", at=root_at(at))
    "&&" =>
      @moonconf.Node::flag(truth(left) && truth(right), "", at=root_at(at))
    "==" => @moonconf.Node::flag(left.value == right.value, "", at=root_at(at))
    "!=" => @moonconf.Node::flag(left.value != right.value, "", at=root_at(at))
    "<" | "<=" | ">" | ">=" => {
      let order = compare(left, right, at)
      let answer = match op {
        "<" => order < 0
        "<=" => order <= 0
        ">" => order > 0
        _ => order >= 0
      }
      @moonconf.Node::flag(answer, "", at=root_at(at))
    }
    "+" => arithmetic(left, right, at, "+")
    "-" => arithmetic(left, right, at, "-")
    "*" => arithmetic(left, right, at, "*")
    "/" => arithmetic(left, right, at, "/")
    _ => arithmetic(left, right, at, "%")
  }
}

///|
fn compare(
  left : @moonconf.Node,
  right : @moonconf.Node,
  at : At,
) -> Int32 raise Refused {
  match (left.value, right.value) {
    (@moonconf.Value::Text(a), @moonconf.Value::Text(b)) =>
      if a == b {
        0
      } else if a < b {
        -1
      } else {
        1
      }
    (_, _) => {
      let a = number(left, at)
      let b = number(right, at)
      if a == b {
        0
      } else if a < b {
        -1
      } else {
        1
      }
    }
  }
}

///|
fn number(node : @moonconf.Node, at : At) -> Double raise Refused {
  match node.value {
    @moonconf.Value::Int(n) => n.to_double()
    @moonconf.Value::Real(x) => x
    @moonconf.Value::Text(text) =>
      match @moonconf.decimal(text[:]) {
        Some(value) => value
        None => raise BadOperation(why="`" + text + "` is not a number", at~)
      }
    _ => raise BadOperation(why="a " + node.kind() + " is not a number", at~)
  }
}

///|
fn arithmetic(
  left : @moonconf.Node,
  right : @moonconf.Node,
  at : At,
  op : String,
) -> @moonconf.Node raise Refused {
  let whole = match (left.value, right.value) {
    (@moonconf.Value::Int(a), @moonconf.Value::Int(b)) => Some((a, b))
    _ => None
  }
  match whole {
    Some((a, b)) =>
      match op {
        "+" => @moonconf.Node::num(a + b, "", at=root_at(at))
        "-" => @moonconf.Node::num(a - b, "", at=root_at(at))
        "*" => @moonconf.Node::num(a * b, "", at=root_at(at))
        "/" =>
          if b == 0L {
            raise BadOperation(why="a division by zero", at~)
          } else {
            computed(a.to_double() / b.to_double(), at)
          }
        _ =>
          if b == 0L {
            raise BadOperation(why="a division by zero", at~)
          } else {
            @moonconf.Node::num(a % b, "", at=root_at(at))
          }
      }
    None => {
      let a = number(left, at)
      let b = number(right, at)
      match op {
        "+" => computed(a + b, at)
        "-" => computed(a - b, at)
        "*" => computed(a * b, at)
        "/" =>
          if b == 0.0 {
            raise BadOperation(why="a division by zero", at~)
          } else {
            computed(a / b, at)
          }
        _ =>
          if b == 0.0 {
            raise BadOperation(why="a division by zero", at~)
          } else {
            computed(a % b, at)
          }
      }
    }
  }
}

///|
fn computed(value : Double, at : At) -> @moonconf.Node {
  let whole = value.trunc()
  if value == whole &&
    value > -9.007_199_254_740_992e15 &&
    value < 9.007_199_254_740_992e15 {
    @moonconf.Node::num(whole.to_int64(), "", at=root_at(at))
  } else {
    @moonconf.Node::of_real(value, "", at=root_at(at))
  }
}

///|
fn P::unary(self : P) -> @moonconf.Node raise Refused {
  self.space()
  let c = self.here()
  if c == '!'.to_int() {
    let at = self.spot(self.i)
    self.i += 1
    return @moonconf.Node::flag(!truth(self.unary()), "", at=root_at(at))
  }
  if c == '-'.to_int() {
    let at = self.spot(self.i)
    self.i += 1
    let value = self.unary()
    return match value.value {
      @moonconf.Value::Int(n) => @moonconf.Node::num(-n, "", at=root_at(at))
      @moonconf.Value::Real(x) =>
        @moonconf.Node::of_real(-x, "", at=root_at(at))
      _ => @moonconf.Node::of_real(-number(value, at), "", at=root_at(at))
    }
  }
  self.postfix()
}

///|
fn P::postfix(self : P) -> @moonconf.Node raise Refused {
  let mut value = self.primary()
  let mut splatting = false
  while true {
    self.space()
    if self.here() == '['.to_int() &&
      self.at(self.i + 1) == '*'.to_int() &&
      self.at(self.i + 2) == ']'.to_int() {
      self.i += 3
      value = spread(value, self.source)
      splatting = true
      continue
    }
    if self.here() == '.'.to_int() {
      self.i += 1
      self.space()
      if self.here() == '*'.to_int() {
        self.i += 1
        value = spread(value, self.source)
        splatting = true
        continue
      }
      let name = self.name()
      value = if splatting {
        project(value, name, self.spot(self.i))
      } else {
        get_member(value, name, self.spot(self.i))
      }
      continue
    }
    if self.here() == '['.to_int() {
      self.i += 1
      let index = self.expression()
      self.space()
      if self.here() != ']'.to_int() {
        raise self.error(self.i)
      }
      self.i += 1
      value = if splatting {
        project_index(value, index, self.spot(self.i))
      } else {
        index_into(value, index, self.spot(self.i))
      }
      continue
    }
    return value
  }
  value
}

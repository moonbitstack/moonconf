// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Build a cycle chain slice ending at `name`.
fn cycle_chain(active : Array[String], name : String) -> Array[String] {
  let chain : Array[String] = []
  let mut found = false
  for item in active {
    if item == name {
      found = true
    }
    if found {
      chain.push(item)
    }
  }
  chain.push(name)
  chain
}

///|
/// Format an unresolved `${name}` reference without triggering JS template
/// literal miscompilation.
fn literal_ref(name : String) -> String {
  let buf = StringBuilder()
  buf.write_char('$')
  buf.write_char('{')
  buf.write_string(name)
  buf.write_char('}')
  buf.to_string()
}

///|
/// Resolve a variable graph with cycle detection, returning `Cycle(chain, at)`
/// if expanding `name` leads back to itself (e.g. `A=${B}` and `B=${A}`).
pub fn resolve_var(
  name : String,
  vars : Vars,
  knobs? : Knobs,
) -> String raise Refused {
  let reader = { src: "", vars, knobs: knobs.unwrap_or(strict), active: [], }
  reader.expand_named(name, 0)
}

///|
fn Reader::expand_named(
  self : Reader,
  name : String,
  level : Int32,
) -> String raise Refused {
  if self.active.contains(name) {
    raise Cycle(chain=cycle_chain(self.active, name), at={
      at: 0,
      line: 1,
      column: 1,
    })
  }
  if level > depth {
    raise TooDeep(at={ at: 0, line: 1, column: 1, }, limit=depth)
  }
  let raw = match self.vars.lookup(name) {
    Some(v) => v
    None =>
      match self.knobs.unset {
        Fail => raise Undefined(name~, at={ at: 0, line: 1, column: 1, })
        Empty => return ""
        Keep => return literal_ref(name)
      }
  }
  self.active.push(name)
  let nested : Reader = {
    src: raw[:],
    vars: self.vars,
    knobs: self.knobs,
    active: self.active,
  }
  let out = StringBuilder()
  let mut i = 0
  let to = raw.length()
  while i < to {
    let c = nested.src.at(i).to_int()
    if c == '$'.to_int() &&
      i + 1 < to &&
      nested.src.at(i + 1).to_int() == '{'.to_int() {
      match nested.close_of(i + 2, to) {
        Some(close) => {
          let inner = nested.src[i + 2:close].to_owned()
          if is_name(inner) {
            out.write_string(self.expand_named(inner, level + 1))
          } else {
            nested.brace(i, i + 2, close, level + 1, out)
          }
          i = close + 1
          continue
        }
        None => raise Unclosed(at=nested.spot(i))
      }
    }
    out.write_char(c.unsafe_to_char())
    i += 1
  }
  self.active.pop() |> ignore
  out.to_string()
}

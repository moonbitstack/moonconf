// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Parse an environment variable value into a `Node` when `parse_literals` is
/// enabled: booleans, integers, reals, and JSON arrays/objects. Falls back to
/// `Text` if the text does not match a structured literal.
fn parse_env_value(
  raw : String,
  source : String,
  parse_literals : Bool,
) -> Node {
  if !parse_literals {
    return Node::str(raw, source)
  }
  let trimmed = raw.trim()
  if trimmed == "true" {
    return Node::flag(true, source)
  }
  if trimmed == "false" {
    return Node::flag(false, source)
  }
  if trimmed == "null" {
    return Node::new(Null, source, start)
  }
  if (trimmed.has_prefix("[") && trimmed.has_suffix("]")) ||
    (trimmed.has_prefix("{") && trimmed.has_suffix("}")) {
    let parsed = of_json(trimmed, source~) catch {
      _ => return Node::str(raw, source)
    }
    return parsed
  }
  match whole(trimmed) {
    Some(n) => return Node::num(n, source)
    None => ()
  }
  if trimmed.contains(".") || trimmed.contains("e") || trimmed.contains("E") {
    match decimal(trimmed) {
      Some(x) => return Node::of_real(x, source)
      None => ()
    }
  }
  Node::str(raw, source)
}

///|
/// Insert `value` into `table` along nested `parts`, creating intermediate maps.
fn insert_nested(
  table : Table,
  parts : Array[String],
  index : Int32,
  value : Node,
  source : String,
) -> Unit raise Refused {
  let key = parts[index]
  if index + 1 == parts.length() {
    table.set(key, value)
    return
  }
  match table.get(key) {
    Some(existing) =>
      match existing.value {
        Map(child) => insert_nested(child, parts, index + 1, value, source)
        _ =>
          raise Clash(
            path=parts[0:index + 1].join("."),
            first=spot(existing.source, existing.at),
            second=spot(source, start),
          )
      }
    None => {
      let child = Table::new()
      insert_nested(child, parts, index + 1, value, source)
      table.set(key, Node::new(Map(child), source, start))
    }
  }
}

///|
/// Convert a flat environment map into a nested configuration `Source`.
///
/// Keys matching `prefix` have it stripped, then are split on `separator`
/// (default `"__"`) into nested object paths. Each leaf records
/// `source = "env:<original_key>"` so validation errors point directly to the
/// offending environment variable.
pub fn of_env(
  env : Map[String, String],
  prefix~ : String = "",
  separator~ : String = "__",
  lowercase~ : Bool = true,
  parse_literals~ : Bool = true,
) -> Source raise Refused {
  let root = Table::new()
  let keys = env.keys().to_array()
  keys.sort()
  for raw_key in keys {
    if prefix != "" && !raw_key.has_prefix(prefix) {
      continue
    }
    let stripped = if prefix == "" {
      raw_key
    } else {
      raw_key[prefix.length():].to_owned()
    }
    if stripped == "" {
      continue
    }
    let parts : Array[String] = []
    if separator == "" {
      parts.push(if lowercase { stripped.to_lower() } else { stripped })
    } else {
      for part in stripped.split(separator[:]) {
        let seg = part.to_owned()
        if seg == "" {
          raise Path(got=raw_key, at=0)
        }
        parts.push(if lowercase { seg.to_lower() } else { seg })
      }
    }
    if parts.is_empty() {
      continue
    }
    let origin = "env:" + raw_key
    let value = parse_env_value(env[raw_key], origin, parse_literals)
    insert_nested(root, parts, 0, value, origin)
  }
  let name = if prefix == "" { "env" } else { "env:" + prefix }
  Source::new(Env, name, Node::new(Map(root), name, start))
}

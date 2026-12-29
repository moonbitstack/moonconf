// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Resolve `${A}` and `${A:-b}` in a value.
///
/// Only those two forms: a `.env` file is not a shell script, and a reader that
/// expanded `$A` too would rewrite values that were meant literally. A form the
/// grammar does not recognise stays as written.
fn resolve(value : String, env : Map[String, String]) -> String {
  let view = value[:]
  let out = StringBuilder()
  let mut i = 0
  while i < view.length() {
    let c = view.at(i).to_int()
    if c != '$'.to_int() ||
      i + 1 >= view.length() ||
      view.at(i + 1).to_int() != '{'.to_int() {
      out.write_char(c.unsafe_to_char())
      i += 1
      continue
    }
    let mut cursor = i + 2
    let name_from = cursor
    while cursor < view.length() &&
          view.at(cursor).to_int() != '}'.to_int() &&
          view.at(cursor).to_int() != ':'.to_int() {
      cursor += 1
    }
    if cursor >= view.length() {
      out.write_char('$')
      i += 1
      continue
    }
    let name = view[name_from:cursor].to_owned()
    let mut default : String? = None
    if view.at(cursor).to_int() == ':'.to_int() {
      if cursor + 1 >= view.length() ||
        view.at(cursor + 1).to_int() != '-'.to_int() {
        out.write_char('$')
        i += 1
        continue
      }
      let default_from = cursor + 2
      let mut stop = default_from
      while stop < view.length() && view.at(stop).to_int() != '}'.to_int() {
        stop += 1
      }
      if stop >= view.length() {
        out.write_char('$')
        i += 1
        continue
      }
      default = Some(view[default_from:stop].to_owned())
      cursor = stop
    }
    if cursor >= view.length() || view.at(cursor).to_int() != '}'.to_int() {
      out.write_char('$')
      i += 1
      continue
    }
    match env.get(name) {
      Some(text) => out.write_string(text)
      None =>
        match default {
          Some(text) => out.write_string(text)
          None => ()
        }
    }
    i = cursor + 1
  }
  out.to_string()
}

///|
/// The variables a `.env` text sets, with references resolved against the
/// entries above them.
pub fn load(
  text : StringView,
  vars? : Map[String, String],
  knobs? : Knobs,
  source~ : String = "",
) -> Map[String, String] raise Refused {
  let knobs = knobs.unwrap_or(interpolated)
  let doc = parse(text, source~)
  let table : Map[String, String] = Map([])
  match vars {
    Some(vars) =>
      for pair in vars {
        table.set(pair.0, pair.1)
      }
    None => ()
  }
  for entry in doc.entries {
    match entry.value {
      None => ()
      Some(raw) =>
        if knobs.interpolate {
          table.set(entry.key, resolve(raw, table))
        } else {
          table.set(entry.key, raw)
        }
    }
  }
  table
}

///|
/// The file as the shared tree: one mapping of names to values, resolved as
/// [`load`] resolves them.
pub fn tree(
  text : StringView,
  vars? : Map[String, String],
  knobs? : Knobs,
  source~ : String = "",
) -> @moonconf.Node raise Refused {
  let knobs = knobs.unwrap_or(interpolated)
  let doc = parse(text, source~)
  let variables : Map[String, String] = Map([])
  match vars {
    Some(vars) =>
      for pair in vars {
        variables.set(pair.0, pair.1)
      }
    None => ()
  }
  let table = @moonconf.Table::new()
  for entry in doc.entries {
    match entry.value {
      None => ()
      Some(raw) => {
        let value = if knobs.interpolate {
          resolve(raw, variables)
        } else {
          raw
        }
        variables.set(entry.key, value)
        table.set(
          entry.key,
          @moonconf.Node::str(value, source, at=root_at(entry.at)),
        )
      }
    }
  }
  @moonconf.Node::new(@moonconf.Value::Map(table), source, @moonconf.start)
}

///|
/// A position of this package, in the terms the shared tree uses.
fn root_at(at : At) -> @moonconf.At {
  { at: at.at, line: at.line, column: at.column, }
}

///|
/// Write the entries back as a `.env` text.
pub fn dumps(entries : Array[Entry]) -> String {
  let out = StringBuilder()
  for entry in entries {
    match entry.value {
      None => out.write_string(quote_key(entry.key))
      Some(value) => {
        out.write_string(quote_key(entry.key))
        out.write_char('=')
        out.write_string(quote(value))
      }
    }
    out.write_char('\n')
  }
  out.to_string()
}

///|
/// A name as a line carries it.
fn quote_key(key : String) -> String {
  let view = key[:]
  let mut plain = view.length() > 0
  let mut i = 0
  while i < view.length() {
    if is_space(view.at(i).to_int()) || view.at(i).to_int() == '='.to_int() {
      plain = false
    }
    i += 1
  }
  if plain {
    key
  } else {
    "'" + key + "'"
  }
}

///|
/// A value as `.env` should carry it.
fn quote(value : String) -> String {
  let view = value[:]
  let mut plain = view.length() > 0
  let mut i = 0
  while i < view.length() {
    let c = view.at(i).to_int()
    let ok = (c >= 'a'.to_int() && c <= 'z'.to_int()) ||
      (c >= 'A'.to_int() && c <= 'Z'.to_int()) ||
      (c >= '0'.to_int() && c <= '9'.to_int()) ||
      c == '_'.to_int() ||
      c == '.'.to_int() ||
      c == '/'.to_int() ||
      c == ':'.to_int() ||
      c == '-'.to_int() ||
      c == '@'.to_int() ||
      c == '+'.to_int() ||
      c == ','.to_int()
    if !ok {
      plain = false
    }
    i += 1
  }
  if plain {
    return value
  }
  let out = StringBuilder()
  out.write_char('"')
  for c in value {
    match c {
      '\n' => out.write_string("\\n")
      '\r' => out.write_string("\\r")
      '\t' => out.write_string("\\t")
      '"' => out.write_string("\\\"")
      '\\' => out.write_string("\\\\")
      _ => out.write_char(c)
    }
  }
  out.write_char('"')
  out.to_string()
}

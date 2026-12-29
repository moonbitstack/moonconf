// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Write the pairs back, as `store` does: one `key=value` per line, escapes for
/// everything outside printable ASCII, and a `#` comment first when there is one.
///
/// The pairs are written in the order they were read, once each, which is what a
/// person diffing two files wants; the writer this follows writes them in hash
/// order, which is not an order at all.
pub fn dumps(doc : Doc, comment? : String) -> String {
  let out = StringBuilder()
  match comment {
    Some(text) =>
      for line in text.split("\n") {
        out.write_char('#')
        out.write_stringview(line)
        out.write_char('\n')
      }
    None => ()
  }
  for pair in doc.distinct() {
    out.write_string(escape(pair.key, true))
    out.write_char('=')
    out.write_string(escape(pair.value, false))
    out.write_char('\n')
  }
  out.to_string()
}

///|
/// A name or a value as a properties file carries it.
fn escape(text : String, key : Bool) -> String {
  let out = StringBuilder()
  let view = text[:]
  let mut i = 0
  while i < view.length() {
    let code = view.at(i).to_int()
    let c = code.unsafe_to_char()
    if code == '\\'.to_int() {
      out.write_string("\\\\")
    } else if code == '\t'.to_int() {
      out.write_string("\\t")
    } else if code == '\n'.to_int() {
      out.write_string("\\n")
    } else if code == '\r'.to_int() {
      out.write_string("\\r")
    } else if code == '\u{0C}'.to_int() {
      out.write_string("\\f")
    } else if code == ' '.to_int() {
      if i == 0 || key {
        out.write_char('\\')
      }
      out.write_char(' '.to_int().unsafe_to_char())
    } else if code == '='.to_int() ||
      code == ':'.to_int() ||
      code == '#'.to_int() ||
      code == '!'.to_int() {
      out.write_char('\\')
      out.write_char(c)
    } else if code < 0x20 || code > 0x7E {
      out.write_string("\\u")
      let mut shift = 12
      while shift >= 0 {
        let digit = (code >> shift) & 0xF
        out.write_char(
          if digit < 10 {
            ('0'.to_int() + digit).unsafe_to_char()
          } else {
            ('A'.to_int() + digit - 10).unsafe_to_char()
          },
        )
        shift -= 4
      }
    } else {
      out.write_char(c)
    }
    i += 1
  }
  out.to_string()
}

///|
/// The file as the shared tree: one mapping of names to values.
///
/// Properties has no sections and no nesting of its own; a name with dots in it
/// is one name, not a path, because that is what the format says. A caller who
/// wants the dots read as nesting has a path to ask for in the layer above.
pub fn Doc::tree(self : Doc, source~ : String = "") -> @moonconf.Node {
  let table = @moonconf.Table::new()
  for pair in self.distinct() {
    table.set(
      pair.key,
      @moonconf.Node::str(pair.value, source, at=root_at(pair.at)),
    )
  }
  @moonconf.Node::new(@moonconf.Value::Map(table), source, @moonconf.start)
}

///|
/// A position of this package, in the terms the shared tree uses.
fn root_at(at : At) -> @moonconf.At {
  { at: at.at, line: at.line, column: at.column, }
}

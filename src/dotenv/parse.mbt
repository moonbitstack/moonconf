// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
priv struct Reader {
  src : StringView
  mut i : Int32
}

///|
fn is_space(c : Int32) -> Bool {
  c == ' '.to_int() ||
  c == '\t'.to_int() ||
  c == '\u{0B}'.to_int() ||
  c == '\u{0C}'.to_int()
}

///|
fn is_break(c : Int32) -> Bool {
  c == '\n'.to_int() || c == '\r'.to_int()
}

///|
fn Reader::at(self : Reader, index : Int32) -> Int32 {
  if index < self.src.length() {
    self.src.at(index).to_int()
  } else {
    -1
  }
}

///|
fn Reader::here(self : Reader) -> Int32 {
  self.at(self.i)
}

///|
fn Reader::spot(self : Reader, index : Int32) -> At {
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
fn Reader::skip_space(self : Reader) -> Unit {
  while is_space(self.here()) {
    self.i += 1
  }
}

///|
/// Past the end of a line, whichever line ending this text uses.
fn Reader::skip_break(self : Reader) -> Unit {
  if self.here() == '\r'.to_int() && self.at(self.i + 1) == '\n'.to_int() {
    self.i += 2
    return
  }
  if is_break(self.here()) {
    self.i += 1
  }
}

///|
fn Reader::to_eol(self : Reader) -> Unit {
  while self.here() != -1 && !is_break(self.here()) {
    self.i += 1
  }
}

///|
/// One escape in a double-quoted value: the character, and the width.
fn escape_at(text : StringView, index : Int32) -> (Char, Int32) {
  let c = if index < text.length() { text.at(index).to_int() } else { -1 }
  match c {
    0x6E => ('\n', 2)
    0x74 => ('\t', 2)
    0x72 => ('\r', 2)
    0x61 => ('\u{07}', 2)
    0x62 => ('\u{08}', 2)
    0x66 => ('\u{0C}', 2)
    0x76 => ('\u{0B}', 2)
    0x5C => ('\\', 2)
    0x22 => ('"', 2)
    0x27 => ('\'', 2)
    _ => ('\\', 1)
  }
}

///|
/// The name at the current position: `[^=#\s]+`, or a single-quoted key.
fn Reader::name(self : Reader) -> String? {
  if self.here() == '\''.to_int() {
    let start = self.i
    self.i += 1
    while self.here() != -1 &&
          !is_break(self.here()) &&
          self.here() != '\''.to_int() {
      self.i += 1
    }
    if self.here() != '\''.to_int() {
      self.i = start
      return None
    }
    let key = self.src[start + 1:self.i].to_owned()
    self.i += 1
    return Some(key)
  }
  let start = self.i
  while self.here() != -1 &&
        !is_break(self.here()) &&
        self.here() != '='.to_int() &&
        self.here() != '#'.to_int() &&
        !is_space(self.here()) {
    self.i += 1
  }
  if self.i == start {
    return None
  }
  Some(self.src[start:self.i].to_owned())
}

///|
/// The value at the current position, after `=` and its spaces.
fn Reader::value(self : Reader) -> String? {
  let c = self.here()
  if c == '\''.to_int() {
    return self.single_quoted()
  }
  if c == '"'.to_int() {
    return self.double_quoted()
  }
  if c == -1 || is_break(c) {
    return Some("")
  }
  let from = self.i
  self.to_eol()
  let mut stop = self.i
  while stop > from && is_space(self.at(stop - 1)) {
    stop -= 1
  }
  let mut i = from
  while i < stop {
    if self.at(i) == '#'.to_int() && i > from && is_space(self.at(i - 1)) {
      stop = i
      while stop > from && is_space(self.at(stop - 1)) {
        stop -= 1
      }
      break
    }
    i += 1
  }
  Some(self.src[from:stop].to_owned())
}

///|
/// A single-quoted value: `\'` and `\\` are the only escapes, and the value may
/// span lines.
fn Reader::single_quoted(self : Reader) -> String? {
  let start = self.i
  self.i += 1
  let out = StringBuilder()
  while self.here() != -1 && self.here() != '\''.to_int() {
    if self.here() == '\\'.to_int() {
      let next = self.at(self.i + 1)
      if next == '\\'.to_int() || next == '\''.to_int() {
        out.write_char(next.unsafe_to_char())
        self.i += 2
        continue
      }
      out.write_char('\\')
      self.i += 1
      continue
    }
    out.write_char(self.here().unsafe_to_char())
    self.i += 1
  }
  if self.here() != '\''.to_int() {
    self.i = start
    return None
  }
  self.i += 1
  Some(out.to_string())
}

///|
/// A double-quoted value: `\n`, `\t`, `\r`, `\a`, `\b`, `\f`, `\v`, `\\`,
/// `\'` and `\"` are the escapes, and the value may span lines.
fn Reader::double_quoted(self : Reader) -> String? {
  let start = self.i
  self.i += 1
  let out = StringBuilder()
  while self.here() != -1 && self.here() != '"'.to_int() {
    let c = self.here()
    if c == '\\'.to_int() {
      let (decoded, width) = escape_at(self.src, self.i + 1)
      if width == 2 {
        out.write_char(decoded)
        self.i += 2
        continue
      }
      out.write_char('\\')
      self.i += 1
      continue
    }
    if is_break(c) {
      if c == '\r'.to_int() && self.at(self.i + 1) == '\n'.to_int() {
        self.i += 2
      } else {
        self.i += 1
      }
      out.write_char('\n')
      continue
    }
    out.write_char(c.unsafe_to_char())
    self.i += 1
  }
  if self.here() != '"'.to_int() {
    self.i = start
    return None
  }
  self.i += 1
  Some(out.to_string())
}

///|
/// Whether `text` stands at the current position, without consuming it.
fn Reader::starts(self : Reader, text : String) -> Bool {
  let view = text[:]
  let mut i = 0
  while i < view.length() {
    if self.at(self.i + i) != view.at(i).to_int() {
      return false
    }
    i += 1
  }
  true
}

///|
/// Read a `.env` text into its assignments, in file order.
pub fn parse(text : StringView, source~ : String = "") -> Doc raise Refused {
  ignore(source)
  if text.length() > limit {
    raise TooLarge(at={ at: 0, line: 1, column: 1, }, limit~)
  }
  let reader : Reader = { src: text, i: 0, }
  if reader.here() == 0xFEFF {
    reader.i += 1
  }
  let entries = []
  let skipped = []
  while reader.i < text.length() {
    reader.skip_space()
    if reader.here() == -1 {
      break
    }
    if is_break(reader.here()) {
      reader.skip_break()
      continue
    }
    if reader.here() == '#' {
      reader.to_eol()
      reader.skip_break()
      continue
    }
    let start = reader.i
    if reader.here() == 'e'.to_int() &&
      reader.starts("export") &&
      is_space(reader.at(reader.i + 6)) {
      reader.i += 6
      reader.skip_space()
    }
    let key = match reader.name() {
      Some(key) => key
      None => {
        reader.to_eol()
        let text = reader.src[start:reader.i].to_owned()
        skipped.push({ text, at: reader.spot(start), })
        reader.skip_break()
        continue
      }
    }
    reader.skip_space()
    let mut value : String? = None
    if reader.here() == '='.to_int() {
      reader.i += 1
      let spaces = reader.i
      reader.skip_space()
      if reader.i > spaces && reader.here() == '#' {
        value = Some("")
      } else {
        match reader.value() {
          Some(parsed) => value = Some(parsed)
          None => {
            reader.to_eol()
            let text = reader.src[start:reader.i].to_owned()
            skipped.push({ text, at: reader.spot(start), })
            reader.skip_break()
            continue
          }
        }
      }
    }
    reader.skip_space()
    if reader.here() == '#'.to_int() {
      reader.to_eol()
    }
    if reader.here() != -1 && !is_break(reader.here()) {
      reader.to_eol()
      let text = reader.src[start:reader.i].to_owned()
      skipped.push({ text, at: reader.spot(start), })
      reader.skip_break()
      continue
    }
    entries.push({ key, value, at: reader.spot(start), })
    reader.skip_break()
  }
  { entries, skipped, }
}

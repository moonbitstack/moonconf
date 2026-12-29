// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One assignment, with the place it was written.
#derive(Eq, Debug)
pub(all) struct Entry {
  /// The name.
  key : String
  /// The value, with quotes removed and escapes decoded, or nothing when the
  /// line names a variable without giving it a value.
  value : String?
  /// Where the name starts.
  at : At
}

///|
pub extend Entry with Eq::{equal, not_equal}

///|
pub extend Entry with Debug::{to_repr}

///|
/// A line that is not an assignment.
///
/// A `.env` file in the wild has lines from other shells in it, and a reader
/// that stops at the first one is a reader that leaves a program with no
/// configuration. The line is kept here instead, so a caller can log it or fail
/// on it, and the rest of the file still reads.
#derive(Eq, Debug)
pub(all) struct Skipped {
  /// The line as written, without its ending.
  text : String
  /// Where it starts.
  at : At
}

///|
pub extend Skipped with Eq::{equal, not_equal}

///|
pub extend Skipped with Debug::{to_repr}

///|
/// How to read a `.env` file.
#derive(Eq, Debug)
pub(all) struct Knobs {
  /// Whether `${A}` and `${A:-b}` are resolved against the entries above them.
  /// A bootstrap file for a program that reads its own variables wants this off.
  interpolate : Bool
}

///|
pub extend Knobs with Eq::{equal, not_equal}

///|
pub extend Knobs with Debug::{to_repr}

///|
/// Values are resolved as the file is read.
pub let interpolated : Knobs = { interpolate: true, }

///|
/// Values are taken as written.
pub let verbatim : Knobs = { interpolate: false, }

///|
/// The longest text this reader accepts.
pub let limit : Int32 = 1_048_576

///|
/// A read file: the assignments, and the lines that were not ones.
#derive(Eq, Debug)
pub(all) struct Doc {
  /// The assignments, in file order, duplicates included.
  entries : Array[Entry]
  /// The lines that were not assignments, in file order.
  skipped : Array[Skipped]
}

///|
pub extend Doc with Eq::{equal, not_equal}

///|
pub extend Doc with Debug::{to_repr}

///|
/// The names, once each, in the order they first appear.
pub fn Doc::keys(self : Doc) -> Array[String] {
  let out = []
  for entry in self.entries {
    if !out.contains(entry.key) {
      out.push(entry.key)
    }
  }
  out
}

///|
/// The value of `key`, the last one written winning.
pub fn Doc::get(self : Doc, key : String) -> String? {
  let mut found : String? = None
  for entry in self.entries {
    if entry.key == key {
      found = entry.value
    }
  }
  found
}

// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What a reference to a variable that has no value means.
#derive(Eq, Debug)
pub(all) enum Unset {
  /// A reference to nothing is an error. The default, and what `set -u` does:
  /// a missing setting is nearly always the bug, and a diagnostic at the point
  /// of use beats an empty string threaded through the program.
  Fail
  /// A missing variable reads as the empty string. What a shell does without
  /// `set -u`, and what most configuration loaders do.
  Empty
  /// A missing variable leaves the reference as written, `${A}`, so a later
  /// stage can fill it in.
  Keep
}

///|
pub extend Unset with Eq::{equal, not_equal}

///|
pub extend Unset with Debug::{to_repr}

///|
/// How far to expand.
#derive(Eq, Debug)
pub(all) struct Knobs {
  /// What a reference to a variable with no value means.
  unset : Unset
}

///|
pub extend Knobs with Eq::{equal, not_equal}

///|
pub extend Knobs with Debug::{to_repr}

///|
/// A reference to an unset variable is an error.
pub let strict : Knobs = { unset: Fail, }

///|
/// A reference to an unset variable reads as empty.
pub let lenient : Knobs = { unset: Empty, }

///|
/// A reference to an unset variable is left as written.
pub let deferred : Knobs = { unset: Keep, }

///|
/// The limit on nested forms. `${A:-${B:-${C}}}` is three; a text that nests
/// itself a thousand times is a mistake, and the recursion has to stop
/// somewhere short of the stack.
pub let depth : Int32 = 32

///|
/// The variables a text may refer to, and where `${A:=b}` writes.
///
/// Reading is one function and writing is another rather than a map, because
/// the thing a caller has is usually not a map: the process environment cannot
/// be written, a layered configuration writes to its override layer, and a test
/// writes to a small table. A `Vars` with no `set` is read-only, and an
/// assignment through it is refused rather than dropped.
pub(all) struct Vars {
  /// The value of a variable, or nothing when it has none.
  get : (String) -> String?
  /// Where an assignment goes, when there is anywhere to put it.
  set : ((String, String) -> Unit)?
}

///|
/// The variables of a function, which cannot be assigned to.
pub fn Vars::of(get : (String) -> String?) -> Vars {
  { get, set: None, }
}

///|
/// The variables of a function, which an assignment also updates.
pub fn Vars::writing(
  get : (String) -> String?,
  set : (String, String) -> Unit,
) -> Vars {
  { get, set: Some(set), }
}

///|
/// The entries of a map, which an assignment updates.
pub fn Vars::of_map(entries : Map[String, String]) -> Vars {
  {
    get: fn(name) { entries.get(name) },
    set: Some(fn(name, value) { entries.set(name, value) }),
  }
}

///|
/// The value of `name`, or nothing.
pub fn Vars::lookup(self : Vars, name : String) -> String? {
  (self.get)(name)
}

///|
/// Write `name`, answering whether there was anywhere to write it.
pub fn Vars::write(self : Vars, name : String, value : String) -> Bool {
  match self.set {
    Some(write) => {
      write(name, value)
      true
    }
    None => false
  }
}

///|
/// No variables at all.
pub fn Vars::none() -> Vars {
  { get: fn(_) { None }, set: None, }
}

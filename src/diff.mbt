// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// A single field-level change between an old and new configuration tree.
#derive(Eq, Debug)
pub(all) struct FieldChange {
  /// Dotted path of the changed field.
  path : String
  /// Previous value (or `None` when added).
  old : Node?
  /// New value (or `None` when removed).
  new : Node?
  /// Source name of the previous value.
  old_source : String
  /// Source name of the new value.
  new_source : String
}

///|
pub extend FieldChange with Eq::{equal, not_equal}

///|
pub extend FieldChange with Debug::{to_repr}

///|
/// Structured diff between two configuration snapshots for live reload.
#derive(Eq, Debug)
pub(all) struct ConfigDiff {
  /// Fields present only in the new tree.
  added : Array[FieldChange]
  /// Fields present only in the old tree.
  removed : Array[FieldChange]
  /// Fields whose value changed between old and new trees.
  changed : Array[FieldChange]
  /// Deduplicated top-level section names touched by any change.
  affected_sections : Array[String]
}

///|
pub extend ConfigDiff with Eq::{equal, not_equal}

///|
pub extend ConfigDiff with Debug::{to_repr}

///|
/// Whether the diff contains no additions, removals, or modifications.
pub fn ConfigDiff::is_empty(self : ConfigDiff) -> Bool {
  self.added.is_empty() && self.removed.is_empty() && self.changed.is_empty()
}

///|
fn top_section(path : String) -> String {
  match path.find(".") {
    Some(idx) => path[0:idx].to_owned()
    None => path
  }
}

///|
fn record_section(sections : Array[String], path : String) -> Unit {
  if path == "" {
    return
  }
  let top = top_section(path)
  if !sections.contains(top) {
    sections.push(top)
  }
}

///|
fn diff_walk(
  old : Node,
  new : Node,
  path : String,
  added : Array[FieldChange],
  removed : Array[FieldChange],
  changed : Array[FieldChange],
  sections : Array[String],
) -> Unit {
  match (old.value, new.value) {
    (Map(left), Map(right)) => {
      for entry in left.entries {
        let key = entry.0
        let child = if path == "" { key } else { path + "." + key }
        match right.get(key) {
          Some(next) =>
            diff_walk(entry.1, next, child, added, removed, changed, sections)
          None => {
            removed.push({
              path: child,
              old: Some(entry.1),
              new: None,
              old_source: entry.1.source,
              new_source: "",
            })
            record_section(sections, child)
          }
        }
      }
      for entry in right.entries {
        let key = entry.0
        if !left.has(key) {
          let child = if path == "" { key } else { path + "." + key }
          added.push({
            path: child,
            old: None,
            new: Some(entry.1),
            old_source: "",
            new_source: entry.1.source,
          })
          record_section(sections, child)
        }
      }
    }
    (_, _) =>
      if old.value != new.value {
        changed.push({
          path,
          old: Some(old),
          new: Some(new),
          old_source: old.source,
          new_source: new.source,
        })
        record_section(sections, path)
      }
  }
}

///|
/// Compute a structured configuration diff between `old` and `new`, optionally
/// redacting sensitive paths before comparing or emitting change entries.
pub fn diff(
  old : Node,
  new : Node,
  redact~ : ArrayView[String] = [],
) -> ConfigDiff {
  let left = if redact.is_empty() { old } else { old.redact(redact) }
  let right = if redact.is_empty() { new } else { new.redact(redact) }
  let added : Array[FieldChange] = []
  let removed : Array[FieldChange] = []
  let changed : Array[FieldChange] = []
  let affected_sections : Array[String] = []
  diff_walk(left, right, "", added, removed, changed, affected_sections)
  { added, removed, changed, affected_sections, }
}

// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Placeholder emitted everywhere a secret value is rendered or redacted.
pub let redacted : String = "[REDACTED]"

///|
/// Wrapper that prevents accidental plaintext leakage through `Show`, `Debug`,
/// or `ToJson`. Access the inner value explicitly with [`Secret::expose`].
pub struct Secret[T] {
  /// Wrapped value hidden from `Show`, `Debug`, and `ToJson`.
  inner : T
}

///|
/// Wrap a sensitive value so formatting and serialization redact it.
pub fn[T] Secret::new(value : T) -> Secret[T] {
  { inner: value, }
}

///|
/// Explicitly reveal the underlying secret value.
pub fn[T] Secret::expose(self : Secret[T]) -> T {
  self.inner
}

///|
pub impl[T] Show for Secret[T] with fn to_string(_self) {
  redacted
}

///|
pub impl[T] Debug for Secret[T] with fn to_repr(_self) {
  @debug.Repr::string(redacted)
}

///|
pub impl[T] ToJson for Secret[T] with fn to_json(_self) {
  Json::string(redacted)
}

///|
/// Match a dotted `path` against a simple wildcard pattern (`*` matches any
/// single segment or substring when used in `*.password`).
pub fn matches_pattern(path : String, pattern : String) -> Bool {
  if pattern == path || pattern == "*" {
    return true
  }
  if pattern.has_prefix("*.") {
    let suffix = pattern[1:].to_owned()
    return path.has_suffix(suffix)
  }
  if pattern.has_suffix(".*") {
    let prefix = pattern[0:pattern.length() - 1].to_owned()
    return path.has_prefix(prefix)
  }
  let p_segs = path.split(".").to_array()
  let pat_segs = pattern.split(".").to_array()
  if p_segs.length() != pat_segs.length() {
    return false
  }
  let mut i = 0
  while i < p_segs.length() {
    if pat_segs[i] != "*" && pat_segs[i] != p_segs[i] {
      return false
    }
    i += 1
  }
  true
}

///|
fn is_sensitive(path : String, patterns : ArrayView[String]) -> Bool {
  for pattern in patterns {
    if matches_pattern(path, pattern) {
      return true
    }
  }
  false
}

///|
fn redact_at(node : Node, path : String, patterns : ArrayView[String]) -> Node {
  if path != "" && is_sensitive(path, patterns) {
    return Node::str(redacted, node.source, at=node.at)
  }
  match node.value {
    Map(table) => {
      let out = Table::new()
      for entry in table.entries {
        let child = if path == "" { entry.0 } else { path + "." + entry.0 }
        out.set(entry.0, redact_at(entry.1, child, patterns))
      }
      Node::new(Map(out), node.source, node.at)
    }
    List(items) => {
      let out = []
      let mut i = 0
      for item in items {
        let child = if path == "" {
          i.to_string()
        } else {
          path + "." + i.to_string()
        }
        out.push(redact_at(item, child, patterns))
        i += 1
      }
      Node::new(List(out), node.source, node.at)
    }
    _ => node.copy()
  }
}

///|
/// Return a copy of `self` with every leaf or subtree matching any pattern in
/// `patterns` (e.g. `["*.password", "*.api_key"]`) replaced by `"[REDACTED]"`.
pub fn Node::redact(self : Node, patterns : ArrayView[String]) -> Node {
  redact_at(self, "", patterns)
}

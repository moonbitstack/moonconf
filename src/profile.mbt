// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Extract and deeply merge a named profile overlay from a multi-profile root
/// mapping (e.g. `[default]` + `[prod]`), preserving original `At` positions.
pub fn extract_profile(
  node : Node,
  active : String,
  default_profile~ : String = "default",
) -> Source raise Refused {
  let table = node.table()
  let empty = Node::new(Map(Table::new()), node.source, node.at)
  let base = match table.get(default_profile) {
    Some(section) => section.copy()
    None => empty
  }
  let merged = if active != "" && active != default_profile {
    match table.get(active) {
      Some(overlay) => base.merge(overlay)
      None => base
    }
  } else {
    base
  }
  let name = if active == "" {
    "profile:" + default_profile
  } else {
    "profile:" + active
  }
  Source::new(File, name, merged)
}

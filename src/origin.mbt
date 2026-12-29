// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// One layer's contribution to a leaf configuration key.
#derive(Eq, Debug)
pub(all) struct Origin {
  /// The tier of the source that contributed this value.
  tier : Tier
  /// Source label (file name, `env:KEY`, `defaults`, etc.).
  source : String
  /// Line and column position inside the source.
  at : At
  /// Concise textual preview of the value.
  preview : String
}

///|
pub extend Origin with Eq::{equal, not_equal}

///|
pub extend Origin with Debug::{to_repr}

///|
/// Winning origin and every lower-precedence origin it shadowed for a key.
#derive(Eq, Debug)
pub(all) struct Provenance {
  /// The origin whose value is active in the merged tree.
  winner : Origin
  /// Previously recorded origins shadowed by `winner`, weakest first.
  shadowed : Array[Origin]
}

///|
pub extend Provenance with Eq::{equal, not_equal}

///|
pub extend Provenance with Debug::{to_repr}

///|
fn preview_of(node : Node) -> String {
  match node.value {
    Null => "null"
    Bool(b) => b.to_string()
    Int(n) => n.to_string()
    Real(x) => x.to_string()
    Text(s) => s
    List(items) => "[" + items.length().to_string() + " items]"
    Map(table) => "{" + table.length().to_string() + " keys}"
  }
}

///|
fn record_leaves(
  node : Node,
  tier : Tier,
  fallback_source : String,
  path : String,
  out : Map[String, Provenance],
) -> Unit {
  match node.value {
    Map(table) =>
      for entry in table.entries {
        let child = if path == "" { entry.0 } else { path + "." + entry.0 }
        record_leaves(entry.1, tier, fallback_source, child, out)
      }
    _ => {
      let origin : Origin = {
        tier,
        source: if node.source == "" {
          fallback_source
        } else {
          node.source
        },
        at: node.at,
        preview: preview_of(node),
      }
      match out.get(path) {
        Some(prev) => {
          let shadowed = prev.shadowed.copy()
          shadowed.push(prev.winner)
          out.set(path, { winner: origin, shadowed, })
        }
        None => out.set(path, { winner: origin, shadowed: [], })
      }
    }
  }
}

///|
/// Merge a stack of sources like [`merge`], and also return a full provenance
/// audit map from every leaf path to its winning origin and shadowed chain.
pub fn explain(
  sources : ArrayView[Source],
  knobs? : Knobs,
) -> (Node, Map[String, Provenance]) raise Refused {
  let knobs = knobs.unwrap_or(layered)
  let ranked = []
  let mut index = 0
  for source in sources {
    ranked.push((rank(source.tier, knobs), index, source))
    index += 1
  }
  let mut i = 1
  while i < ranked.length() {
    let item = ranked[i]
    let mut j = i
    while j > 0 && ranked[j - 1].0 > item.0 {
      ranked[j] = ranked[j - 1]
      j -= 1
    }
    ranked[j] = item
    i += 1
  }
  let history : Map[String, Provenance] = Map([])
  let mut acc = Node::new(Map(Table::new()), "", start)
  for entry in ranked {
    let src = entry.2
    record_leaves(src.node, src.tier, src.name, "", history)
    acc = acc.merge(src.node, clash=knobs.clash, strict=knobs.strict)
  }
  (acc, history)
}

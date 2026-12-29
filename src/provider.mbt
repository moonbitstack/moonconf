// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Open contract for custom configuration sources (Consul/Etcd snapshots, CLI
/// flags, in-memory fixtures) feeding into [`merge`] or [`explain`].
pub(open) trait Provider {
  /// Load this provider's contribution as a [`Source`].
  fn load(Self) -> Source raise Refused
}

///|
/// Open contract for custom pre-bind node resolvers (e.g. decrypting
/// `ENC[...]` envelopes or dereferencing `vault:`/`file://` pointers).
pub(open) trait ValueResolver {
  /// Return `Some(replacement)` to rewrite `node`, or `None` to leave it as is.
  fn resolve(Self, path : String, node : Node) -> Node? raise Refused
}

///|
/// Load every provider in order into a list of [`Source`] layers.
pub fn load_sources(
  providers : ArrayView[&Provider],
) -> Array[Source] raise Refused {
  let out : Array[Source] = []
  for provider in providers {
    out.push(provider.load())
  }
  out
}

///|
fn resolve_walk(
  node : Node,
  path : String,
  resolvers : ArrayView[&ValueResolver],
) -> Node raise Refused {
  let mut current = node
  for resolver in resolvers {
    match resolver.resolve(path, current) {
      Some(next) => current = next
      None => ()
    }
  }
  match current.value {
    Map(table) => {
      let out = Table::new()
      for entry in table.entries {
        let child = if path == "" { entry.0 } else { path + "." + entry.0 }
        out.set(entry.0, resolve_walk(entry.1, child, resolvers))
      }
      Node::new(Map(out), current.source, current.at)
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
        out.push(resolve_walk(item, child, resolvers))
        i += 1
      }
      Node::new(List(out), current.source, current.at)
    }
    _ => current
  }
}

///|
/// Walk `node` and apply each [`ValueResolver`] in order to every node and leaf.
pub fn resolve_values(
  node : Node,
  resolvers : ArrayView[&ValueResolver],
) -> Node raise Refused {
  resolve_walk(node, "", resolvers)
}

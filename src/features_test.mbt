// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
#derive(Eq, Debug)
struct AppCfg {
  host : String
  port : Int32
}

///|
impl @json.FromJson for AppCfg with fn from_json(json, _path) {
  match json {
    Object(map) =>
      match (map.get("host"), map.get("port")) {
        (Some(String(host)), Some(Number(port, ..))) =>
          { host, port: port.to_int(), }
        _ => abort("invalid AppCfg")
      }
    _ => abort("expected object")
  }
}

///|
priv struct MemProvider {
  source : @moonconf.Source
}

///|
impl @moonconf.Provider for MemProvider with fn load(self) {
  self.source
}

///|
priv struct VaultResolver {
  secrets : Map[String, String]
}

///|
impl @moonconf.ValueResolver for VaultResolver with fn resolve(
  self,
  _path,
  node,
) {
  match node.value {
    Text(s) =>
      if s.has_prefix("vault:") {
        let key = s[6:].to_owned()
        match self.secrets.get(key) {
          Some(plain) =>
            Some(@moonconf.Node::str(plain, "vault:" + key, at=node.at))
          None => None
        }
      } else {
        None
      }
    _ => None
  }
}

///|
test "of_env strips prefix, splits nested keys, and parses literals" {
  let env : Map[String, String] = Map([
    ("APP__SERVER__HOST", "0.0.0.0"),
    ("APP__SERVER__PORT", "8080"),
    ("APP__DEBUG", "true"),
    ("APP__TAGS", "[\"api\",\"v1\"]"),
    ("OTHER_KEY", "ignored"),
  ])
  let src = @moonconf.of_env(env, prefix="APP__")
  assert_eq(src.tier, @moonconf.Tier::Env)
  assert_eq(src.node.need_text("server.host"), "0.0.0.0")
  assert_eq(src.node.need_int("server.port"), 8080L)
  assert_true(src.node.need_bool("debug"))
  assert_eq(src.node.need("server.port").source, "env:APP__SERVER__PORT")
  assert_eq(src.node["server.port"].unwrap().int(), 8080L)
  assert_eq(src.node.find("tags.1").unwrap().text(), "v1")
  assert_false(src.node.has("other_key"))
}

///|
test "explain tracks full provenance shadowed chain" {
  let d = @moonconf.Source::new(
    Default,
    "defaults",
    @moonconf.of_json("{\"db\":{\"port\":5432}}", source="defaults"),
  )
  let f = @moonconf.Source::new(
    File,
    "app.toml",
    @moonconf.of_toml("[db]\nport = 5433\n", source="app.toml"),
  )
  let e = @moonconf.of_env(Map([("APP__DB__PORT", "5434")]), prefix="APP__")
  let o = @moonconf.Source::new(
    Override,
    "cli",
    @moonconf.of_json("{\"db\":{\"port\":5435}}", source="cli"),
  )
  let (merged, prov) = @moonconf.explain([o, d, e, f])
  assert_eq(merged.need_int("db.port"), 5435L)
  let p = prov["db.port"]
  assert_eq(p.winner.tier, @moonconf.Tier::Override)
  assert_eq(p.winner.source, "cli")
  assert_eq(p.shadowed.length(), 3)
  assert_eq(p.shadowed[0].tier, @moonconf.Tier::Default)
  assert_eq(p.shadowed[1].tier, @moonconf.Tier::File)
  assert_eq(p.shadowed[2].tier, @moonconf.Tier::Env)
}

///|
test "Secret and Node::redact never leak plaintext" {
  let raw = "s3cr3t-pw-9981"
  let sec = @moonconf.Secret::new(raw)
  assert_eq(Show::to_string(sec), "[REDACTED]")
  assert_eq("\{sec}", "[REDACTED]")
  assert_eq(ToJson::to_json(sec).stringify(), "\"[REDACTED]\"")
  assert_false(Debug::to_repr(sec).to_string().contains(raw))
  assert_eq(sec.expose(), raw)
  let tree = @moonconf.of_json(
    "{\"db\":{\"host\":\"localhost\",\"password\":\"s3cr3t-pw-9981\"},\"api_key\":\"tok-xyz\"}",
    source="app.json",
  )
  let masked = tree.redact(["*.password", "api_key"])
  assert_eq(masked.need_text("db.host"), "localhost")
  assert_eq(masked.need_text("db.password"), "[REDACTED]")
  assert_eq(masked.need_text("api_key"), "[REDACTED]")
  assert_false(@moonconf.native(masked).stringify().contains(raw))
}

///|
test "diff detects added, removed, changed, affected_sections, and redacts" {
  let old = @moonconf.of_json(
    "{\"db\":{\"host\":\"a\",\"pool\":4,\"password\":\"old-pw\"},\"old_flag\":true}",
    source="v1.json",
  )
  let next = @moonconf.of_json(
    "{\"db\":{\"host\":\"a\",\"pool\":8,\"password\":\"new-pw\"},\"new_flag\":false}",
    source="v2.json",
  )
  assert_true(@moonconf.diff(old, old).is_empty())
  let d = @moonconf.diff(old, next, redact=["*.password"])
  assert_eq(d.added.length(), 1)
  assert_eq(d.added[0].path, "new_flag")
  assert_eq(d.removed.length(), 1)
  assert_eq(d.removed[0].path, "old_flag")
  assert_eq(d.changed.length(), 1)
  assert_eq(d.changed[0].path, "db.pool")
  assert_true(d.affected_sections.contains("db"))
  assert_false(d.affected_sections.contains("db.pool"))
}

///|
test "extract_profile overlays active profile over default" {
  let root = @moonconf.of_toml(
    "[default]\nhost = \"localhost\"\nport = 8080\n\n[prod]\nport = 443\n",
    source="config.toml",
  )
  let src = @moonconf.extract_profile(root, "prod")
  assert_eq(src.node.need_text("host"), "localhost")
  assert_eq(src.node.need_int("port"), 443L)
  assert_eq(src.node.need("port").source, "config.toml")
}

///|
test "Provider and ValueResolver open traits work end to end" {
  let p : MemProvider = {
    source: @moonconf.Source::new(
      File,
      "mem",
      @moonconf.of_json(
        "{\"host\":\"db.internal\",\"password\":\"vault:db_pass\"}",
        source="mem",
      ),
    ),
  }
  let sources = @moonconf.load_sources([p])
  let merged = @moonconf.merge(sources)
  let resolver : VaultResolver = {
    secrets: Map([("db_pass", "decrypted-42")]),
  }
  let resolved = @moonconf.resolve_values(merged, [resolver])
  assert_eq(resolved.need_text("password"), "decrypted-42")
  assert_eq(resolved.need("password").source, "vault:db_pass")
}

///|
test "bind_as decodes typed struct and enforces check hook" {
  let model = @moonmodel.Model::new("AppCfg", [
    @moonmodel.Field::new("host", @moonmodel.Text),
    @moonmodel.Field::new("port", @moonmodel.Int),
  ])
  let node = @moonconf.of_json("{\"host\":\"localhost\",\"port\":8080}")
  let cfg : AppCfg = @moonconf.bind_as(node, model, check=fn(json) {
    match json {
      Object(m) =>
        match m.get("port") {
          Some(Number(p, ..)) =>
            if p > 0.0 && p < 65536.0 {
              None
            } else {
              Some("port out of range")
            }
          _ => Some("missing port")
        }
      _ => Some("expected object")
    }
  })
  assert_eq(cfg.host, "localhost")
  assert_eq(cfg.port, 8080)
  let bad = @moonconf.of_json("{\"host\":\"localhost\",\"port\":99999}")
  let failed = try {
    let _ : AppCfg = @moonconf.bind_as(bad, model, check=fn(json) {
      match json {
        Object(m) =>
          match m.get("port") {
            Some(Number(p, ..)) =>
              if p > 0.0 && p < 65536.0 {
                None
              } else {
                Some("port out of range")
              }
            _ => Some("missing port")
          }
        _ => Some("expected object")
      }
    })
    false
  } catch {
    Format(why~, ..) => why.contains("port out of range")
    _ => false
  }
  assert_true(failed)
}

///|
test "Knobs::resolve returns override or base preset" {
  let k1 = @moonconf.Knobs::resolve()
  assert_eq(k1.order, @moonconf.layered.order)
  let strict_knobs : @moonconf.Knobs = {
    order: [Env, File],
    clash: Ignore,
    strict: true,
  }
  let k2 = @moonconf.Knobs::resolve(over=strict_knobs)
  assert_true(k2.strict)
}

///|
test "expand resolve_var detects reference cycle with full chain" {
  let vars = @expand.Vars::of_map(Map([("A", "${B}"), ("B", "${A}")]))
  let caught = try {
    ignore(@expand.resolve_var("A", vars))
    []
  } catch {
    @expand.Refused::Cycle(chain~, ..) => chain
    _ => []
  }
  assert_eq(caught, ["A", "B", "A"])
}

///|
test "hocon duration and byte size parsers" {
  assert_eq(@hocon.parse_duration("500ms"), Some(500L))
  assert_eq(@hocon.parse_duration("5s"), Some(5000L))
  assert_eq(@hocon.parse_duration("2m"), Some(120_000L))
  assert_eq(@hocon.parse_duration("1h"), Some(3_600_000L))
  assert_eq(@hocon.parse_duration("1d"), Some(86_400_000L))
  assert_eq(@hocon.parse_duration("nope"), None)
  assert_eq(@hocon.parse_bytes("1KiB"), Some(1024L))
  assert_eq(@hocon.parse_bytes("2MiB"), Some(2_097_152L))
  assert_eq(@hocon.parse_bytes("1KB"), Some(1000L))
  assert_eq(@hocon.parse_bytes("1GB"), Some(1_000_000_000L))
  assert_eq(@hocon.parse_bytes("bad"), None)
}

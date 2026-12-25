// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
test "conformance(ini): Python configparser defaults, delimiters, continuation, tree and roundtrip" {
  let raw =
    #|[DEFAULT]
    #|host = localhost
    #|
    #|[db]
    #|port : 5432
    #|dsn = postgres://%(host)s:%(port)s/app
    #|note = first line
    #|  second line
    #|
  let doc = @ini.parse(raw)
  assert_eq(doc.sections(), ["db"])
  assert_eq(doc.get("db", "host"), "localhost")
  assert_eq(doc.get("db", "port"), "5432")
  assert_eq(doc.get("db", "dsn"), "postgres://localhost:5432/app")
  assert_eq(doc.get("db", "note"), "first line\nsecond line")
  let tree = doc.tree(source="app.ini")
  assert_eq(tree.need_text("db.dsn"), "postgres://localhost:5432/app")
  let dumped = @ini.dumps(doc)
  let reparsed = @ini.parse(dumped)
  assert_eq(reparsed.get("db", "dsn"), "postgres://localhost:5432/app")
}

///|
test "conformance(props): OpenJDK java.util.Properties unicode escapes, delimiters, continuations and ISO-8859-1" {
  let raw =
    #|# Java properties conformance vector
    #|greeting=\u4f60\u597d
    #|a\=b\:c = escaped-key
    #|long.line = alpha \
    #|    beta
    #|
  let doc = @props.parse(raw)
  assert_eq(doc.get("greeting"), Some("你好"))
  assert_eq(doc.get("a=b:c"), Some("escaped-key"))
  assert_eq(doc.get("long.line"), Some("alpha beta"))
  // ISO-8859-1 byte loading maps 0xE9 -> U+00E9 ('é')
  let latin1 = @props.load(b"city=Montr\xe9al\n"[:])
  assert_eq(latin1.get("city"), Some("Montréal"))
  let round = @props.parse(@props.dumps(doc))
  assert_eq(round.get("greeting"), Some("你好"))
  assert_eq(round.get("a=b:c"), Some("escaped-key"))
}

///|
test "conformance(dotenv): python-dotenv quotes, inline comment boundary, top-down expansion and skipped lines" {
  let raw =
    #|export HOST=db.local
    #|HASH_VAL=a#b
    #|TRIM_COMMENT=a # trailing comment
    #|SINGLE='keep\nliteral\'ok'
    #|DOUBLE="line1\n${HOST}"
    #|not an assignment
    #|
  let doc = @dotenv.parse(raw, source=".env")
  assert_eq(doc.skipped.length(), 1)
  assert_eq(doc.skipped[0].text, "not an assignment")
  let env = @dotenv.load(raw, source=".env")
  assert_eq(env.get("HOST"), Some("db.local"))
  assert_eq(env.get("HASH_VAL"), Some("a#b"))
  assert_eq(env.get("TRIM_COMMENT"), Some("a"))
  assert_eq(env.get("SINGLE"), Some("keep\\nliteral'ok"))
  assert_eq(env.get("DOUBLE"), Some("line1\ndb.local"))
}

///|
test "conformance(expand): POSIX parameter operators, escaping and unset modes" {
  let vars = @expand.Vars::of_map(
    Map([("PORT", "8080"), ("EMPTY", ""), ("NAME", "moonconf")]),
  )
  assert_eq(@expand.expand("${PORT:-80}", vars), "8080")
  assert_eq(@expand.expand("${EMPTY:-80}", vars), "80")
  assert_eq(@expand.expand("${EMPTY-80}", vars), "")
  assert_eq(@expand.expand("${PORT:+set}", vars), "set")
  assert_eq(@expand.expand("${MISSING:+set}", vars), "")
  assert_eq(@expand.expand("${#NAME}", vars), "8")
  assert_eq(@expand.expand("\\${PORT}", vars), "${PORT}")
  assert_eq(@expand.expand("${UNSET}", vars, knobs=@expand.lenient), "")
  assert_eq(
    @expand.expand("${UNSET}", vars, knobs=@expand.deferred),
    "${UNSET}",
  )
  let missing_err = try {
    ignore(@expand.expand("${MISSING:?must set}", vars))
    false
  } catch {
    @expand.Required(name~, why~, ..) => name == "MISSING" && why == "must set"
    _ => false
  }
  assert_true(missing_err)
}

///|
test "conformance(hocon): Typesafe Config deep merge, self-reference, optional substitution, includes and cycles" {
  let base_conf =
    #|db {
    #|  host = "127.0.0.1"
    #|  port = 5432
    #|}
    #|tags = ["core"]
    #|
  let main_conf =
    #|include "base.conf"
    #|db {
    #|  port = 6432
    #|}
    #|tags = ${tags} ["prod"]
    #|opt = ${?NO_SUCH_VAR}
    #|url = "pg://"${db.host}":"${db.port}
    #|
  let knobs = @hocon.Knobs::with_includes(fn(kind, target) {
    ignore(kind)
    if target == "base.conf" {
      Some(base_conf)
    } else {
      None
    }
  })
  let node = @hocon.parse(main_conf, knobs~, source="main.conf")
  assert_eq(node.need_text("db.host"), "127.0.0.1")
  assert_eq(node.need_int("db.port"), 6432L)
  assert_eq(node.need_text("url"), "pg://127.0.0.1:6432")
  assert_eq(node.need_text("tags.0"), "core")
  assert_eq(node.need_text("tags.1"), "prod")
  assert_eq(node.has("opt"), false)

  let cycled = try {
    ignore(@hocon.parse("a = ${b}\nb = ${a}\n", knobs=@hocon.plain))
    false
  } catch {
    @hocon.Cycle(..) => true
    _ => false
  }
  assert_true(cycled)
}

///|
test "conformance(hcl): HCL 2 native, JSON syntax, standard functions, templates and for grouping" {
  let ctx = @hcl.standard().bind("env", @moonconf.Node::str("prod", "vars"))
  let src =
    #|name = upper(coalesce("", "service"))
    #|joined = join("-", ["web", env])
    #|banner = "%{ if env == \"prod\" }LIVE%{ else }DEV%{ endif }"
    #|grouped = { for p in [{ k = "a", v = 1 }, { k = "a", v = 2 }, { k = "b", v = 3 }] : p.k => p.v... }
    #|server "api" {
    #|  port = 8000 + 80
    #|}
    #|
  let body = @hcl.parse(src, context=ctx, source="app.hcl")
  assert_eq(body.get("name").unwrap().text(), "SERVICE")
  assert_eq(body.get("joined").unwrap().text(), "web-prod")
  assert_eq(body.get("banner").unwrap().text(), "LIVE")
  let tree = body.tree("app.hcl")
  assert_eq(tree.need_int("grouped.a.0"), 1L)
  assert_eq(tree.need_int("grouped.a.1"), 2L)
  assert_eq(tree.need_int("grouped.b.0"), 3L)
  let servers = body.blocks_of("server")
  assert_eq(servers.length(), 1)
  assert_eq(servers[0].labels, ["api"])
  assert_eq(servers[0].body.get("port").unwrap().int(), 8080L)

  let json_body = @hcl.parse_json(
    "{\"region\": \"ap-northeast-1\", \"server\": {\"api\": {\"port\": 9090}}}",
    source="app.hcl.json",
  )
  assert_eq(json_body.get("region").unwrap().text(), "ap-northeast-1")
  assert_eq(
    json_body.blocks_of("server")[0].body.get("port").unwrap().int(),
    9090L,
  )
}

///|
test "conformance(pipeline): four-tier merge across ini, toml, dotenv and hocon with model bind, validate and strict clash" {
  let defaults = @ini.parse(
    "[app]\nhost = 127.0.0.1\nport = 8000\ndebug = false\n",
  ).tree(source="defaults.ini")
  let toml_file = @moonconf.of_toml(
    "[app]\nport = 8080\n",
    source="config.toml",
  )
  let hocon_env = @hocon.parse(
    "app { host = \"0.0.0.0\", debug = \"true\" }\n",
    knobs=@hocon.plain,
    source="env.conf",
  )
  let override_node = @moonconf.Node::map(
    [
      (
        "app",
        @moonconf.Node::map(
          [("port", @moonconf.Node::str("9443", "cli"))],
          "cli",
        ),
      ),
    ],
    "cli",
  )
  let merged = @moonconf.merge([
    @moonconf.Source::new(@moonconf.Override, "cli", override_node),
    @moonconf.Source::new(@moonconf.Default, "defaults.ini", defaults),
    @moonconf.Source::new(@moonconf.Env, "env.conf", hocon_env),
    @moonconf.Source::new(@moonconf.File, "config.toml", toml_file),
  ])
  let app_model = @moonmodel.Model::new("App", [
    @moonmodel.Field::new("host", @moonmodel.Type::Text, required=true),
    @moonmodel.Field::new("port", @moonmodel.Type::Int, required=true),
    @moonmodel.Field::new("debug", @moonmodel.Type::Bool, required=true),
    @moonmodel.Field::new(
      "workers",
      @moonmodel.Type::Int,
      default=@json.Json::number(4.0),
    ),
  ])
  let bound = @moonconf.bind(merged.need("app"), app_model)
  assert_eq(
    bound.stringify(),
    "{\"host\":\"0.0.0.0\",\"port\":9443,\"debug\":true,\"workers\":4}",
  )
  // validate collects every refusal instead of stopping on the first
  let broken = @moonconf.Node::map(
    [
      ("port", @moonconf.Node::str("not-a-number", "bad.env")),
      ("debug", @moonconf.Node::str("maybe", "bad.env")),
    ],
    "bad.env",
  )
  let issues = @moonconf.validate(broken, app_model)
  assert_true(issues.length() >= 3)

  // strict clash attributes both competing sources and line:col positions
  let same_tier_a = @moonconf.of_toml("port = 1\n", source="first.toml")
  let same_tier_b = @moonconf.of_toml("port = 2\n", source="second.toml")
  let strict : @moonconf.Knobs = {
    ..@moonconf.layered,
    order: [@moonconf.File],
    strict: true,
  }
  let clash_ok = try {
    ignore(
      @moonconf.merge(
        [
          @moonconf.Source::new(@moonconf.File, "first.toml", same_tier_a),
          @moonconf.Source::new(@moonconf.File, "second.toml", same_tier_b),
        ],
        knobs=strict,
      ),
    )
    false
  } catch {
    @moonconf.Clash(path~, first~, second~) =>
      path == "port" &&
      first.has_prefix("first.toml@") &&
      second.has_prefix("second.toml@")
    _ => false
  }
  assert_true(clash_ok)
}

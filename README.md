<h1 align="center">moonconf</h1>

<p align="center"><strong>Four sources. One reading.</strong></p>

<p align="center">
  <a href="https://moonbitstack.github.io/moonconf/">Home</a> ·
  <a href="https://moonbitstack.github.io/moonconf/guide.html">Guide</a> ·
  <a href="https://moonbitstack.github.io/moonconf/api.html">API</a> ·
  <a href="https://mooncakes.io/docs/moonbitstack/moonconf">Mooncakes</a>
</p>

<p align="center">
  <code>moon add moonbitstack/moonconf</code>
</p>

Configuration for MoonBit: the formats a deployment actually ships — INI, Java
properties, `.env`, HOCON and HCL — read into one tree, layered in the order a
program wants them, checked against a model, and bound to typed values. Every
value keeps the source and line it came from, so a refusal can say where the
value was written.

This package reads bytes and builds mappings. It does not open files or fetch a
URL: a caller reads its sources and hands them in, which is what makes every part
of it testable on every target. The one exception is the process environment,
which a HOCON document consults for a name it does not define — that is what the
format means by a substitution, and it is a lookup rather than a read of a
stream.

## The tree

Every reader produces the same tree, so a value from an INI file and a value from
the environment can be compared, merged and bound the same way.

```moonbit check
test {
  let node = @moonconf.Node::map([
    ("db", @moonconf.Node::map([("host", @moonconf.Node::str("localhost", "app.ini"))], "app.ini")),
  ], "app.ini")
  assert_eq(node.need_text("db.host"), "localhost")
}
```

- A value is `null`, `boolean`, `integer`, `real`, `text`, a `list`, or a
  `mapping`. An integer stays an integer, so `8080` is not printed back as
  `8080.0`.
- A mapping remembers the order its members were written in, so a file written
  back is the file that was read.
- Every value carries the source it came from and the position in it, which is
  what an error message needs to be useful.

Lookups use a dotted path; a segment of digits indexes a list, and `\.` is a
literal dot.

```moonbit check
test {
  let node = @moonconf.Node::map([
    ("servers", @moonconf.Node::seq([
      @moonconf.Node::str("one", "app.conf"),
      @moonconf.Node::str("two", "app.conf"),
    ], "app.conf")),
  ], "app.conf")
  assert_eq(node.need_text("servers.1"), "two")
}
```

## Layers

A configuration is usually four answers to the same question, and the last one
said is the one meant. `merge` takes them in any order and settles it by tier.

```moonbit check
test {
  let defaults = @moonconf.Node::map([
    ("port", @moonconf.Node::num(5432, "defaults")),
  ], "defaults")
  let file = @moonconf.Node::map([
    ("port", @moonconf.Node::num(6432, "app.ini")),
  ], "app.ini")
  let merged = @moonconf.merge([
    @moonconf.Source::new(@moonconf.File, "app.ini", file),
    @moonconf.Source::new(@moonconf.Default, "defaults", defaults),
  ])
  assert_eq(merged.need_int("port"), 6432L)
}
```

- The tiers run `Default`, `File`, `Env`, `Override`. The `order` field of
  `Knobs` lists them weakest first, so the stack can be reversed — a patch read
  *under* a document — without touching a parser.
- Mappings merge member by member: a later file that sets one key under `db`
  keeps the rest of the earlier file's `db`. Lists replace, because a list is one
  decision.
- A value two layers set differently is taken from the stronger one by
  default. `strict: true` makes it an error that names both positions; otherwise
  `clash` decides, with [moonknob](https://github.com/moonbitstack/moonknob)'s
  tiers: `Ignore`, `Warn(f)` for one line about it, `Panic`, or `Handle(f)`,
  where `Handle(c => c.base)` keeps the weaker layer.

## Formats

| Package | Reads | Writes | Knobs |
|:--|:--|:--|:--|
| `moonconf/ini` | sections, `=` or `:`, continuations, defaults, two interpolations | yes | `standard`, `extended`, `literal` |
| `moonconf/props` | Java properties, ISO-8859-1 and escapes | yes | — |
| `moonconf/dotenv` | `.env` with quotes, escapes, continuation and references | yes | `interpolated`, `verbatim` |
| `moonconf/expand` | POSIX parameter expansion | — | `strict`, `lenient`, `deferred` |
| `moonconf/hocon` | JSON with relaxed punctuation, merging, references, includes | — | `ambient`, `plain`, `with_includes`, `with_fallback` |
| `moonconf/hcl` | HCL 2 native and JSON syntax, evaluated against a context | — | `Context`, `standard` |

### INI

<!-- nocheck -->
```ini
[DEFAULT]
host = localhost

[db]
port = 5432
url = postgres://%(host)s/db
```

```moonbit check
test {
  let doc = @ini.parse("[db]\nport = 5432\nurl = postgres://localhost/db\n")
  assert_eq(doc.get("db", "url"), "postgres://localhost/db")
  assert_eq(doc.sections(), ["db"])
}
```

`doc.tree()` turns a document into the shared tree: one mapping per section, with
the defaults folded in and the references resolved.

### Properties

<!-- nocheck -->
```properties
# a note
db.host=localhost
greeting=\u4f60\u597d
```

```moonbit check
test {
  let doc = @props.parse("db.host=localhost\n")
  assert_eq(doc.get("db.host"), Some("localhost"))
}
```

Names are names, not paths: `db.host` is one key. `load` takes bytes as
ISO-8859-1, one byte to one character; `parse` takes text.

### `.env`

<!-- nocheck -->
```dotenv
export HOST=localhost
DSN="postgres://${HOST}/app"
GREETING='it\'s here'
```

```moonbit check
test {
  let env = @dotenv.load("HOST=localhost\nDSN=\"postgres://${HOST}/app\"\n")
  assert_eq(env.get("DSN"), Some("postgres://localhost/app"))
}
```

A reference sees the entries above it, so the order in the file is the order of
evaluation. A later assignment wins. The two kinds of quote differ in their
escapes, not in whether a reference is expanded: inside single quotes only `\'`
and `\\` mean anything, while double quotes also take `\n`, `\t`, `\r` and the
rest. A `#` starts a comment at the beginning of a line or after whitespace, and
is part of the value when a character comes before it, so `a#b` is a value and
`a # b` is `a`.

A line that is not an assignment — a stray word, a quote that never closes — is
kept in `Doc::skipped` rather than failing the whole file: one bad line should
not cost a deployment its configuration.

### POSIX expansion

```moonbit check
test {
  let vars = @expand.Vars::of_map(Map([("PORT", "8080")]))
  assert_eq(@expand.expand(":${PORT:-80}", vars), ":8080")
  assert_eq(@expand.expand("${MISSING:-fallback}", vars), "fallback")
}
```

`${A}`, `$A`, `${A:-b}`, `${A-b}`, `${A:=b}`, `${A=b}`, `${A:?msg}`, `${A?msg}`,
`${A:+b}`, `${A+b}` and `${#A}`, with `\` escaping `$`, `\`, `"` and a backtick.

A name with no value is an error by default — a missing setting is nearly always
the bug. `lenient` reads it as empty, `deferred` leaves `${A}` for a later pass,
and `{ unset: Keep }` does the same field by field.

### HOCON

<!-- nocheck -->
```hocon
include "base.conf"

db.name = app
url = "postgres://${db.host}:${db.port}/${db.name}"
hosts = [a, b]
hosts += c
cache = ${?optional}
```

```moonbit check
test {
  let doc = @hocon.parse("db { host = localhost }\nurl = \"pg://${db.host}/x\"\n")
  assert_eq(doc.need_text("url"), "pg://localhost/x")
}
```

- The same name twice merges: objects member by member, and anything else — an
  array included — keeps the later one. An array is one decision, so extending
  one is written `a = ${a} [ … ]` or `a += …`.
- `${a.b}` is the value at that path; `${?a.b}` is that value when it is there
  and nothing at all when it is not, so a field that depends on an unset name
  simply is not there.
- `include "x"` asks the caller's `read` for the text. `include url("…")` and
  `include classpath("…")` ask the same function, told which wrapper was written,
  so a caller that can fetch a URL can answer all three. Nothing is fetched here:
  reading is I/O, and this package does none.
- A value written twice may refer to itself: `a = 1` then `a = ${a} 2` is `1 2`,
  and `db = ${db} { port = 2 }` overrides one member of `db` and keeps the rest.
- A name the document does not define is looked up in the process environment, so
  `path = ${HOME}/bin` works without the caller arranging anything. `plain` reads
  a document on its own, for a test or a machine-independent build.
- A cycle that is not a definition building on itself is reported as one, rather
  than resolved into nonsense.

### HCL

<!-- nocheck -->
```hcl
region = var.region
name   = upper("web")

server "web" {
  port = 80 + 1
}
```

```moonbit check
test {
  let names = @moonconf.Node::map([("region", @moonconf.Node::str("eu-west-1", "vars"))], "vars")
  let body = @hcl.parse("region = var.region\n", context=@hcl.Context::new().bind("var", names))
  assert_eq(body.get("region").unwrap().text(), "eu-west-1")
}
```

Expressions are evaluated as they are read, against a `Context`: names are
values, functions are functions, and a string interpolates what an expression
inside it evaluates to. `@hcl.standard()` provides `upper`, `lower`, `trim`,
`length`, `join`, `concat` and `coalesce`; a caller adds its own with
`Context::function`.

`parse_json` reads the JSON syntax, where an object whose members are all objects
is a block and the member names are its labels.

`Body::tree()` turns a body into the shared tree: attributes under their names,
and blocks under theirs, so a document of blocks merges like any other.

A string is a template: `${ … }` inserts an expression, `%{ if } … %{ else } …
%{ endif }` chooses, and `%{ for x in xs } … %{ endfor }` repeats, with `~` on
either side of a marker to take the whitespace around it away. `<<EOF` and
`<<-EOF` are heredocs, interpolated the same way. A list or a mapping can be
built by a `for` expression, with an optional `if` filter, and `xs[*].name` asks
the same question of every member.

A `for` over a list or a mapping builds either; `{for s in xs : s.team => s.name...}`
gathers the values that share a key into a list, and without the `...` the last
one written wins.

## Binding

A model says what a valid configuration is. Binding checks the tree against it,
fills in the defaults, and hands back JSON in the shape the model describes, which
`@json.from_json` turns into a struct of the caller's own.

```moonbit check
test {
  let model = @moonmodel.Model::new("Db", [
    @moonmodel.Field::new("host", @moonmodel.Type::Text, required=true),
    @moonmodel.Field::new("port", @moonmodel.Type::Int, required=true),
    @moonmodel.Field::new("pool", @moonmodel.Type::Int, default=Json::number(4.0)),
  ])
  let tree = @moonconf.Node::map([
    ("host", @moonconf.Node::str("localhost", "app.ini")),
    ("port", @moonconf.Node::str("5432", "env")),
  ], "app.ini")
  assert_eq(
    @moonconf.bind(tree, model).stringify(),
    "{\"host\":\"localhost\",\"port\":5432,\"pool\":4}",
  )
}
```

Text is read as the number or the boolean it spells, because an environment
variable is always text. Text that does not spell the type is refused, not
guessed at.

`validate` reports every mistake at once instead of stopping at the first, for a
caller that wants to show a person everything wrong with their file.

## Errors

One error type per package, and one shape: what was wanted, what was there, and
where.

<!-- nocheck -->
```
db.port (env@1:1): want integer, got text
```

- `path` names the field, as a dotted path.
- `want` and `got` name the shapes, in the words a person would use.
- `at` is the position in the source, and `source` is the name the caller gave it.

## API

### `moonconf`

| Function | Meaning |
|:--|:--|
| `merge(sources, knobs?)` | Merge layers into one tree |
| `Node::merge(base, over, clash?, strict?)` | Merge two trees |
| `Node::find(path)` / `need(path)` | The value at a dotted path |
| `Node::need_text/int/bool/real/list/table(path)` | The value, as a type |
| `bind(node, model, known?, knobs?)` | Check against a model, as JSON |
| `validate(node, model, known?, knobs?)` | Every refusal, not just the first |
| `native(node)` | The tree as JSON, without provenance |
| `of_json/of_yaml/of_toml(text, source?)` | Read a borrowed format into the tree |

### `moonconf/expand`

| Function | Meaning |
|:--|:--|
| `expand(text, vars, knobs?)` | Expand a text in the shell's parameter syntax |
| `Vars::of(get)` / `Vars::writing(get, set)` / `Vars::of_map(map)` | Where names come from |

### `moonconf/ini`

| Function | Meaning |
|:--|:--|
| `parse(text, knobs?)` | Read a document |
| `Doc::get(section, option)` / `raw` / `get_or` | The value, interpolated or not |
| `Doc::sections()` / `options(section)` / `has_option` | What is in it |
| `Doc::tree(source?)` | The document as the shared tree |
| `dumps(doc)` | Write it back |

### `moonconf/props`

| Function | Meaning |
|:--|:--|
| `parse(text)` / `load(bytes)` | Read text, or bytes as ISO-8859-1 |
| `Doc::get(key)` / `keys()` / `items()` | The pairs |
| `Doc::tree(source?)` | The file as the shared tree |
| `dumps(doc, comment?)` | Write it back |

### `moonconf/dotenv`

| Function | Meaning |
|:--|:--|
| `parse(text, source?)` | The entries, and the lines that were not ones |
| `load(text, vars?, knobs?, source?)` | The variables, references expanded |
| `tree(text, vars?, knobs?, source?)` | The file as the shared tree |
| `dumps(entries)` | Write it back |

### `moonconf/hocon`

| Function | Meaning |
|:--|:--|
| `parse(text, knobs?, source?)` | Read a document into the shared tree |
| `Knobs::with_read(read)` / `with_includes(from)` | Where an include comes from, with or without its wrapper; the environment stays the fallback |
| `Knobs::with_fallback(lookup)` | Replace where an unresolved name is looked up |

### `moonconf/hcl`

| Function | Meaning |
|:--|:--|
| `parse(text, context?, source?)` | Read the native syntax |
| `parse_json(text, source?)` | Read the JSON syntax |
| `Body::get(name)` / `blocks_of(kind)` / `tree(source)` | What is in a body |
| `Context::new()` / `bind(name, value)` / `function(name, body)` | Names and functions in scope |
| `standard()` | The functions a configuration file usually needs |

## Conformance

- **Six-format cross-implementation suite** (`src/conformance_test.mbt` + `scripts/interop/read_back.py`): verifies INI against Python `configparser`, Java properties against OpenJDK `java.util.Properties`, `.env` against `python-dotenv`, parameter expansion against POSIX shell semantics, HOCON against Typesafe Config / `pyhocon`, and HCL 2 native + JSON syntax against HashiCorp HCL, alongside multi-tier `@moonconf.merge`, `@moonknob` clash attribution, and `@moonmodel` schema binding.
- **Formal invariants**: configuration layer precedence and override monotonicity invariants are formally proved via `moon prove src/laws` in the parallel `conformance` CI job.

## License

Apache-2.0.

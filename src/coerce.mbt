// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Refuse a value whose shape is not the one the model asks for.
fn wrong(node : Node, want : String, path : String) -> Json raise Refused {
  raise Type(want~, got=node.kind(), path~, source=node.source, at=node.at)
}

///|
/// The model a reference names, if the caller supplied it.
fn resolve(known : Array[@moonmodel.Model], name : String) -> @moonmodel.Model? {
  for model in known {
    if model.name == name {
      return Some(model)
    }
  }
  None
}

///|
/// Text that means a boolean, in the spellings every configuration file uses.
fn as_bool(text : String) -> Bool? {
  match text.to_lower() {
    "true" | "yes" | "on" | "1" => Some(true)
    "false" | "no" | "off" | "0" => Some(false)
    _ => None
  }
}

///|
/// The tree as JSON, keeping the shape and dropping the provenance.
pub fn native(node : Node) -> Json {
  match node.value {
    Null => Json::null()
    Bool(flag) => Json::boolean(flag)
    Int(n) => Json::number(n.to_double(), repr=n.to_string())
    Real(x) => Json::number(x)
    Text(text) => Json::string(text)
    List(items) => Json::array(items.map(fn(item) { native(item) }))
    Map(table) => {
      let out : Map[String, Json] = Map([])
      for entry in table.entries {
        out.set(entry.0, native(entry.1))
      }
      Json::object(out)
    }
  }
}

///|
/// One value, checked against one type of the model, as JSON.
fn as_json(
  node : Node,
  kind : @moonmodel.Type,
  known : Array[@moonmodel.Model],
  path : String,
  knobs : Bind,
) -> Json raise Refused {
  match kind {
    @moonmodel.Bool =>
      match node.value {
        Bool(flag) => Json::boolean(flag)
        Text(text) =>
          match as_bool(text) {
            Some(flag) => Json::boolean(flag)
            None => wrong(node, "boolean", path)
          }
        _ => wrong(node, "boolean", path)
      }
    @moonmodel.Int | @moonmodel.Big =>
      match node.value {
        Int(n) => Json::number(n.to_double(), repr=n.to_string())
        Real(x) =>
          if x == x.trunc() {
            Json::number(x, repr=x.to_int64().to_string())
          } else {
            wrong(node, "integer", path)
          }
        Text(text) => {
          let parsed = @string.parse_int64(text[:]) catch {
            _ =>
              raise Type(
                want="integer",
                got=node.kind(),
                path~,
                source=node.source,
                at=node.at,
              )
          }
          Json::number(parsed.to_double(), repr=parsed.to_string())
        }
        _ => wrong(node, "integer", path)
      }
    @moonmodel.Real =>
      match node.value {
        Real(x) => Json::number(x)
        Int(n) => Json::number(n.to_double())
        Text(text) => {
          let parsed = @string.parse_double(text[:]) catch {
            _ =>
              raise Type(
                want="real",
                got=node.kind(),
                path~,
                source=node.source,
                at=node.at,
              )
          }
          Json::number(parsed)
        }
        _ => wrong(node, "real", path)
      }
    @moonmodel.Text | @moonmodel.Bytes | @moonmodel.Stamp =>
      match node.value {
        Text(text) => Json::string(text)
        Int(n) => Json::string(n.to_string())
        Real(x) => Json::string(x.to_string())
        Bool(flag) => Json::string(flag.to_string())
        _ => wrong(node, "text", path)
      }
    @moonmodel.List(element) => {
      let items = node.list()
      let out = []
      let mut i = 0
      for item in items {
        let child = if path == "" {
          i.to_string()
        } else {
          path + "." + i.to_string()
        }
        out.push(as_json(item, element, known, child, knobs))
        i += 1
      }
      Json::array(out)
    }
    @moonmodel.Dict(element) => {
      let table = node.table()
      let out : Map[String, Json] = Map([])
      for entry in table.entries {
        let child = if path == "" { entry.0 } else { path + "." + entry.0 }
        out.set(entry.0, as_json(entry.1, element, known, child, knobs))
      }
      Json::object(out)
    }
    @moonmodel.Ref(name) =>
      match resolve(known, name) {
        Some(model) =>
          as_json(node, @moonmodel.Type::Nest(model), known, path, knobs)
        None => native(node)
      }
    @moonmodel.Nest(model) => {
      let table = node.table()
      described(table, model, known, path, knobs)
    }
    @moonmodel.Raw(fixed) =>
      if native(node) == fixed {
        fixed
      } else {
        wrong(node, "the value the model fixes", path)
      }
    @moonmodel.Any => native(node)
    @moonmodel.Wire(layout) => as_json(node, layout.kind, known, path, knobs)
  }
}

///|
/// The name of a type, as a person would say it.
fn shape(kind : @moonmodel.Type, known : Array[@moonmodel.Model]) -> String {
  match kind {
    @moonmodel.Bool => "boolean"
    @moonmodel.Int => "integer"
    @moonmodel.Big => "integer"
    @moonmodel.Real => "real"
    @moonmodel.Text => "text"
    @moonmodel.Bytes => "bytes"
    @moonmodel.Stamp => "timestamp"
    @moonmodel.List(element) => "list of " + shape(element, known)
    @moonmodel.Dict(element) => "mapping of " + shape(element, known)
    @moonmodel.Ref(name) => name
    @moonmodel.Nest(model) => model.name
    @moonmodel.Any => "any value"
    @moonmodel.Raw(_) => "the value the model fixes"
    @moonmodel.Wire(layout) => shape(layout.kind, known)
  }
}

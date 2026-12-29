// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// What to do with a member no field of the model describes.
#derive(Eq, Debug)
pub(all) enum Extra {
  /// Carry it through.
  Allow
  /// Refuse it.
  Refuse
}

///|
/// How to bind.
#derive(Eq, Debug)
pub(all) struct Bind {
  /// What an undescribed member means.
  extra : Extra
}

///|
/// Bind the members the model describes and carry the rest through.
pub let open : Bind = { extra: Allow, }

///|
/// Bind the members the model describes and refuse the rest.
pub let closed : Bind = { extra: Refuse, }

///|
/// The members of `table` as the model describes them.
fn described(
  table : Table,
  model : @moonmodel.Model,
  known : Array[@moonmodel.Model],
  path : String,
  knobs : Bind,
) -> Json raise Refused {
  let out : Map[String, Json] = Map([])
  for field in model.fields {
    let child = if path == "" { field.name } else { path + "." + field.name }
    match table.get(field.name) {
      Some(node) =>
        match (node.value, field.nullable) {
          (Null, true) => out.set(field.name, Json::null())
          (Null, false) =>
            if field.required {
              wrong(node, "a value", child) |> ignore
            }
          _ =>
            out.set(field.name, as_json(node, field.kind, known, child, knobs))
        }
      None =>
        match field.default {
          Some(fixed) => out.set(field.name, fixed)
          None =>
            if field.required {
              raise Missing(path=child, want=shape(field.kind, known))
            }
        }
    }
  }
  if knobs.extra == Refuse {
    for entry in table.entries {
      if model.field(entry.0) is None {
        let child = if path == "" { entry.0 } else { path + "." + entry.0 }
        raise Unknown(path=child, got=entry.1.kind())
      }
    }
  }
  Json::object(out)
}

///|
/// Check a tree against a model and hand back the bound values as JSON.
pub fn bind(
  node : Node,
  model : @moonmodel.Model,
  known? : Array[@moonmodel.Model],
  knobs? : Bind,
) -> Json raise Refused {
  let table = node.table()
  described(table, model, known.unwrap_or([]), "", knobs.unwrap_or(open))
}

///|
/// Check a tree against a model, optionally validate a domain constraint hook,
/// and decode directly into a typed value `T : @json.FromJson`.
pub fn[T : @json.FromJson] bind_as(
  node : Node,
  model : @moonmodel.Model,
  known? : Array[@moonmodel.Model],
  knobs? : Bind,
  check? : (Json) -> String?,
) -> T raise Refused {
  let value = bind(node, model, known?, knobs?)
  match check {
    Some(predicate) =>
      match predicate(value) {
        Some(why) => raise Format(why~, at=Some(node.at))
        None => ()
      }
    None => ()
  }
  @json.from_json(value) catch {
    err => raise Format(why=err.to_string(), at=Some(node.at))
  }
}

///|
fn check_one(
  here : Node,
  kind : @moonmodel.Type,
  known : Array[@moonmodel.Model],
  path : String,
  knobs : Bind,
) -> Unit raise Refused {
  as_json(here, kind, known, path, knobs) |> ignore
}

///|
fn collect(
  here : Node,
  kind : @moonmodel.Type,
  path : String,
  known : Array[@moonmodel.Model],
  knobs : Bind,
  out : Array[Refused],
) -> Unit {
  match kind {
    @moonmodel.Nest(inner) =>
      match here.value {
        Map(table) => {
          for field in inner.fields {
            let child = if path == "" {
              field.name
            } else {
              path + "." + field.name
            }
            match table.get(field.name) {
              Some(value) =>
                collect(value, field.kind, child, known, knobs, out)
              None =>
                if field.required && field.default is None {
                  out.push(Missing(path=child, want=shape(field.kind, known)))
                }
            }
          }
          if knobs.extra == Refuse {
            for entry in table.entries {
              if inner.field(entry.0) is None {
                let child = if path == "" {
                  entry.0
                } else {
                  path + "." + entry.0
                }
                out.push(Unknown(path=child, got=entry.1.kind()))
              }
            }
          }
        }
        _ =>
          out.push(
            Type(
              want=inner.name,
              got=here.kind(),
              path~,
              source=here.source,
              at=here.at,
            ),
          )
      }
    @moonmodel.List(element) =>
      match here.value {
        List(items) =>
          for item in items {
            collect(item, element, path, known, knobs, out)
          }
        _ =>
          out.push(
            Type(
              want="list",
              got=here.kind(),
              path~,
              source=here.source,
              at=here.at,
            ),
          )
      }
    @moonmodel.Dict(element) =>
      match here.value {
        Map(table) =>
          for entry in table.entries {
            let child = if path == "" { entry.0 } else { path + "." + entry.0 }
            collect(entry.1, element, child, known, knobs, out)
          }
        _ =>
          out.push(
            Type(
              want="mapping",
              got=here.kind(),
              path~,
              source=here.source,
              at=here.at,
            ),
          )
      }
    @moonmodel.Ref(name) =>
      match resolve(known, name) {
        Some(inner) =>
          collect(here, @moonmodel.Type::Nest(inner), path, known, knobs, out)
        None => ()
      }
    _ =>
      check_one(here, kind, known, path, knobs) catch {
        error => out.push(error)
      }
  }
}

///|
/// Every way `node` fails to be what `model` describes, in tree order.
pub fn validate(
  node : Node,
  model : @moonmodel.Model,
  known? : Array[@moonmodel.Model],
  knobs? : Bind,
) -> Array[Refused] {
  let out : Array[Refused] = []
  let known = known.unwrap_or([])
  let knobs = knobs.unwrap_or(open)
  match node.value {
    Map(table) => {
      for field in model.fields {
        let child = field.name
        match table.get(field.name) {
          Some(value) => collect(value, field.kind, child, known, knobs, out)
          None =>
            if field.required && field.default is None {
              out.push(Missing(path=child, want=shape(field.kind, known)))
            }
        }
      }
      if knobs.extra == Refuse {
        for entry in table.entries {
          if model.field(entry.0) is None {
            out.push(Unknown(path=entry.0, got=entry.1.kind()))
          }
        }
      }
    }
    _ =>
      out.push(
        Type(
          want=model.name,
          got=node.kind(),
          path="",
          source=node.source,
          at=node.at,
        ),
      )
  }
  out
}

///|
pub extend Extra with Eq::{equal, not_equal}

///|
pub extend Extra with Debug::{to_repr}

///|
pub extend Bind with Eq::{equal, not_equal}

///|
pub extend Bind with Debug::{to_repr}

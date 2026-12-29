// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Whether this value may resolve to nothing at all.
fn maybe_absent(item : Item) -> Bool {
  match item.raw {
    Ref(_, optional) => optional
    Concat(items) => items.any(fn(child) { maybe_absent(child) })
    Fallback(_, _) => true
    _ => false
  }
}

///|
/// Insert `value` at `path`, merging what is already there.
fn insert(
  pairs : Array[(String, Item)],
  path : Array[String],
  index : Int32,
  value : Item,
  append : Bool,
) -> Unit {
  let key = path[index]
  let last = index + 1 == path.length()
  if last {
    let mut found = -1
    let mut i = 0
    while i < pairs.length() {
      if pairs[i].0 == key {
        found = i
      }
      i += 1
    }
    if found >= 0 {
      let before = pairs[found].1
      let full = path[0:index + 1].join(".")
      let bound = rebind(value, full, before.raw)
      let next = if append {
        { raw: appended(before, bound), at: before.at, }
      } else {
        { raw: merged(before.raw, bound.raw), at: before.at, }
      }
      let raw = if maybe_absent(bound) {
        Fallback(next, before)
      } else {
        next.raw
      }
      pairs[found] = (key, { raw, at: before.at, })
    } else if append {
      pairs.push((key, { raw: Arr([value]), at: value.at, }))
    } else {
      pairs.push((key, value))
    }
    return
  }
  let mut found = -1
  let mut i = 0
  while i < pairs.length() {
    if pairs[i].0 == key {
      found = i
    }
    i += 1
  }
  if found < 0 {
    let child : Array[(String, Item)] = []
    pairs.push((key, { raw: Obj(child), at: value.at, }))
    found = pairs.length() - 1
  }
  match pairs[found].1.raw {
    Obj(child) => insert(child, path, index + 1, value, append)
    _ => {
      let child : Array[(String, Item)] = []
      pairs[found] = (key, { raw: Obj(child), at: pairs[found].1.at, })
      match pairs[found].1.raw {
        Obj(child) => insert(child, path, index + 1, value, append)
        _ => ()
      }
    }
  }
}

///|
/// Replace a reference to `path` with the value that path held before this
/// definition, everywhere inside `item`.
fn rebind(item : Item, path : String, previous : Raw) -> Item {
  match item.raw {
    Ref(target, _) =>
      if target == path {
        { raw: previous, at: item.at, }
      } else {
        item
      }
    Arr(items) =>
      {
        raw: Arr(items.map(fn(child) { rebind(child, path, previous) })),
        at: item.at,
      }
    Obj(pairs) =>
      {
        raw: Obj(
          pairs.map(fn(pair) { (pair.0, rebind(pair.1, path, previous)) }),
        ),
        at: item.at,
      }
    Concat(items) =>
      {
        raw: Concat(items.map(fn(child) { rebind(child, path, previous) })),
        at: item.at,
      }
    Fallback(primary, back) =>
      {
        raw: Fallback(
          rebind(primary, path, previous),
          rebind(back, path, previous),
        ),
        at: item.at,
      }
    _ => item
  }
}

///|
/// `+=`: the value appended to what was there, or an array holding it.
fn appended(before : Item, value : Item) -> Raw {
  match before.raw {
    Arr(items) => {
      let out = items.copy()
      out.push(value)
      Arr(out)
    }
    _ => Arr([before, value])
  }
}

///|
/// Two values written under the same name: objects merge member by member, and
/// anything else keeps the later one.
fn merged(a : Raw, b : Raw) -> Raw {
  match (a, b) {
    (Obj(left), Obj(right)) => {
      let out = left.copy()
      for pair in right {
        let mut found = -1
        let mut i = 0
        while i < out.length() {
          if out[i].0 == pair.0 {
            found = i
          }
          i += 1
        }
        if found >= 0 {
          out[found] = (
            pair.0,
            { raw: merged(out[found].1.raw, pair.1.raw), at: out[found].1.at, },
          )
        } else {
          out.push(pair)
        }
      }
      Obj(out)
    }
    (_, _) => b
  }
}

///|
/// Split a numeric prefix and unit suffix from `text` (trimmed).
fn split_quantity(text : StringView) -> (Double, String)? {
  let trimmed = text.trim()
  if trimmed.is_empty() {
    return None
  }
  let mut i = 0
  if trimmed.at(i).to_int() == '-'.to_int() ||
    trimmed.at(i).to_int() == '+'.to_int() {
    i += 1
  }
  let mut digits = 0
  while i < trimmed.length() {
    let c = trimmed.at(i).to_int()
    if c >= '0'.to_int() && c <= '9'.to_int() {
      digits += 1
      i += 1
    } else if c == '.'.to_int() {
      i += 1
    } else {
      break
    }
  }
  if digits == 0 {
    return None
  }
  let num = @moonconf.decimal(trimmed[0:i])
  match num {
    Some(value) => {
      let unit = trimmed[i:].trim().to_owned()
      Some((value, unit))
    }
    None => None
  }
}

///|
/// Parse a HOCON duration string (`ms`, `s`, `m`, `h`, `d`) into milliseconds.
pub fn parse_duration(text : StringView) -> Int64? {
  let (value, unit) = match split_quantity(text) {
    Some(pair) => pair
    None => return None
  }
  let factor : Double = match unit {
    "" | "ms" | "millis" | "millisecond" | "milliseconds" => 1.0
    "s" | "sec" | "secs" | "second" | "seconds" => 1000.0
    "m" | "min" | "mins" | "minute" | "minutes" => 60_000.0
    "h" | "hr" | "hrs" | "hour" | "hours" => 3_600_000.0
    "d" | "day" | "days" => 86_400_000.0
    _ => return None
  }
  Some((value * factor).to_int64())
}

///|
/// Parse a HOCON byte size string (`B`, `KB`, `MB`, `GB`, `TB`, `KiB`, `MiB`,
/// `GiB`, `TiB`) into bytes.
pub fn parse_bytes(text : StringView) -> Int64? {
  let (value, unit) = match split_quantity(text) {
    Some(pair) => pair
    None => return None
  }
  let factor : Double = match unit {
    "" | "B" | "b" | "byte" | "bytes" => 1.0
    "K" | "k" | "KB" | "kB" | "kilobyte" | "kilobytes" => 1000.0
    "M" | "m" | "MB" | "mB" | "megabyte" | "megabytes" => 1_000_000.0
    "G" | "g" | "GB" | "gB" | "gigabyte" | "gigabytes" => 1_000_000_000.0
    "T" | "t" | "TB" | "tB" | "terabyte" | "terabytes" => 1_000_000_000_000.0
    "Ki" | "ki" | "KiB" | "kibibyte" | "kibibytes" => 1024.0
    "Mi" | "mi" | "MiB" | "mebibyte" | "mebibytes" => 1_048_576.0
    "Gi" | "gi" | "GiB" | "gibibyte" | "gibibytes" => 1_073_741_824.0
    "Ti" | "ti" | "TiB" | "tebibyte" | "tebibytes" => 1_099_511_627_776.0
    _ => return None
  }
  Some((value * factor).to_int64())
}

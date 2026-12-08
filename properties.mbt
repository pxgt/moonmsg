///|
priv struct Properties {
  compound : Compound
  members : Map[String, Entry]
  numbers : Map[Int32, Int32]
}

///|
fn properties(
  c : Compound,
  storage : Entry,
  header : Int32,
) -> Properties raise MsgError {
  let members = c.children(storage)
  guard members.get("__PROPERTIES_VERSION1.0") is Some(entry) else {
    raise Invalid("storage has no MSG property table")
  }
  let props = c.read_stream(entry)
  guard props.length() >= header && (props.length() - header) % 16 == 0 else {
    raise Invalid("malformed MSG property table")
  }
  let numbers : Map[Int32, Int32] = Map([])
  for i in 0..<((props.length() - header) / 16) {
    let off = header + i * 16
    if word(props, off) == 3 {
      numbers[word(props, off + 2)] = dword(props, off + 8)
    }
  }
  { compound: c, members, numbers, }
}

///|
fn Properties::text(self : Properties, id : String) -> String? raise MsgError {
  let prefix = "__SUBSTG1.0_" + id
  match self.members.get(prefix + "001F") {
    Some(entry) => {
      let data = self.compound.read_stream(entry)
      let n = data.length()
      let end = if n >= 2 && word(data, n - 2) == 0 { n - 2 } else { n }
      Some(wide(data, 0, end))
    }
    None => {
      if self.members.contains(prefix + "001E") {
        raise Unsupported("legacy string encoding at property " + id)
      }
      None
    }
  }
}

///|
fn Properties::storages(self : Properties, prefix : String) -> Array[Entry] {
  let entries = []
  for key, e in self.members {
    if e.kind == 1 && key.has_prefix(prefix) {
      entries.push(e)
    }
  }
  entries.sort_by_key(e => e.name.to_upper())
  entries
}

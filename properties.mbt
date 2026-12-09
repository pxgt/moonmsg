///|
priv struct Properties {
  compound : Compound
  members : Map[String, Entry]
  numbers : Map[Int32, Int32]
  codepage : Int32
}

///|
fn properties(
  c : Compound,
  storage : Entry,
  header : Int32,
  fallback_page~ : Int32 = 1252,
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
  let codepage = match numbers.get(0x3FFD) {
    Some(n) if n > 0 => n
    _ => fallback_page
  }
  { compound: c, members, numbers, codepage, }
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
      guard self.members.get(prefix + "001E") is Some(entry) else {
        return None
      }
      let data = self.compound.read_stream(entry)
      let n = data.length()
      let payload = if n > 0 && data[n - 1] == 0 {
        data[:n - 1].to_owned()
      } else {
        data
      }
      Some(decode_codepage(payload, self.codepage))
    }
  }
}

///|
fn Properties::html_body(self : Properties) -> String? raise MsgError {
  guard self.members.get("__SUBSTG1.0_10130102") is Some(entry) else {
    return self.text("1013")
  }
  let bytes = self.compound.read_stream(entry)
  // A byte-order mark is explicit evidence in the payload.
  match bytes[:] {
    [0xef, 0xbb, 0xbf, .. rest] => Some(decode_codepage(rest.to_owned(), 65001))
    [0xff, 0xfe, .. rest] =>
      Some(
        @utf16.decode(rest, endianness=Little, ignore_bom=true) catch {
          _ => raise Invalid("invalid UTF-16LE HTML")
        },
      )
    [0xfe, 0xff, .. rest] =>
      Some(
        @utf16.decode(rest, endianness=Big, ignore_bom=true) catch {
          _ => raise Invalid("invalid UTF-16BE HTML")
        },
      )
    _ => {
      let page = match self.numbers.get(0x3FDE) {
        Some(n) if n > 0 => n
        _ => self.codepage
      }
      Some(decode_codepage(bytes, page))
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

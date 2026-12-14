///|
priv struct Entry {
  name : String
  kind : Int32
  left : Int32
  right : Int32
  child : Int32
  start : Int32
  size : Int32
}

///|
priv struct Compound {
  file : SectorFile
  entries : Array[Entry]
  mini : Bytes
  mini_fat : Array[Int32]
  mut budget : Int32
  mut rtf_budget : Int32
  claimed : Map[Int32, Bool]
}

///|
fn wide(data : Bytes, begin : Int32, end : Int32) -> String raise MsgError {
  guard (end - begin) % 2 == 0 else { raise Invalid("uneven UTF-16 string") }
  @utf16.decode(data[begin:end], endianness=Little, ignore_bom=true) catch {
    _ => raise Invalid("malformed UTF-16 string")
  }
}

///|
fn open_compound(b : Bytes) -> Compound raise MsgError {
  let f = open_sectors(b)
  let dir = f.read_blocks(dword(b, 48), None)
  let declared = dword(b, 40)
  if (f.size == 4096 && declared != dir.length() / f.size) ||
    (f.size == 512 && declared != 0) {
    raise Invalid("directory sector count mismatch")
  }
  guard dir.length() > 0 && dir.length() / 128 <= 65536 else {
    raise Invalid("invalid directory size")
  }
  let entries = []
  for i in 0..<(dir.length() / 128) {
    let p = i * 128
    let kind = dir[p + 66].to_int()
    let n = word(dir, p + 64)
    let size = dword(dir, p + 120)
    let name = if kind == 0 {
      ""
    } else {
      guard n >= 2 && n <= 64 && n % 2 == 0 && word(dir, p + n - 2) == 0 else {
        raise Invalid("invalid directory name")
      }
      if kind == 2 || kind == 5 {
        guard size >= 0 &&
          size <= b.length() &&
          (word(b, 26) == 3 || dword(dir, p + 124) == 0) else {
          raise Invalid("invalid stream size")
        }
      }
      wide(dir, p, p + n - 2)
    }
    entries.push({
      name,
      kind,
      left: dword(dir, p + 68),
      right: dword(dir, p + 72),
      child: dword(dir, p + 76),
      start: dword(dir, p + 116),
      size,
    })
  }
  let root = entries[0]
  guard root.kind == 5 else { raise Invalid("missing root storage") }
  let mini_count = dword(b, 64)
  guard mini_count >= 0 && mini_count <= f.count else {
    raise Invalid("invalid mini-FAT size")
  }
  let table_bytes = f.read_blocks(dword(b, 60), Some(mini_count * f.size))
  let mini_fat = Array::makei(table_bytes.length() / 4, i => {
    dword(table_bytes, i * 4)
  })
  {
    file: f,
    entries,
    mini: f.read_blocks(root.start, Some(root.size)),
    mini_fat,
    budget: b.length(),
    rtf_budget: 134217728,
    claimed: Map([]),
  }
}

///|
fn Compound::children(
  self : Compound,
  parent : Entry,
) -> Map[String, Entry] raise MsgError {
  let result : Map[String, Entry] = Map([])
  // No directory entry may belong to two parent storages. This also
  // detects cycles through embedded mail, beyond the local sibling tree.
  let seen = self.claimed
  let pending = [parent.child]
  while !pending.is_empty() {
    let id = pending.pop().unwrap()
    if id == -1 {
      continue
    }
    guard id > 0 && id < self.entries.length() && !seen.contains(id) else {
      raise Invalid("invalid directory tree")
    }
    seen[id] = true
    let entry = self.entries[id]
    guard entry.kind == 1 || entry.kind == 2 else {
      raise Invalid("unexpected directory entry")
    }
    let key = entry.name.to_upper()
    guard !result.contains(key) else {
      raise Invalid("duplicate storage member")
    }
    result[key] = entry
    pending.push(entry.left)
    pending.push(entry.right)
  }
  result
}

///|
fn Compound::read_stream(
  self : Compound,
  entry : Entry,
) -> Bytes raise MsgError {
  guard entry.kind == 2 && entry.size <= self.budget else {
    raise Invalid("invalid stream or aggregate read limit")
  }
  self.budget -= entry.size
  if entry.size == 0 {
    return b""
  }
  if entry.size >= 4096 {
    return self.file.read_blocks(entry.start, Some(entry.size))
  }
  let ids = chain(
    entry.start,
    self.mini_fat,
    (self.mini.length() + 63) / 64,
    Some((entry.size + 63) / 64),
  )
  let buf = @buffer.Buffer()
  for id in ids {
    let off = id * 64
    let end = off + (entry.size - buf.length()).min(64)
    guard end <= self.mini.length() else {
      raise Invalid("mini stream outside root")
    }
    buf.write_bytesview(self.mini[off:end])
  }
  buf.to_bytes()
}

///|
#derive(Debug)
pub suberror MsgError {
  Invalid(String)
  Unsupported(String)
}

///|
pub extend MsgError with @debug.Debug::{to_repr}

///|
pub fn MsgError::reason(self : MsgError) -> String {
  match self {
    Invalid(detail) => "invalid MSG: " + detail
    Unsupported(detail) => "unsupported MSG: " + detail
  }
}

///|
fn word(b : Bytes, off : Int32) -> Int32 {
  b[off].to_int() | (b[off + 1].to_int() << 8)
}

///|
fn dword(b : Bytes, off : Int32) -> Int32 {
  word(b, off) | (word(b, off + 2) << 16)
}

///|
priv struct SectorFile {
  bytes : Bytes
  size : Int32
  count : Int32
  fat : Array[Int32]
}

///|
fn sector_offset(
  id : Int32,
  count : Int32,
  size : Int32,
) -> Int32 raise MsgError {
  guard id >= 0 && id < count else { raise Invalid("sector outside file") }
  (id + 1) * size
}

///|
fn open_sectors(b : Bytes) -> SectorFile raise MsgError {
  guard b.length() >= 512 &&
    b[:8].to_owned() == b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1" else {
    raise Invalid("expected binary Outlook compound file")
  }
  guard b.length() <= 134217728 else {
    raise Unsupported("file exceeds 128 MiB")
  }
  let major = word(b, 26)
  let shift = word(b, 30)
  guard ((major == 3 && shift == 9) || (major == 4 && shift == 12)) &&
    word(b, 28) == 65534 &&
    word(b, 32) == 6 &&
    dword(b, 56) == 4096 else {
    raise Invalid("unsupported compound-file geometry")
  }
  let size = 1 << shift
  guard b.length() % size == 0 else { raise Invalid("truncated sector") }
  let count = b.length() / size - 1
  let fat_count = dword(b, 44)
  let ext_count = dword(b, 72)
  guard fat_count > 0 &&
    fat_count <= count &&
    ext_count >= 0 &&
    ext_count <= count &&
    fat_count <= (count + size / 4 - 1) / (size / 4) + 1 else {
    raise Invalid("invalid allocation table counts")
  }
  let ids : Array[Int32] = []
  for i in 0..<109 {
    let id = dword(b, 76 + i * 4)
    if id != -1 {
      ids.push(id)
    }
  }
  let mut ext = dword(b, 68)
  let seen : Map[Int32, Bool] = Map([])
  let pages : Array[Int32] = []
  for _ in 0..<ext_count {
    let start = sector_offset(ext, count, size)
    guard !seen.contains(ext) else { raise Invalid("cyclic DIFAT") }
    seen[ext] = true
    pages.push(ext)
    for j in 0..<(size / 4 - 1) {
      let id = dword(b, start + j * 4)
      if id != -1 {
        ids.push(id)
      }
    }
    ext = dword(b, start + size - 4)
  }
  guard (ext_count == 0 || ext == -2) && ids.length() == fat_count else {
    raise Invalid("inconsistent DIFAT")
  }
  let fat : Array[Int32] = []
  for id in ids {
    let start = sector_offset(id, count, size)
    guard !seen.contains(id) else {
      raise Invalid("overlapping allocation tables")
    }
    seen[id] = true
    for j in 0..<(size / 4) {
      fat.push(dword(b, start + j * 4))
    }
  }
  check_table_markers(fat, ids, pages)
  { bytes: b, size, count, fat, }
}

///|
/// A FAT sector must be marked FATSECT in the allocation table itself.
/// DIFAT pages have a different marker even though both store sector IDs.
fn check_table_markers(
  fat : Array[Int32],
  ids : Array[Int32],
  pages : Array[Int32],
) -> Unit raise MsgError {
  for id in ids {
    guard id >= 0 && id < fat.length() && fat[id] == -3 else {
      raise Invalid("missing FAT sector marker")
    }
  }
  for page in pages {
    guard page >= 0 && page < fat.length() && fat[page] == -4 else {
      raise Invalid("missing DIFAT sector marker")
    }
  }
}

///|
fn chain(
  start : Int32,
  table : Array[Int32],
  limit : Int32,
  expected : Int32?,
) -> Array[Int32] raise MsgError {
  let ids = []
  let visited : Map[Int32, Bool] = Map([])
  let mut id = start
  while id != -2 {
    guard id >= 0 && id < limit && id < table.length() && !visited.contains(id) else {
      raise Invalid("invalid or cyclic stream chain")
    }
    if expected is Some(n) && ids.length() >= n {
      raise Invalid("long stream chain")
    }
    visited[id] = true
    ids.push(id)
    id = table[id]
  }
  if expected is Some(n) && n != ids.length() {
    raise Invalid("short stream chain")
  }
  ids
}

///|
fn SectorFile::read_blocks(
  self : SectorFile,
  start : Int32,
  length : Int32?,
) -> Bytes raise MsgError {
  let blocks = match length {
    Some(n) => Some((n + self.size - 1) / self.size)
    None => None
  }
  let ids = chain(start, self.fat, self.count, blocks)
  let output = @buffer.Buffer()
  for id in ids {
    let off = (id + 1) * self.size
    let take = match length {
      Some(n) => (n - output.length()).min(self.size)
      None => self.size
    }
    output.write_bytesview(self.bytes[off:off + take])
  }
  output.to_bytes()
}

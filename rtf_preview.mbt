///|
/// A search preview of ordinary RTF body text. Formatting and non-body
/// destinations never replace the independently exported RTF byte stream.
priv struct TextGroup {
  ignored : Bool
  hidden : Bool
  page : Int32
  fallback : Int32
}

///|
fn hex_digit(b : Byte) -> Int32? {
  match b.to_int() {
    48..<=57 as c => Some(c - 48)
    65..<=70 as c => Some(c - 55)
    97..<=102 as c => Some(c - 87)
    _ => None
  }
}

///|
fn body_word(b : Byte) -> Bool {
  let c = b.to_int()
  (c >= 65 && c <= 90) || (c >= 97 && c <= 122)
}

///|
fn non_body(name : String) -> Bool {
  match name {
    "fonttbl"
    | "colortbl"
    | "stylesheet"
    | "info"
    | "pict"
    | "object"
    | "header"
    | "headerf"
    | "headerl"
    | "headerr"
    | "footer"
    | "footerf"
    | "footerl"
    | "footerr"
    | "footnote"
    | "annotation"
    | "fldinst"
    | "listtable"
    | "listoverridetable"
    | "filetbl"
    | "datastore" => true
    _ => false
  }
}

///|
fn flush_ansi(
  bytes : @buffer.Buffer,
  page : Int32,
  output : @buffer.Buffer,
) -> Unit raise MsgError {
  if !bytes.is_empty() {
    output.write_string_utf16le(decode_codepage(bytes.to_bytes(), page))
    bytes.reset()
  }
}

///|
fn visible_rtf(source : Bytes) -> String raise MsgError {
  guard source.has_prefix(b"{\\rtf") && source.length() <= 32 * 1024 * 1024 else {
    raise Unsupported("RTF text preview unavailable")
  }
  let mut group : TextGroup = {
    ignored: false,
    hidden: false,
    page: 1252,
    fallback: 1,
  }
  let mut pending = 0
  let parents : Array[TextGroup] = []
  let ansi = @buffer.Buffer()
  let out = @buffer.Buffer()
  let mut pos = 0
  while pos < source.length() {
    let byte = source[pos]
    pos += 1
    match byte.to_int() {
      123 | 125 => {
        flush_ansi(ansi, group.page, out)
        pending = 0
        if byte == 123 {
          guard parents.length() < 256 else {
            raise Unsupported("RTF preview group limit")
          }
          parents.push(group)
        } else {
          guard parents.pop() is Some(previous) else {
            raise Invalid("unbalanced RTF group")
          }
          group = previous
          if parents.is_empty() {
            break
          }
        }
      }
      10 | 13 => ()
      92 => {
        guard pos < source.length() else {
          raise Invalid("unfinished RTF escape")
        }
        let start = pos
        let symbol = source[pos].to_int()
        if !body_word(source[pos]) {
          pos += 1
          if symbol == 39 {
            guard pos + 2 <= source.length() &&
              hex_digit(source[pos]) is Some(hi) &&
              hex_digit(source[pos + 1]) is Some(lo) else {
              raise Invalid("invalid RTF hex byte")
            }
            pos += 2
            if pending > 0 {
              pending -= 1
            } else if !group.ignored && !group.hidden {
              ansi.write_byte((hi * 16 + lo).to_byte())
            }
          } else if symbol == 42 {
            flush_ansi(ansi, group.page, out)
            group = { ..group, ignored: true, }
          } else if pending > 0 {
            pending -= 1
          } else if !group.ignored && !group.hidden {
            match symbol {
              92 | 123 | 125 => ansi.write_byte(symbol.to_byte())
              126 | 95 => {
                flush_ansi(ansi, group.page, out)
                out.write_uint16_le(if symbol == 126 { 160 } else { 8209 })
              }
              _ => ()
            }
          }
          continue
        }
        while pos < source.length() && body_word(source[pos]) {
          pos += 1
        }
        let name = String::from_iter(
          source[start:pos].iter().map(b => b.to_char()),
        )
        let negative = pos < source.length() && source[pos] == 45
        if negative {
          pos += 1
        }
        let digits = pos
        let mut value = 0
        while pos < source.length() && source[pos] >= 48 && source[pos] <= 57 {
          guard value <= 134217728 else { raise Invalid("RTF numeric limit") }
          value = value * 10 + source[pos].to_int() - 48
          pos += 1
        }
        let supplied = pos > digits
        if negative {
          value = -value
        }
        if pos < source.length() && source[pos] == 32 {
          pos += 1
        }
        if name == "bin" {
          guard supplied && value >= 0 && value <= source.length() - pos else {
            raise Invalid("RTF binary length")
          }
          pos += value
          if pending > 0 {
            pending -= 1
          }
          continue
        }
        if pending > 0 {
          pending -= 1
          continue
        }
        flush_ansi(ansi, group.page, out)
        if non_body(name) {
          group = { ..group, ignored: true, }
          continue
        }
        if group.ignored {
          continue
        }
        match name {
          "v" => group = { ..group, hidden: !supplied || value != 0, }
          "plain" => group = { ..group, hidden: false, }
          "ansicpg" if supplied => group = { ..group, page: value, }
          "uc" if value >= 0 => group = { ..group, fallback: value, }
          "u" if supplied => {
            if !group.hidden {
              out.write_uint16_le((value & 65535).to_uint16())
            }
            pending = group.fallback
          }
          _ if group.hidden => ()
          "par" | "line" | "row" => out.write_uint16_le(10)
          "tab" | "cell" => out.write_uint16_le(9)
          "emdash" => out.write_uint16_le(0x2014)
          "endash" => out.write_uint16_le(0x2013)
          "bullet" => out.write_uint16_le(0x2022)
          "lquote" => out.write_uint16_le(0x2018)
          "rquote" => out.write_uint16_le(0x2019)
          "ldblquote" => out.write_uint16_le(0x201c)
          "rdblquote" => out.write_uint16_le(0x201d)
          _ => ()
        }
      }
      _ =>
        if pending > 0 {
          pending -= 1
        } else if !group.ignored && !group.hidden {
          ansi.write_byte(byte)
        }
    }
  }
  guard parents.is_empty() else { raise Invalid("unclosed RTF group") }
  @utf16.decode(out.to_bytes(), endianness=Little, ignore_bom=true) catch {
    _ => raise Invalid("invalid RTF preview Unicode")
  }
}

///|
fn rtf_preview(source : Bytes) -> String? {
  Some(visible_rtf(source)) catch {
    _ => None
  }
}

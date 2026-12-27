///|
priv enum TextDestination {
  Body
  FontTable(Int32?)
  Skip
}

///|
/// Map Windows font charset IDs to code pages supported by the decoder.
/// Fonts without a mapping inherit the document code page.
fn font_codepage(charset : Int32) -> Int32? {
  match charset {
    0 => Some(1252)
    128 => Some(932)
    129 => Some(949)
    134 => Some(936)
    136 => Some(950)
    161 => Some(1253)
    162 => Some(1254)
    163 => Some(1258)
    177 => Some(1255)
    178 => Some(1256)
    186 => Some(1257)
    204 => Some(1251)
    238 => Some(1250)
    _ => None
  }
}

///|
/// Keep the current entry scoped to its group. Older writers put several
/// entries in one group. An explicit code page takes priority in either order.
fn font_control(
  fonts : Map[Int32, Int32],
  id : Int32?,
  name : String,
  value : Int32,
) -> TextDestination {
  if name == "f" {
    return FontTable(Some(value))
  }
  if id is Some(number) {
    if name == "cpg" && value > 0 {
      fonts[number] = value
    } else if name == "fcharset" &&
      !fonts.contains(number) &&
      font_codepage(value) is Some(page) {
      fonts[number] = page
    }
  }
  FontTable(id)
}

///|
fn next_arm(source : Bytes, offset : Int32) -> Int32 {
  let mut i = offset
  while i < source.length() &&
        (source[i] == 10 || source[i] == 13 || source[i] == 32) {
    i += 1
  }
  i
}

///|
/// Only the immediate second group of an upr pair can make a starred ud
/// destination visible. Do not opt in to unrelated or longer control words.
fn unicode_arm(source : Bytes, offset : Int32) -> Int32? {
  let start = next_arm(source, offset)
  guard start < source.length() && source[start] == 123 else { return None }
  let star = next_arm(source, start + 1)
  guard source[star:].has_prefix(b"\\*") else { return None }
  let ud = next_arm(source, star + 2)
  guard source[ud:].has_prefix(b"\\ud") else { return None }
  let pos = ud + 3
  guard pos < source.length() &&
    !body_word(source[pos]) &&
    !(source[pos] >= 48 && source[pos] <= 57) else {
    return None
  }
  Some(if source[pos] == 32 { pos + 1 } else { pos })
}

///|
/// A search preview of ordinary RTF body text. Formatting and non-body
/// destinations never replace the independently exported RTF byte stream.
priv struct TextGroup {
  destination : TextDestination
  font : Int32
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
    "colortbl"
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
  group : TextGroup,
  fonts : Map[Int32, Int32],
  output : @buffer.Buffer,
) -> Unit raise MsgError {
  if !bytes.is_empty() {
    let page = fonts.get(group.font).unwrap_or(group.page)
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
    destination: Body,
    font: 0,
    hidden: false,
    page: 1252,
    fallback: 1,
  }
  let mut pending = 0
  let fonts : Map[Int32, Int32] = Map([])
  let mut default_font = 0
  // Only the ANSI arm of an upr pair needs a separate output buffer.
  let parents : Array[(TextGroup, @buffer.Buffer?)] = []
  let ansi = @buffer.Buffer()
  let mut out = @buffer.Buffer()
  let mut pos = 0
  while pos < source.length() {
    let byte = source[pos]
    pos += 1
    match byte.to_int() {
      123 | 125 => {
        flush_ansi(ansi, group, fonts, out)
        pending = 0
        if byte == 123 {
          guard parents.length() < 256 else {
            raise Unsupported("RTF preview group limit")
          }
          parents.push((group, None))
        } else {
          guard parents.pop() is Some((previous, saved)) else {
            raise Invalid("unbalanced RTF group")
          }
          group = previous
          if saved is Some(outer) {
            // A valid Unicode arm replaces, never appends to, the ANSI
            // fallback. Nested groups and bin data used the normal lexer.
            if unicode_arm(source, pos) is Some(body) {
              parents.push((group, None))
              pos = body
            } else {
              outer.write_bytesview(out.to_bytes())
            }
            out = outer
          }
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
            } else if !group.hidden && group.destination is Body {
              ansi.write_byte((hi * 16 + lo).to_byte())
            }
          } else if symbol == 42 {
            flush_ansi(ansi, group, fonts, out)
            group = { ..group, destination: Skip, }
          } else if pending > 0 {
            pending -= 1
          } else if !group.hidden && group.destination is Body {
            match symbol {
              92 | 123 | 125 => ansi.write_byte(symbol.to_byte())
              126 | 95 => {
                flush_ansi(ansi, group, fonts, out)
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
        flush_ansi(ansi, group, fonts, out)
        if non_body(name) {
          group = { ..group, destination: Skip, }
          continue
        }
        match group.destination {
          Skip => continue
          FontTable(entry) => {
            if supplied && value >= 0 {
              let destination = font_control(fonts, entry, name, value)
              group = { ..group, destination, }
            }
            continue
          }
          Body => ()
        }
        match name {
          "fonttbl" => group = { ..group, destination: FontTable(None), }
          "deff" if supplied && value >= 0 => {
            default_font = value
            group = { ..group, font: value, }
          }
          "f" if supplied && value >= 0 => group = { ..group, font: value, }
          "upr" => {
            let first = next_arm(source, pos)
            if first < source.length() && source[first] == 123 {
              guard parents.length() < 256 else {
                raise Unsupported("RTF preview group limit")
              }
              parents.push((group, Some(out)))
              out = @buffer.Buffer()
              pos = first + 1
            }
          }
          "v" => group = { ..group, hidden: !supplied || value != 0, }
          "plain" => group = { ..group, hidden: false, font: default_font, }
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
        } else if !group.hidden && group.destination is Body {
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

///|
/// A by-value file. Index is its zero-based position among all attachment
/// storages of this message, including embedded mail.
pub(all) struct Attachment {
  index : Int32
  filename : String?
  media_type : String?
  data : Bytes
}

///|
/// Attachment properties belong to the wrapper. The child owns its own
/// address list, bodies and attachment numbering.
pub(all) struct EmbeddedMessage {
  index : Int32
  filename : String?
  media_type : String?
  message : Message
}

///|
pub(all) struct Message {
  envelope : Envelope
  attachments : Array[Attachment]
  embedded : Array[EmbeddedMessage]
  rtf : Bytes?
}

///|
/// Parse the whole mail tree before returning any result. Embedded messages
/// share the compound file and its read limits, but never share property maps.
pub fn parse(
  bytes : Bytes,
  fallback_codepage~ : Int32 = 1252,
) -> Message raise MsgError {
  let c = open_compound(bytes)
  read_message(c, c.entries[0], fallback_codepage, 0)
}

///|
fn read_message(
  c : Compound,
  entry : Entry,
  fallback : Int32,
  depth : Int32,
) -> Message raise MsgError {
  guard depth <= 32 else {
    raise Unsupported("more than 32 embedded message levels")
  }
  let root = properties(
    c,
    entry,
    if depth == 0 {
      32
    } else {
      24
    },
    fallback_page=fallback,
  )
  let rtf = root.rtf_body()
  let envelope = read_envelope(root, rtf)
  let attachments : Array[Attachment] = []
  let embedded : Array[EmbeddedMessage] = []
  for index, storage in root.storages("__ATTACH_VERSION1.0_#") {
    let row = properties(c, storage, 8, fallback_page=root.codepage)
    let filename = match row.text("3707") {
      Some(n) => Some(n)
      None => row.text("3704")
    }
    let media_type = row.text("370E")
    let payload = row.members.get("__SUBSTG1.0_37010102")
    let child = row.members.get("__SUBSTG1.0_3701000D")
    match row.numbers.get(0x3705) {
      Some(1) => {
        guard payload is Some(data) && child is None else {
          raise Invalid("part \{index}: expected only a file data stream")
        }
        attachments.push({
          index,
          filename,
          media_type,
          data: c.read_stream(data),
        })
      }
      Some(5) => {
        guard child is Some(store) && store.kind == 1 && payload is None else {
          raise Invalid(
            "part \{index}: expected only an embedded message storage",
          )
        }
        let message = read_message(c, store, root.codepage, depth + 1) catch {
          Invalid(detail) => raise Invalid("part \{index}/" + detail)
          Unsupported(detail) => raise Unsupported("part \{index}/" + detail)
        }
        embedded.push({ index, filename, media_type, message, })
      }
      Some(method) =>
        raise Unsupported("part \{index}: attachment method \{method}")
      None => raise Invalid("part \{index}: missing attachment method")
    }
  }
  { envelope, attachments, embedded, rtf, }
}

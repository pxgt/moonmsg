///|
pub(all) struct Attachment {
  filename : String?
  media_type : String?
  data : Bytes
}

///|
pub(all) struct Message {
  envelope : Envelope
  attachments : Array[Attachment]
  rtf : Bytes?
}

///|
/// Read an Outlook mail item. Ordinary file attachments retain their
/// order, original names and exact bytes. Unsupported attachment methods fail
/// the operation before a caller can mistake a partial message for a complete one.
pub fn parse(
  bytes : Bytes,
  fallback_codepage~ : Int32 = 1252,
) -> Message raise MsgError {
  let c = open_compound(bytes)
  let root = properties(c, c.entries[0], 32, fallback_page=fallback_codepage)
  let rtf = root.rtf_body()
  let envelope = read_envelope(root, rtf)
  let attachments = []
  for storage in root.storages("__ATTACH_VERSION1.0_#") {
    let row = properties(c, storage, 8, fallback_page=root.codepage)
    guard row.numbers.get(0x3705) is Some(1) else {
      raise Unsupported("expected a by-value file attachment")
    }
    guard row.members.get("__SUBSTG1.0_37010102") is Some(data) else {
      raise Invalid("file attachment has no data stream")
    }
    let name = match row.text("3707") {
      Some(n) => Some(n)
      None => row.text("3704")
    }
    attachments.push({
      filename: name,
      media_type: row.text("370E"),
      data: c.read_stream(data),
    })
  }
  { envelope, attachments, rtf, }
}

///|
/// Nested messages remain linked to their original attachment positions.
fn record_for(message : @msg.Message) -> Json {
  let record : Json = {
    "title": message.envelope.subject.map_or(Json::null(), Json::string),
    "body": match (message.envelope.text, message.envelope.rtf_text) {
      // Only the index chooses a fallback. Keep nonblank text verbatim.
      (Some(s), Some(rich)) if s.iter().all(c => c.is_whitespace()) =>
        Json(rich)
      (Some(s), _) => Json(s)
      (None, Some(rich)) => Json(rich)
      (None, None) => Json::null()
    },
    "contacts": Json(message.envelope.recipients),
  }
  if record is Object(fields) {
    if message.envelope.html is Some(html) {
      fields["html"] = Json(html)
    }
    if !message.embedded.is_empty() {
      let nested : Array[Json] = []
      for child in message.embedded {
        nested.push({
          "index": Json(child.index),
          "message": record_for(child.message),
        })
      }
      fields["embedded"] = Json(nested)
    }
  }
  record
}

///|
fn main raise {
  let args = @env.args()
  let message = @msg.parse(@fs.read_file_to_bytes(args[args.length() - 1]))
  println(record_for(message).stringify())
}

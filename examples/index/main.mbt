///|
/// A consumer's single search-index record, built through the public API.
fn main raise {
  let args = @env.args()
  let path = args[args.length() - 1]
  let message = @msg.parse(@fs.read_file_to_bytes(path))
  let record : Json = {
    "title": match message.envelope.subject {
      Some(s) => Json(s)
      None => Json::null()
    },
    "body": match message.envelope.text {
      Some(s) => Json(s)
      None => message.envelope.rtf_text.map_or(Json::null(), Json::string)
    },
    "contacts": Json(message.envelope.recipients),
  }
  if message.envelope.html is Some(html) && record is Object(fields) {
    fields["html"] = Json(html)
  }
  println(record.stringify())
}

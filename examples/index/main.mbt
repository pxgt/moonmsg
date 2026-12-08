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
      None => Json::null()
    },
    "contacts": Json(message.envelope.recipients),
  }
  println(record.stringify())
}

///|
#derive(Debug, ToJson)
pub(all) struct Recipient {
  kind : String
  name : String?
  address : String?
}

///|
pub extend Recipient with @debug.Debug::{to_repr}

///|
pub extend Recipient with ToJson::{to_json}

///|
#derive(Debug, ToJson)
pub(all) struct Envelope {
  message_class : String
  subject : String?
  sender_name : String?
  sender_address : String?
  recipients : Array[Recipient]
  text : String?
  html : String?
  has_html : Bool
  has_rtf : Bool
  rtf_text : String?
}

///|
pub extend Envelope with @debug.Debug::{to_repr}

///|
pub extend Envelope with ToJson::{to_json}

///|
fn Properties::address(
  self : Properties,
  preferred : String,
  fallback : String,
) -> String? raise MsgError {
  match self.text(preferred) {
    Some(s) => Some(s)
    None => self.text(fallback)
  }
}

///|
fn read_envelope(root : Properties, rtf : Bytes?) -> Envelope raise MsgError {
  guard root.text("001A") is Some(message_class) else {
    raise Invalid("missing message class")
  }
  let upper = message_class.to_upper()
  guard upper == "IPM.NOTE" || upper.has_prefix("IPM.NOTE.") else {
    raise Unsupported("not a mail message: " + message_class)
  }
  let recipients = []
  for storage in root.storages("__RECIP_VERSION1.0_#") {
    let row = properties(root.compound, storage, 8, fallback_page=root.codepage)
    let kind = match row.numbers.get(0x0c15) {
      Some(1) => "to"
      Some(2) => "cc"
      Some(3) => "bcc"
      _ => raise Unsupported("unrecognized recipient type")
    }
    recipients.push({
      kind,
      name: row.text("3001"),
      address: row.address("39FE", "3003"),
    })
  }
  let html = root.html_body()
  {
    message_class,
    subject: root.text("0037"),
    sender_name: root.text("0C1A"),
    sender_address: root.address("5D01", "0C1F"),
    recipients,
    text: root.text("1000"),
    html,
    has_html: html is Some(_),
    has_rtf: rtf is Some(_),
    rtf_text: rtf.bind(rtf_preview),
  }
}

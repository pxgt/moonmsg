///|
fn decode_codepage(data : Bytes, page : Int32) -> String raise MsgError {
  // ISO-8859-1 maps the entire byte range directly, unlike Windows-1252.
  if page == 28591 {
    return String::from_iter(data.iter().map(b => b.to_char()))
  }
  if page == 20127 {
    for byte in data {
      guard byte < 128 else {
        raise Invalid("non-ASCII byte in declared US-ASCII text")
      }
    }
    return String::from_iter(data.iter().map(b => b.to_char()))
  }
  let label = match page {
    1250..<=1258 => "windows-\{page}"
    65001 => "utf-8"
    936 => "gbk"
    54936 => "gb18030"
    950 => "big5"
    932 => "shift_jis"
    949 => "euc-kr"
    _ => raise Unsupported("code page \{page}")
  }
  match @charset.decode(data, label) {
    Ok(s) => s
    Err(_) => raise Unsupported("decoder for code page \{page}")
  }
}

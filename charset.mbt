///|
fn decode_codepage(data : Bytes, page : Int32) -> String raise MsgError {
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

///|
test "RTF switches code pages by font and restores the parent" {
  let rtf = b"{\\rtf1\\ansi\\ansicpg1252\\deff0{\\fonttbl" +
    b"{\\f0\\fcharset0 A;}{\\f1\\fcharset134 B;}{\\f2\\fcharset204 C;}}" +
    b"\\f0 Caf\\'e9{\\f1 \\'c4\\'e3{\\f2 \\'cf\\'f0}\\'ba\\'c3}\\'e9}"
  assert_eq(visible_rtf(rtf), "Café你Пр好é")
}

///|
test "RTF flat table, default font, plain reset and explicit font code page" {
  let rtf = b"{\\rtf1\\ansi\\ansicpg1252\\deff4{\\fonttbl" +
    b"\\f4\\fcharset134 A;\\f9\\cpg1251\\fcharset134 B;}" +
    b"\\'c4\\'e3\\f9\\'cf\\'f0\\plain\\'ba\\'c3}"
  assert_eq(visible_rtf(rtf), "你Пр好")
}

///|
test "RTF nested alternatives emit the Unicode arm once and skip private destinations" {
  let rtf = b"{\\rtf1\\ansi A{\\upr{one{\\b OLD}}{\\*\\ud \\uc2\\u20320??" +
    b"{\\upr{two}{\\*\\ud \\u22909??}}}}{\\*\\ud never}{\\v hidden}" +
    b"{\\*\\other{\\upr{x}{\\*\\ud hidden}}}Z}"
  assert_eq(visible_rtf(rtf), "A你好Z")
}

///|
test "RTF legacy fallback requires an immediate Unicode sibling with the exact keyword" {
  let rtf = b"{\\rtf1{\\upr{old\\{text\\}}{\\*\\udata OTHER}}" +
    b"{\\upr{!}}{\\*\\ud unrelated}}"
  assert_eq(visible_rtf(rtf), "old{text}!")
}

///|
test "RTF names, binary braces and private font declarations never enter body" {
  let rtf = b"{\\rtf1\\ansi\\ansicpg1252" +
    b"{\\fonttbl{\\f1\\fcharset204{\\*\\falt Private;} Arial;}}" +
    b"{\\*\\other{\\fonttbl{\\f1\\fcharset134 Bad;}}}" +
    b"{\\upr{{\\pict\\bin3 }{} }old}{\\*\\ud \\f1\\'cf\\'f0}}\\'e9}"
  assert_eq(visible_rtf(rtf), "Прé")
}

///|
test "RTF line wrapping and adjacent pairs preserve local fallback counts" {
  let rtf = b"{\\rtf1\\uc1{\\upr\r\n{A}\r\n{\r\n\\*\r\n\\ud \\uc0\\u945}}" +
    b"{\\upr{B}{\\*\\ud \\u946?}}\\u947?}"
  assert_eq(visible_rtf(rtf), "αβγ")
}

///|
test "RTF font scope, Unicode arms and malformed streams stay bounded" {
  assert_eq(rtf_preview(b"{\\rtf1{\\upr{old}{\\*\\ud broken}"), None)
  assert_eq(rtf_preview(b"{\\rtf1{\\upr{\\bin500 x}{\\*\\ud test}}}"), None)
  let rtf = b"{\\rtf1\\ansi\\ansicpg1251{\\fonttbl{\\f2 Name;}}\\f2\\'cf\\'f0}"
  assert_eq(visible_rtf(rtf), "Пр")
}

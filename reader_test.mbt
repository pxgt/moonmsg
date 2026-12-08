///|
test "plain RFC822 and an empty file are rejected as non-binary mail" {
  for data in [b"", b"From: person@example.test\r\n\r\nHello"] {
    let reason = try {
      ignore(@moonmsg.parse(data))
      ""
    } catch {
      e => e.reason()
    }
    assert_eq(reason, "invalid MSG: expected binary Outlook compound file")
  }
}

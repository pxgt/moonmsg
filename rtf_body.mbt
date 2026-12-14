///|
/// The 207-byte protocol seed is specified by MS-OXRTFCP 15.0 §2.1.2.1.
/// Its provenance and distribution permission are recorded in NOTICE.md.
let rtf_dictionary_seed : Bytes = b"{\\rtf1\\ansi\\mac\\deff0\\deftab720{\\fonttbl;}{\\f0\\fnil \\froman \\fswiss \\fmodern \\fscript \\fdecor MS Sans SerifSymbolArialTimes New RomanCourier{\\colortbl\\red0\\green0\\blue0\r\n\\par \\pard\\plain\\f0\\fs20\\b\\i\\u\\tab\\tx"

///|
let rtf_crc_table : FixedArray[UInt32] = FixedArray::makei(256, i => {
  let mut v = i.reinterpret_as_uint()
  for _ in 0..<8 {
    v = if (v & 1U) == 0U { v >> 1 } else { (v >> 1) ^ 0xedb88320U }
  }
  v
})

///|
fn rtf_crc(data : BytesView) -> UInt32 {
  let mut sum = 0U
  for byte in data {
    let index = ((sum ^ byte.to_uint()) & 255U).reinterpret_as_int()
    sum = (sum >> 8) ^ rtf_crc_table[index]
  }
  sum
}

///|
fn unpack_rtf(stream : Bytes) -> Bytes raise MsgError {
  guard stream.length() >= 16 else { raise Invalid("truncated RTF header") }
  guard dword(stream, 0) == stream.length() - 4 else {
    raise Invalid("RTF stream size mismatch")
  }
  let payload = stream[16:]
  match stream[8:12] {
    [0x4d, 0x45, 0x4c, 0x41] => return payload.to_owned() // MELA: ignore CRC and read to EOF (§2.2.3.1).
    [0x4c, 0x5a, 0x46, 0x75] => ()
    _ => raise Invalid("unknown RTF compression type")
  }
  guard rtf_crc(payload) == dword(stream, 12).reinterpret_as_uint() else {
    raise Invalid("RTF checksum mismatch")
  }
  let size = dword(stream, 4)
  guard size >= 0 && size <= 134217728 else {
    raise Unsupported("RTF output exceeds 128 MiB")
  }
  let dictionary : FixedArray[Byte] = FixedArray::make(4096, 0)
  for i, b in rtf_dictionary_seed {
    dictionary[i] = b
  }
  let mut write_at = rtf_dictionary_seed.length()
  let mut initialized = write_at
  let mut pos = 0
  let output = @buffer.Buffer()
  while pos < payload.length() {
    let flags = payload[pos].to_int()
    pos += 1
    for bit in 0..<8 {
      guard pos < payload.length() else {
        raise Invalid("RTF stream lacks end marker")
      }
      if (flags & (1 << bit)) == 0 {
        guard output.length() < size else {
          raise Invalid("RTF output exceeds declared size")
        }
        let b = payload[pos]
        pos += 1
        output.write_byte(b)
        dictionary[write_at] = b
        write_at = (write_at + 1) & 4095
        if initialized < 4096 {
          initialized += 1
        }
      } else {
        guard pos + 1 < payload.length() else {
          raise Invalid("truncated RTF reference")
        }
        let token = (payload[pos].to_int() << 8) | payload[pos + 1].to_int()
        pos += 2
        let mut read_at = token >> 4
        if read_at == write_at {
          guard output.length() == size else {
            raise Invalid("RTF output size mismatch")
          }
          return output.to_bytes()
        }
        let length = (token & 15) + 2
        guard length <= size - output.length() else {
          raise Invalid("RTF output exceeds declared size")
        }
        for _ in 0..<length {
          guard read_at < initialized else {
            raise Invalid("RTF reference outside initialized dictionary")
          }
          let b = dictionary[read_at]
          output.write_byte(b)
          dictionary[write_at] = b
          write_at = (write_at + 1) & 4095
          read_at = (read_at + 1) & 4095
          if initialized < 4096 {
            initialized += 1
          }
        }
      }
    }
  }
  raise Invalid("RTF stream lacks end marker")
}

///|
fn Properties::rtf_body(self : Properties) -> Bytes? raise MsgError {
  guard self.members.get("__SUBSTG1.0_10090102") is Some(entry) else {
    return None
  }
  let stream = self.compound.read_stream(entry)
  if stream.length() >= 8 && dword(stream, 4) > self.compound.rtf_budget {
    raise Unsupported("aggregate RTF bodies exceed 128 MiB")
  }
  let data = unpack_rtf(stream)
  guard data.length() <= self.compound.rtf_budget else {
    raise Unsupported("aggregate RTF bodies exceed 128 MiB")
  }
  self.compound.rtf_budget -= data.length()
  Some(data)
}

///|
priv struct FileInfo {
  filename : String?
  media_type : String?
  output : String
  size : Int32
  sha256 : String
} derive(ToJson)

///|
fn describe(message : @msg.Message) -> Json {
  let files : Array[FileInfo] = []
  for i, a in message.attachments {
    files.push({
      filename: a.filename,
      media_type: a.media_type,
      output: "part-\{i}.bin",
      size: a.data.length(),
      sha256: @crypto.bytes_to_hex_string(@crypto.sha256(a.data)),
    })
  }
  { "mail": Json(message.envelope), "attachments": Json(files) }
}

///|
fn extract(message : @msg.Message, dir : String, report : String) -> Unit raise {
  guard create_new_dir(dir) else {
    fail("output directory must be new and its parent must exist")
  }
  let created = []
  try {
    if message.rtf is Some(rtf) {
      let path = dir + "/body.rtf"
      created.push(path)
      @fs.write_bytes_to_file(path, rtf)
    }
    for i, a in message.attachments {
      let path = dir + "/part-\{i}.bin"
      created.push(path)
      @fs.write_bytes_to_file(path, a.data)
    }
    let manifest = dir + "/manifest.json"
    created.push(manifest)
    @fs.write_string_to_file(manifest, report)
  } catch {
    err => {
      for path in created {
        @fs.remove_file(path) catch {
          _ => ()
        }
      }
      @fs.remove_dir(dir) catch {
        _ => ()
      }
      raise err
    }
  }
}

///|
fn read_message(path : String) -> @msg.Message raise {
  let input = @fs.read_file_to_bytes(path)
  @msg.parse(input) catch {
    error => fail(error.reason())
  }
}

///|
fn inventory(paths : ArrayView[String]) -> Unit {
  let rows : Array[Json] = []
  let mut failed = false
  for path in paths {
    try {
      let report = describe(read_message(path))
      rows.push({ "path": Json(path), "result": report })
    } catch {
      err => {
        failed = true
        rows.push({ "path": Json(path), "error": Json(err.to_string()) })
      }
    }
  }
  println(Json(rows).stringify())
  if failed {
    @sys.exit(1)
  }
}

///|
fn main {
  let argv = @env.args()
  let args = argv[argument_start():]
  if args.length() >= 2 && args[0] == "inventory" {
    return inventory(args[1:])
  }
  guard (args.length() == 2 && args[0] == "inspect") ||
    (args.length() == 3 && args[0] == "extract") else {
    println(
      "usage: moonmsg inspect FILE | extract FILE NEW_DIRECTORY | inventory FILE ...",
    )
    @sys.exit(2)
  }
  try {
    let message = read_message(args[1])
    let report = describe(message).stringify()
    if args[0] == "extract" {
      extract(message, args[2], report)
    }
    println(report)
  } catch {
    err => {
      println("moonmsg: \{err}")
      @sys.exit(1)
    }
  }
}

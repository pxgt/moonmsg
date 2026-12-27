///|
#derive(ToJson)
priv struct FileInfo {
  filename : String?
  media_type : String?
  output : String
  size : Int32
  sha256 : String
}

///|
#derive(ToJson)
priv struct EmbeddedInfo {
  filename : String?
  media_type : String?
  index : Int32
  output : String
  message : Json
}

///|
priv struct ExportLog {
  files : Array[String]
  dirs : Array[String]
}

///|
fn ExportLog::rollback(self : ExportLog) -> Unit {
  for path in self.files {
    @fs.remove_file(path) catch {
      _ => ()
    }
  }
  for path in self.dirs.rev() {
    @fs.remove_dir(path) catch {
      _ => ()
    }
  }
}

///|
/// Use one traversal for inspection and export. Every path stored in the
/// manifest is relative to the directory of the owning message.
fn walk(message : @msg.Message, dest : String?, log : ExportLog) -> Json raise {
  if dest is Some(dir) {
    guard create_new_dir(dir) else {
      fail("output directory must be new and its parent must exist")
    }
    log.dirs.push(dir)
    if message.rtf is Some(rtf) {
      let path = dir + "/body.rtf"
      log.files.push(path)
      @fs.write_bytes_to_file(path, rtf)
    }
  }
  let files : Array[FileInfo] = []
  for a in message.attachments {
    let output = "part-\{a.index}.bin"
    if dest is Some(dir) {
      let path = dir + "/" + output
      log.files.push(path)
      @fs.write_bytes_to_file(path, a.data)
    }
    files.push({
      filename: a.filename,
      media_type: a.media_type,
      output,
      size: a.data.length(),
      sha256: @crypto.bytes_to_hex_string(@crypto.sha256(a.data)),
    })
  }
  let children : Array[EmbeddedInfo] = []
  for child in message.embedded {
    let output = "mail-\{child.index}"
    let location = dest.map(dir => dir + "/" + output)
    children.push({
      filename: child.filename,
      media_type: child.media_type,
      index: child.index,
      output,
      message: walk(child.message, location, log),
    })
  }
  let report : Json = {
    "mail": Json(message.envelope),
    "attachments": Json(files),
  }
  if !children.is_empty() && report is Object(fields) {
    fields["embedded"] = Json(children)
  }
  if dest is Some(dir) {
    let path = dir + "/manifest.json"
    log.files.push(path)
    @fs.write_bytes_to_file(path, @utf8.encode(report.stringify()))
  }
  report
}

///|
fn describe(message : @msg.Message, dest? : String) -> Json raise {
  let log : ExportLog = { files: [], dirs: [], }
  errdefer log.rollback()
  walk(message, dest, log)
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
    let report = if args[0] == "extract" {
      describe(message, dest=args[2])
    } else {
      describe(message)
    }
    println(report.stringify())
  } catch {
    err => {
      println("moonmsg: \{err}")
      @sys.exit(1)
    }
  }
}

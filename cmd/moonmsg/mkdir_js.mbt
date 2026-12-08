///|
#module("node:fs")
extern "js" fn mkdir_sync(path : String) -> Unit = "mkdirSync"

///|
extern "js" fn exclusive(create : (String) -> Unit, dir : String) -> Bool =
  #| (create, dir) => { try { create(dir); return true; } catch { return false; } }

///|
fn create_new_dir(dir : String) -> Bool {
  exclusive(mkdir_sync, dir)
}

///|
fn argument_start() -> Int32 {
  2
}

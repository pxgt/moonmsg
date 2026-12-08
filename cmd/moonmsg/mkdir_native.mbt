///|
#borrow(path)
extern "C" fn create_dir_utf8(path : Bytes) -> Int32 = "moonmsg_create_new_dir"

///|
fn create_new_dir(dir : String) -> Bool {
  create_dir_utf8(@utf8.encode(dir + "\u0000")) == 0
}

///|
fn argument_start() -> Int32 {
  1
}

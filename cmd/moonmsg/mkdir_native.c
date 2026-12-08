/* The caller supplies a NUL-terminated UTF-8 path. mkdir must fail on EEXIST. */
#ifdef _WIN32
#include <windows.h>
#include <direct.h>
#include <stdlib.h>
int moonmsg_create_new_dir(const char *path) {
  int len = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, NULL, 0);
  if (!len) return -1;
  wchar_t *wide = calloc((size_t)len, sizeof(*wide));
  if (!wide) return -1;
  int ok = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, path, -1, wide, len);
  int result = ok ? _wmkdir(wide) : -1;
  free(wide);
  return result;
}
#else
#include <sys/stat.h>
int moonmsg_create_new_dir(const char *path) { return mkdir(path, 0700); }
#endif

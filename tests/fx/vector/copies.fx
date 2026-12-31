func @sized sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 24
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  v4: i64 = load.8 v3 + 16 !w
  ret v4
}
func @zeros sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 40
  v3: i64 = const 256
  v4: i64 = call @memset sysv (v1, v3, v2) -> int
  ret v4
}
func @nothing sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @asked sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @large sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 72
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @filled sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 1
  v2: i64 = const 16
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @moved sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 16
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}

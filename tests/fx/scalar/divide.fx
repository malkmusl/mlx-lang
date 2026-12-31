func @tenth sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = const 10
  v4: i64 = udiv v2, v3
  v5: i64 = urem v2, v3
  v6: i64 = add v4, v5
  ret v6
}
func @seventh sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = const 7
  v4: i64 = udiv v2, v3
  ret v4
}
func @signed sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v0
  v3: i64 = const -90
  v4: i64 = sdiv v2, v3
  v5: i64 = srem v2, v3
  v6: i64 = add v4, v5
  ret v6
}
func @long sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 24
  v3: i64 = sdiv v0, v2
  v4: i64 = udiv v1, v2
  v5: i64 = add v3, v4
  ret v5
}
func @third sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = const 3
  v4: i64 = urem v2, v3
  brif v4, b1, b2
b1:
  ret v0
b2:
  ret v1
}
func @large sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = const 3000000000
  v4: i64 = udiv v2, v3
  v5: i64 = zext8 v1
  v6: i64 = const 1000
  v7: i64 = urem v5, v6
  v8: i64 = add v4, v7
  ret v8
}
func @unknown sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = udiv v2, v1
  v4: i64 = const 3
  v5: i64 = sdiv v4, v0
  v6: i64 = add v3, v5
  ret v6
}
func @even sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = const 90
  v4: i64 = udiv v2, v3
  v5: i64 = const 28
  v6: i64 = udiv v1, v5
  v7: i64 = xor v4, v6
  ret v7
}

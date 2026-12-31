func @twice sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = add v0, v0
  ret v1
}
func @kept sysv (int) -> (int) noinline {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 5
  v2: i64 = xor v0, v1
  ret v2
}
func @through sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call v0 sysv (v1) -> int
  v3: i64 = const 1
  v4: i64 = add v2, v3
  ret v4
}
func @config sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 8 !w
  v3: i64 = load.8 v0 + 0 !w
  v4: i64 = add v1, v3
  v5: i64 = call v2 sysv (v4) -> int
  ret v5
}
func @d_argument sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = gaddr @twice + 0
  v2: i64 = call @through sysv (v1, v0) -> int
  ret v2
}
func @d_struct sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 3
  store.8 v1 + 0, v2 !w
  v3: i64 = gaddr @twice + 0
  store.8 v1 + 8, v3 !w
  v4: i64 = call @config sysv (v1, v0) -> int
  ret v4
}
func @d_noinline sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = gaddr @kept + 0
  v2: i64 = call @through sysv (v1, v0) -> int
  ret v2
}
func @d_unknown sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @through sysv (v1, v0) -> int
  ret v2
}
func @d_either sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  v2: i64 = gaddr @twice + 0
  br b3
b2:
  v3: i64 = gaddr @kept + 0
  br b3
b3:
  v4: i64 = phi [b1: v2] [b2: v3]
  v5: i64 = call v4 sysv (v0) -> int
  ret v5
}

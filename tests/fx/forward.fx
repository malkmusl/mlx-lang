func @stored sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.4 v0 + 8, v1 !w
  store.8 v0 + 16, v1 !w
  v2: i64 = load.4s v0 + 8 !w
  v3: i64 = load.8 v0 + 16 !w
  v4: i64 = add v2, v3
  ret v4
}
func @between sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  store.8 v1 + 0, v0 !w
  v2: i64 = load.8 v0 + 0 !w
  ret v2
}
func @called sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v1 !w
  v3: i64 = load.8 v2 + 8 !w
  v4: i64 = call @callee sysv (v2) -> int
  v5: i64 = load.8 v2 + 0 !w
  v6: i64 = add v3, v5
  ret v6
}
func @narrow sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  v2: i64 = load.4 v0 + 0 !w
  ret v2
}
func @zeroed sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  memzero v0, 32 !w
  store.8 v0 + 8, v1 !w
  v2: i64 = load.4s v0 + 20 !w
  v3: i64 = load.8 v0 + 24 !w
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = add v2, v3
  v6: i64 = add v5, v4
  ret v6
}
func @copied sysv (int, int) -> (int) {
  obj o0 4096 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  memcpy v2, v0, 4096 !w
  v3: i64 = load.4s v2 + 2000 !w
  v4: i64 = load.8 v2 + 8 !w
  v5: i64 = add v3, v4
  ret v5
}
func @chain sysv (int, int) -> (int) {
  obj o0 2048 align 8 words 0
  obj o1 2048 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  memcpy v2, v0, 2048 !w
  brif v1, b1, b2
b1:
  memcpy v3, v2, 2048 !w
  v4: i64 = load.8 v3 + 1024 !w
  ret v4
b2:
  ret v1
}
func @rewritten sysv (int, int) -> (int) {
  obj o0 2048 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  memcpy v2, v0, 2048 !w
  store.8 v0 + 64, v1 !w
  store.4 v2 + 68, v1 !w
  v3: i64 = load.8 v2 + 64 !w
  ret v3
}
func @joined sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  br b3
b3:
  v2: i64 = load.8 v0 + 0 !w
  ret v2
}

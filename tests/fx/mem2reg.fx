func @join sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  brif v1, b1, b2
b1:
  v3: i64 = load.8 v2 + 0 !w
  v4: i64 = add v3, v1
  store.8 v2 + 0, v4 !w
  br b2
b2:
  v5: i64 = load.8 v2 + 0 !w
  ret v5
}
func @count sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  v4: i64 = const 0
  store.8 v2 + 0, v4 !w
  store.8 v3 + 0, v1 !w
  br b1
b1:
  v5: i64 = load.8 v2 + 0 !w
  v6: i64 = const 10
  v7: i64 = icmp.lt v5, v6
  brif v7, b2, b3
b2:
  v8: i64 = load.8 v3 + 0 !w
  v9: i64 = add v8, v5
  store.8 v3 + 0, v9 !w
  v10: i64 = const 1
  v11: i64 = add v5, v10
  store.8 v2 + 0, v11 !w
  br b1
b3:
  v12: i64 = load.8 v3 + 0 !w
  ret v12
}
func @given sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  call @callee sysv (v2) -> none
  v3: i64 = load.8 v2 + 0 !w
  ret v3
}
func @narrow sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  v3: i64 = load.4s v2 + 0 !w
  ret v3
}
func @single sysv (f32, int) -> (float) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: f32 = param float 0
  v1: i64 = param int 0
  v2: i64 = oaddr o0 + 0
  store.4 v2 + 0, v0 !w
  brif v1, b1, b2
b1:
  v3: f32 = load.4 v2 + 0 !w
  v4: f32 = fadd v3, v0
  store.4 v2 + 0, v4 !w
  br b2
b2:
  v5: f32 = load.4 v2 + 0 !w
  ret v5
}
func @unset sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  brif v1, b1, b2
b1:
  store.8 v2 + 0, v0 !w
  br b2
b2:
  v3: i64 = load.8 v2 + 0 !w
  ret v3
}

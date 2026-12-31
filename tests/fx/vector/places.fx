func @byhand sysv (int, f32) -> (float) {
  obj o0 47 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: i64 = oaddr o0 + 0
  v3: i64 = const 15
  v4: i64 = add v2, v3
  v5: i64 = const -16
  v6: i64 = and v4, v5
  v7: f32 = load.4 v0 + 0 !w
  store.4 v6 + 0, v7 !w
  store.4 v6 + 4, v1 !w
  store.4 v6 + 16, v1 !w
  v8: f32 = load.4 v6 + 0 !w
  v9: f32 = load.4 v6 + 4 !w
  v10: f32 = fadd v8, v9
  ret v10
}
func @asked sysv (int, f32) -> (int) {
  obj o0 47 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: i64 = oaddr o0 + 0
  v3: i64 = const 15
  v4: i64 = add v2, v3
  v5: i64 = const -16
  v6: i64 = and v4, v5
  store.4 v6 + 0, v1 !w
  v7: i64 = const 8
  v8: i64 = and v6, v7
  v9: i64 = load.4 v6 + 0 !w
  v10: i64 = add v8, v9
  ret v10
}
func @uneven sysv (int, f32) -> (float) {
  obj o0 24 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: i64 = oaddr o0 + 0
  v3: i64 = const 7
  v4: i64 = add v2, v3
  v5: i64 = const -16
  v6: i64 = and v4, v5
  store.4 v6 + 16, v1 !w
  v8: f32 = load.4 v6 + 16 !w
  ret v8
}

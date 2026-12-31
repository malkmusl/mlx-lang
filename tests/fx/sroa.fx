func @pair sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
  obj o2 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  v4: i64 = oaddr o2 + 0
  store.4 v2 + 0, v0 !w
  store.4 v2 + 4, v1 !w
  v5: i64 = load.8 v2 + 0 !w
  store.8 v3 + 0, v5 !w
  v6: i64 = load.8 v3 + 0 !w
  store.8 v4 + 0, v6 !w
  v7: i64 = load.4s v4 + 0 !w
  v8: i64 = load.4s v4 + 4 !w
  v9: i64 = sub v7, v8
  ret v9
}
func @floats sysv (int, int) -> (float) {
  obj o0 16 align 8 words 0
  obj o1 16 align 8 words 0
  obj o2 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  v4: i64 = oaddr o2 + 0
  v5: f32 = load.4 v0 + 0 !w
  v6: f32 = load.4 v0 + 4 !w
  v7: f32 = load.4 v0 + 8 !w
  v8: f32 = load.4 v0 + 12 !w
  store.4 v2 + 0, v5 !w
  store.4 v2 + 4, v6 !w
  store.4 v2 + 8, v7 !w
  store.4 v2 + 12, v8 !w
  v9: i64 = load.8 v2 + 0 !w
  v10: i64 = load.8 v2 + 8 !w
  store.8 v3 + 0, v9 !w
  store.8 v3 + 8, v10 !w
  v11: i64 = load.8 v3 + 0 !w
  v12: i64 = load.8 v3 + 8 !w
  store.8 v4 + 0, v11 !w
  store.8 v4 + 8, v12 !w
  v13: f32 = load.4 v4 + 0 !w
  v14: f32 = load.4 v4 + 12 !w
  v15: f32 = fadd v13, v14
  ret v15
}
func @word sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  store.1 v2 + 3, v1 !w
  store.8 v2 + 8, v1 !w
  v3: i64 = load.8 v2 + 0 !w
  v4: i64 = load.2s v2 + 10 !w
  v5: i64 = add v3, v4
  ret v5
}
func @copied sysv (int, int) -> (int) {
  obj o0 24 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  memcpy v2, v0, 24 !w
  v3: i64 = load.4s v2 + 4 !w
  v4: i64 = load.8 v2 + 16 !w
  v5: i64 = add v3, v4
  store.4 v2 + 0, v5 !w
  memcpy v1, v2, 24 !w
  ret v5
}
func @cleared sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  objlive o0
  memzero v2, 16 !w
  store.4 v2 + 8, v0 !w
  v3: i64 = load.8 v2 + 0 !w
  v4: i64 = load.4 v2 + 8 !w
  v5: i64 = load.4 v2 + 12 !w
  v6: i64 = add v3, v4
  v7: i64 = add v6, v5
  objdead o0
  ret v7
}
func @chosen sysv (int, int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = oaddr o0 + 0
  v4: i64 = oaddr o1 + 0
  store.4 v3 + 0, v1 !w
  store.4 v3 + 4, v2 !w
  store.4 v4 + 0, v2 !w
  store.4 v4 + 4, v1 !w
  v5: i64 = select v0, v3, v4
  v6: i64 = const 4
  v7: i64 = add v5, v6
  v8: i64 = load.4s v7 + 0 !w
  v9: i64 = load.4s v5 + 0 !w
  v10: i64 = sub v9, v8
  ret v10
}
func @merged sysv (int, int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = oaddr o0 + 0
  v4: i64 = oaddr o1 + 0
  store.4 v3 + 0, v1 !w
  store.4 v3 + 4, v2 !w
  store.4 v4 + 0, v2 !w
  store.4 v4 + 4, v1 !w
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v5: i64 = phi [b1: v3] [b2: v4]
  v6: i64 = load.4s v5 + 4 !w
  v7: i64 = load.4s v5 + 0 !w
  v8: i64 = sub v7, v6
  ret v8
}
func @written sysv (int, int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = oaddr o0 + 0
  v4: i64 = oaddr o1 + 0
  store.8 v3 + 0, v1 !w
  store.8 v4 + 0, v2 !w
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v5: i64 = phi [b1: v3] [b2: v4]
  store.8 v3 + 0, v2 !w
  v6: i64 = load.8 v5 + 0 !w
  ret v6
}
func @given sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v1 !w
  v3: i64 = call @callee sysv (v2) -> int
  v4: i64 = load.8 v2 + 8 !w
  ret v4
}
func @indexed sysv (int, int) -> (int) {
  obj o0 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v1 !w
  v3: i64 = const 1
  v4: i64 = and v0, v3
  v5: i64 = load.8 v2 + v4*8 + 0 !w
  ret v5
}
func @union sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: f32 = load.4 v0 + 0 !w
  store.4 v2 + 0, v3 !w
  v4: i64 = load.4 v2 + 0 !w
  v5: f32 = load.4 v2 + 0 !w
  v6: f32 = fadd v5, v3
  v7: i64 = bitcast v6
  v8: i64 = add v7, v4
  ret v8
}
func @straddle sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v1 !w
  v3: i64 = load.8 v2 + 4 !w
  ret v3
}
func @constants sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = const 4575657222473777152
  store.8 v2 + 0, v3 !w
  v4: i64 = const 0
  store.8 v2 + 8, v4 !w
  v5: f32 = load.4 v0 + 0 !w
  v6: f32 = load.4 v2 + 0 !w
  v7: f32 = load.4 v2 + 4 !w
  v8: f32 = load.4 v2 + 12 !w
  v9: f32 = fadd v5, v6
  v10: f32 = fadd v9, v7
  v11: f32 = fmul v10, v8
  store.4 v2 + 8, v11 !w
  v12: f32 = load.4 v2 + 8 !w
  v13: i64 = bitcast v12
  ret v13
}
func @value sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  v3: f32 = load.4 v2 + 0 !w
  v4: f32 = load.4 v2 + 4 !w
  v5: f32 = fadd v3, v4
  v6: i64 = bitcast v5
  ret v6
}
func @blank sysv (int, int) -> (int) {
  obj o0 16 align 16 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: v128 = vconst 0x700000003 0x9
  store.16 v2 + 0, v3 !w
  v4: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v4] [b1: v11]
  v6: i64 = load.4 v2 + 4 !w
  v7: i64 = add v6, v0
  store.4 v2 + 4, v7 !w
  v8: i64 = load.4 v2 + 8 !w
  v9: i64 = add v8, v7
  store.4 v2 + 8, v9 !w
  v10: i64 = const 1
  v11: i64 = add v5, v10
  v12: i64 = const 5
  v13: i64 = icmp.ult v11, v12
  brif v13, b1, b2
b2:
  v14: i64 = load.4 v2 + 0 !w
  v15: i64 = load.4 v2 + 8 !w
  v16: i64 = load.4 v2 + 12 !w
  v17: i64 = add v14, v15
  v18: i64 = add v17, v16
  ret v18
}
func @filled sysv (int, int) -> (int) {
  obj o0 16 align 16 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: v128 = vconst 0x700000003 0x9
  store.16 v2 + 0, v3 !w
  brif v1, b1, b2
b1:
  v4: v128 = load.16 v0 + 0 !w
  store.16 v2 + 0, v4 !w
  br b2
b2:
  v5: v128 = load.16 v2 + 0 !w
  store.16 v0 + 16, v5 !w
  v6: i64 = load.4 v2 + 4 !w
  ret v6
}

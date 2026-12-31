func @end sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 1
  brif v1, b1, b2
b1:
  v4: i64 = load.8 v0 + 0 !w
  store.8 v0 + 8, v4 !w
  store.8 v2 + 0, v3 !w
  store.8 v2 + 8, v0 !w
  store.8 v2 + 16, v1 !w
  br b3
b2:
  store.8 v0 + 8, v2 !w
  v5: i64 = const 1
  store.8 v2 + 0, v5 !w
  store.8 v2 + 8, v0 !w
  store.8 v2 + 16, v0 !w
  br b3
b3:
  v6: i64 = load.8 v2 + 16 !w
  ret v6
}
func @operands sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 5
  brif v1, b1, b2
b1:
  v4: i64 = load.8 v0 + 0 !w
  v5: i64 = xor v4, v2
  v6: i64 = mul v5, v3
  v7: i64 = shl v5, v3
  br b3
b2:
  v8: i64 = load.8 v0 + 8 !w
  v9: i64 = const 5
  v10: i64 = xor v8, v2
  v11: i64 = mul v10, v9
  v12: i64 = shl v10, v9
  br b3
b3:
  v13: i64 = phi [b1: v6] [b2: v11]
  v14: i64 = phi [b1: v7] [b2: v12]
  v15: i64 = xor v13, v14
  ret v15
}
func @three sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 5
  v4: i64 = const 0
  switch v1, b4 [b1, b2, b3]
b1:
  store.8 v0 + 0, v2 !w
  store.8 v0 + 8, v2 !w
  store.8 v0 + 16, v3 !w
  store.8 v0 + 24, v2 !w
  br b4
b2:
  store.8 v0 + 40, v4 !w
  store.8 v0 + 8, v2 !w
  store.8 v0 + 16, v3 !w
  store.8 v0 + 24, v2 !w
  br b4
b3:
  store.8 v0 + 48, v4 !w
  store.8 v0 + 8, v2 !w
  store.8 v0 + 16, v3 !w
  store.8 v0 + 24, v4 !w
  br b4
b4:
  v5: i64 = phi [b0: v4] [b1: v3] [b2: v3] [b3: v1]
  v6: i64 = load.8 v0 + 8 !w
  v7: i64 = add v5, v6
  ret v7
}
func @calls sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 3
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v2 !w
  v4: i64 = call @some sysv (v0, v2, v3) -> int
  br b3
b2:
  store.8 v0 + 8, v2 !w
  v5: i64 = call @some sysv (v0, v1, v3) -> int
  br b3
b3:
  v6: i64 = phi [b1: v4] [b2: v5]
  ret v6
}
func @other_calls sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  v4: i64 = call @some sysv (v0, v2) -> int
  br b3
b2:
  v5: i64 = call @other sysv (v0, v2) -> int
  br b3
b3:
  v6: i64 = phi [b1: v4] [b2: v5]
  ret v6
}
func @order sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v2 !w
  v3: i64 = load.8 v0 + 8 !w
  store.8 v2 + 0, v1 !w
  store.8 v0 + 8, v1 !w
  br b3
b2:
  store.8 v0 + 8, v1 !w
  v4: i64 = load.8 v0 + 16 !w
  store.8 v2 + 0, v1 !w
  store.8 v0 + 0, v2 !w
  br b3
b3:
  v5: i64 = phi [b1: v3] [b2: v4]
  ret v5
}
func @read_above sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  v3: i64 = mul v2, v0
  v4: i64 = xor v3, v1
  store.8 v0 + 0, v3 !w
  store.8 v2 + 0, v4 !w
  br b3
b2:
  v5: i64 = mul v2, v0
  v6: i64 = xor v5, v1
  store.8 v0 + 8, v5 !w
  store.8 v2 + 0, v6 !w
  br b3
b3:
  ret v2
}
func @frames sysv (int, int, int) -> (int) {
  obj o0 32 align 8 words 0
  obj o1 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = oaddr o0 + 0
  v5: i64 = oaddr o1 + 0
  store.8 v4 + 8, v3 !w
  store.8 v5 + 8, v3 !w
  brif v1, b1, b2
b1:
  store.8 v4 + 0, v1 !w
  store.8 v4 + 8, v2 !w
  store.8 v4 + 16, v0 !w
  br b3
b2:
  store.8 v5 + 0, v1 !w
  store.8 v5 + 8, v2 !w
  store.8 v5 + 16, v0 !w
  br b3
b3:
  v6: i64 = and v0, v1
  v7: i64 = load.8 v4 + v6*8 + 8 !w
  v8: i64 = load.8 v5 + v6*8 + 8 !w
  v9: i64 = xor v7, v8
  ret v9
}
func @into_a_loop sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = const 1
  v5: i64 = const 5
  store.8 v0 + 0, v1 !w
  store.8 v0 + 8, v2 !w
  store.8 v0 + 16, v1 !w
  store.8 v0 + 24, v1 !w
  store.8 v0 + 32, v1 !w
  store.8 v0 + 40, v1 !w
  br b1
b1:
  v6: i64 = phi [b0: v3] [b2: v8]
  v7: i64 = load.8 v0 + v6*8 + 0 !w
  store.8 v2 + v6*8 + 0, v7 !w
  v8: i64 = add v6, v4
  v9: i64 = icmp.ult v8, v5
  brif v9, b2, b3
b2:
  store.8 v0 + 0, v1 !w
  store.8 v0 + 8, v2 !w
  store.8 v0 + 16, v1 !w
  store.8 v0 + 24, v1 !w
  store.8 v0 + 32, v1 !w
  store.8 v0 + 40, v1 !w
  br b1
b3:
  ret v7
}
func @one_only sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  store.8 v0 + 8, v2 !w
  store.8 v0 + 0, v2 !w
  br b3
b2:
  store.8 v0 + 16, v2 !w
  store.8 v0 + 0, v2 !w
  br b3
b3:
  ret v2
}
func @crash sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  brif v2, b3, b4
b2:
  brif v0, b5, b6
b3:
  call @stop sysv (v0) -> none
  trap 1
b4:
  ret v0
b5:
  call @stop sysv (v0) -> none
  trap 1
b6:
  ret v1
}

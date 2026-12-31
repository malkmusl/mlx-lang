; passes rotate,licm
func @pure sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = icmp.lt v3, v1
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v13]
  v6: i64 = phi [b0: v3] [b1: v11]
  v7: i64 = const 3
  v8: i64 = mul v2, v7
  v9: i64 = sext32 v8
  v10: i64 = load.4s v0 + v5*4 + 0 !w
  v14: i64 = mul v10, v9
  v11: i64 = add v6, v14
  v12: i64 = const 1
  v13: i64 = add v5, v12
  v15: i64 = icmp.lt v13, v1
  brif v15, b1, b2
b2:
  v16: i64 = phi [b0.1: v3] [b1.1: v11]
  ret v16
}
func @load sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = icmp.lt v3, v1
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v10]
  v6: i64 = phi [b0: v3] [b1: v8]
  v7: i64 = load.8 v2 + 16 !w
  v8: i64 = add v6, v7
  v9: i64 = const 1
  v10: i64 = add v5, v9
  v11: i64 = icmp.lt v10, v1
  brif v11, b1, b2
b2:
  v12: i64 = phi [b0.1: v3] [b1.1: v8]
  ret v12
}
func @written sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = icmp.lt v3, v1
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v10]
  v6: i64 = phi [b0: v3] [b1: v8]
  v7: i64 = load.8 v2 + 16 !w
  v8: i64 = add v6, v7
  store.8 v0 + v5*8 + 0, v8 !w
  v9: i64 = const 1
  v10: i64 = add v5, v9
  v11: i64 = icmp.lt v10, v1
  brif v11, b1, b2
b2:
  v12: i64 = phi [b0.1: v3] [b1.1: v8]
  ret v12
}
func @guarded sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v3] [b3: v10]
  v6: i64 = phi [b0: v3] [b3: v13]
  v4: i64 = icmp.lt v5, v1
  brif v4, b2, b4
b2:
  v7: i64 = load.8 v2 + 16 !w
  v8: i64 = add v6, v7
  v14: i64 = sdiv v0, v1
  br b3
b3:
  v13: i64 = add v8, v14
  v9: i64 = const 1
  v10: i64 = add v5, v9
  br b1
b4:
  ret v6
}
func @divide sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v3] [b1: v10]
  v6: i64 = phi [b0: v3] [b1: v8]
  v7: i64 = sdiv v0, v2
  v8: i64 = add v6, v7
  v9: i64 = const 1
  v10: i64 = add v5, v9
  v11: i64 = icmp.lt v10, v1
  brif v11, b1, b2
b2:
  ret v8
}
func @nested sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  br b1
b1:
  v4: i64 = phi [b0: v3] [b3: v15]
  v5: i64 = phi [b0: v3] [b3: v12]
  br b2
b2:
  v6: i64 = phi [b1: v3] [b2: v13]
  v7: i64 = phi [b1: v5] [b2: v12]
  v8: i64 = mul v1, v2
  v9: i64 = add v8, v4
  v10: i64 = shl v9, v6
  v12: i64 = add v7, v10
  v11: i64 = const 1
  v13: i64 = add v6, v11
  v14: i64 = icmp.lt v13, v0
  brif v14, b2, b3
b3:
  v15: i64 = add v4, v11
  v16: i64 = icmp.lt v15, v0
  brif v16, b1, b4
b4:
  ret v12
}
func @frame sysv (int, int, int) -> (int) {
  obj o0 16 align 8 words 0 escapes
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v20: i64 = oaddr o0 + 0
  store.8 v20 + 8, v2 !w
  call @keep sysv (v20) -> none
  br b1
b1:
  v5: i64 = phi [b0: v3] [b3: v10]
  v6: i64 = phi [b0: v3] [b3: v8]
  v4: i64 = icmp.lt v5, v1
  brif v4, b2, b4
b2:
  v7: i64 = load.8 v20 + 8 !w
  v17: i64 = load.8 v0 + 8 !w
  v18: i64 = add v7, v17
  v8: i64 = add v6, v18
  br b3
b3:
  v9: i64 = const 1
  v10: i64 = add v5, v9
  br b1
b4:
  ret v6
}
func @branchy sysv (int, int, int) -> (int) {
  obj o0 16 align 8 words 0 escapes
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v20: i64 = oaddr o0 + 0
  store.8 v20 + 8, v2 !w
  call @keep sysv (v20) -> none
  br b1
b1:
  v5: i64 = phi [b0: v3] [b3: v10]
  v6: i64 = phi [b0: v3] [b3: v19]
  v15: i64 = load.8 v0 + v5*8 + 0 !w
  brif v15, b2, b3
b2:
  v7: i64 = load.8 v20 + 8 !w
  v17: i64 = load.8 v2 + 8 !w
  v18: i64 = add v7, v17
  v8: i64 = add v6, v18
  br b3
b3:
  v19: i64 = phi [b1.1: v6] [b2: v8]
  v9: i64 = const 1
  v10: i64 = add v5, v9
  v4: i64 = icmp.lt v10, v1
  brif v4, b1, b4
b4:
  ret v19
}
func @calls sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v3] [b1: v10]
  v6: i64 = phi [b0: v3] [b1: v8]
  v12: i64 = add v2, v1
  v13: i64 = call @check sysv (v12) -> int
  v7: i64 = load.8 v2 + 16 !w
  v14: i64 = sdiv v0, v1
  v15: i64 = add v7, v14
  v8: i64 = add v6, v15
  v9: i64 = const 1
  v10: i64 = add v5, v9
  v11: i64 = icmp.lt v10, v13
  brif v11, b1, b2
b2:
  ret v8
}
func @two_entries sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = const 5
  v5: i64 = icmp.ult v1, v4
  brif v5, b1, b2
b1:
  v6: i64 = add v1, v4
  br b3
b2:
  v7: i64 = and v1, v4
  br b3
b3:
  v8: i64 = phi [b1: v6] [b2: v7] [b3: v8]
  v9: i64 = phi [b1: v3] [b2: v4] [b3: v14]
  v10: i64 = phi [b1: v3] [b2: v3] [b3: v13]
  v11: i64 = mul v8, v2
  v12: i64 = xor v11, v9
  v13: i64 = add v10, v12
  v15: i64 = const 1
  v14: i64 = add v9, v15
  v16: i64 = icmp.ult v14, v8
  brif v16, b3, b4
b4:
  ret v13
}
func @changes_inside sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = const 5
  v5: i64 = icmp.ult v1, v4
  brif v5, b1, b2
b1:
  v6: i64 = add v1, v4
  br b3
b2:
  v7: i64 = and v1, v4
  br b3
b3:
  v8: i64 = phi [b1: v6] [b2: v7] [b3: v8] [b5: v4]
  v9: i64 = phi [b1: v3] [b2: v4] [b3: v14] [b5: v14]
  v10: i64 = phi [b1: v3] [b2: v3] [b3: v13] [b5: v13]
  v11: i64 = mul v8, v2
  v12: i64 = xor v11, v9
  v13: i64 = add v10, v12
  v15: i64 = const 1
  v14: i64 = add v9, v15
  v16: i64 = icmp.ult v14, v8
  brif v16, b3, b4
b4:
  v17: i64 = icmp.eq v9, v3
  brif v17, b5, b6
b5:
  br b3
b6:
  ret v13
}

; passes unroll
func @four sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v9]
  v4: i64 = phi [b0: v1] [b1: v7]
  v5: i64 = load.4s v0 + v3*4 + 0 !w
  v6: i64 = mul v5, v4
  v7: i64 = add v6, v3
  v8: i64 = const 1
  v10: i64 = add v3, v8
  v9: i64 = sext32 v10
  v11: i64 = const 4
  v12: i64 = icmp.lt v9, v11
  brif v12, b1, b2
b2:
  v13: i64 = add v7, v9
  ret v13
}
func @once sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = icmp.lt v5, v2
  brif v6, b1, b2
b2:
  ret v5
}
func @diamond sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v10]
  v4: i64 = phi [b0: v0] [b4: v9]
  v5: i64 = and v4, v3
  brif v5, b2, b3
b2:
  v6: i64 = add v4, v1
  br b4
b3:
  v7: i64 = sub v4, v3
  call @seen sysv (v7) -> none
  br b4
b4:
  v9: i64 = phi [b2: v6] [b3: v7]
  v8: i64 = const 1
  v10: i64 = sub v3, v8
  v11: i64 = const 0
  v12: i64 = icmp.ne v10, v11
  brif v12, b1, b5
b5:
  ret v9
}
func @many sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = const 17
  v7: i64 = icmp.lt v5, v6
  brif v7, b1, b2
b2:
  ret v5
}
func @unknown sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v7: i64 = icmp.lt v5, v0
  brif v7, b1, b2
b2:
  ret v5
}
func @leaves sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b3: v5]
  v8: i64 = load.8 v0 + v3*8 + 0 !w
  brif v8, b3, b2
b2:
  ret v3
b3:
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = const 3
  v7: i64 = icmp.lt v5, v6
  brif v7, b1, b4
b4:
  ret v5
}
func @counted sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 2
  v5: i64 = const 8
  v30: i64 = const 5
  v31: i64 = const 7
  br b1
b1:
  v6: i64 = phi [b0: v2] [b1: v20]
  v7: i64 = shl v6, v4
  v8: i64 = add v0, v7
  v9: i64 = add v1, v7
  v32: i64 = add v7, v5
  v33: i64 = xor v32, v3
  v34: i64 = and v33, v5
  v35: i64 = add v34, v3
  v10: i64 = load.4s v8 + 0 !w
  v11: i64 = load.4s v9 + 0 !w
  v12: i64 = add v10, v11
  v13: i64 = xor v12, v30
  v14: i64 = add v13, v31
  v15: i64 = xor v14, v35
  store.4 v8 + 0, v15 !w
  v20: i64 = add v6, v3
  v21: i64 = icmp.ult v20, v5
  brif v21, b1, b2
b2:
  ret
}
func @busy sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 2
  v5: i64 = const 16
  v30: i64 = const 5
  br b1
b1:
  v6: i64 = phi [b0: v2] [b1: v20]
  v7: i64 = shl v6, v4
  v8: i64 = add v0, v7
  v9: i64 = add v1, v7
  v10: i64 = load.4s v8 + 0 !w
  v11: i64 = load.4s v9 + 0 !w
  v12: i64 = add v10, v11
  v13: i64 = xor v12, v30
  store.4 v8 + 0, v13 !w
  v20: i64 = add v6, v3
  v21: i64 = icmp.ult v20, v5
  brif v21, b1, b2
b2:
  ret
}
func @sums sysv (int, float) -> (float) {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 2
  v5: i64 = const 16
  br b1
b1:
  v6: i64 = phi [b0: v2] [b1: v20]
  v7: f32 = phi [b0: v1] [b1: v10]
  v8: i64 = shl v6, v4
  v9: i64 = add v0, v8
  v11: f32 = load.4 v9 + 0 !w
  v10: f32 = fmul v7, v11
  v20: i64 = add v6, v3
  v21: i64 = icmp.ult v20, v5
  brif v21, b1, b2
b2:
  ret v10
}
func @longsums sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 2
  v5: i64 = const 16
  br b1
b1:
  v6: i64 = phi [b0: v2] [b1: v20]
  v7: i64 = phi [b0: v1] [b1: v14]
  v8: i64 = shl v6, v4
  v9: i64 = add v0, v8
  v11: i64 = load.4s v9 + 0 !w
  v12: i64 = mul v7, v11
  v13: i64 = xor v12, v1
  v14: i64 = add v13, v11
  v20: i64 = add v6, v3
  v21: i64 = icmp.ult v20, v5
  brif v21, b1, b2
b2:
  ret v14
}

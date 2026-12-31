func @fold sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 6
  v3: i64 = const 7
  v4: i64 = mul v2, v3
  v5: i64 = add v0, v4
  v6: i64 = const -42
  v7: i64 = add v5, v6
  ret v7
}
func @divs sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = sdiv v0, v2
  v4: i64 = udiv v0, v2
  v5: i64 = srem v0, v2
  v6: i64 = urem v0, v2
  v7: i64 = const 0
  v8: i64 = sdiv v0, v7
  v9: i64 = const -1
  v10: i64 = sdiv v0, v9
  v11: i64 = const 7
  v12: i64 = sdiv v0, v11
  v13: i64 = add v3, v4
  v14: i64 = add v13, v5
  v15: i64 = add v14, v6
  v16: i64 = add v15, v8
  v17: i64 = add v16, v10
  v18: i64 = add v17, v12
  ret v18
}
func @ext sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v0
  v3: i64 = sext32 v2
  v4: i64 = zext8 v1
  v5: i64 = sext32 v4
  v6: i64 = icmp.lt v3, v5
  v7: i64 = zext8 v6
  v8: i64 = const 0
  v9: i64 = icmp.ne v7, v8
  v10: i64 = sext8 v2
  v11: i64 = add v9, v10
  ret v11
}
func @branch sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = icmp.eq v0, v2
  brif v3, b1, b2
b1:
  ret v1
b2:
  ret v0
}
func @shifts sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = shl v0, v2
  v4: i64 = sar v3, v2
  v5: i64 = shr v3, v2
  v6: i64 = const 64
  v7: i64 = shl v0, v6
  v8: i64 = add v4, v5
  v9: i64 = add v8, v7
  ret v9
}

; passes rotate
func @while sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b2: v7]
  v4: i64 = phi [b0: v2] [b2: v9]
  v5: i64 = icmp.lt v3, v0
  brif v5, b2, b3
b2:
  v6: i64 = mul v3, v1
  v7: i64 = add v3, v6
  v8: i64 = const 1
  v9: i64 = add v4, v8
  br b1
b3:
  v10: i64 = add v3, v4
  ret v10
}
func @swap sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v0] [b2: v4]
  v4: i64 = phi [b0: v1] [b2: v3]
  v5: i64 = phi [b0: v2] [b2: v8]
  v6: i64 = const 5
  v7: i64 = icmp.lt v5, v6
  brif v7, b2, b3
b2:
  v9: i64 = const 1
  v8: i64 = add v5, v9
  br b1
b3:
  v10: i64 = shl v3, v6
  v11: i64 = add v10, v4
  ret v11
}
func @breaks sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v9]
  v4: i64 = load.8 v0 + v3*8 + 0 !w
  v5: i64 = icmp.ne v4, v2
  brif v5, b2, b5
b2:
  v6: i64 = icmp.eq v4, v1
  brif v6, b3, b4
b3:
  br b5
b4:
  v8: i64 = const 1
  v9: i64 = add v3, v8
  br b1
b5:
  v10: i64 = phi [b1.1: v2] [b3: v4]
  v11: i64 = add v10, v3
  v12: i64 = add v11, v4
  ret v12
}
func @stays sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = icmp.lt v5, v0
  brif v6, b1, b2
b2:
  ret v5
}
func @called sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b2: v7]
  v4: i64 = call @next sysv (v3) -> int
  v5: i64 = icmp.lt v4, v0
  brif v5, b2, b3
b2:
  v6: i64 = const 1
  v7: i64 = add v3, v6
  br b1
b3:
  ret v3
}

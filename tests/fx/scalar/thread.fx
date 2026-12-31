func @thread sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v0
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v2]
  brif v4, b4, b5
b4:
  ret v0
b5:
  ret v1
}
func @thread_value sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v0
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v2]
  brif v4, b4, b5
b4:
  v5: i64 = add v4, v0
  ret v5
b5:
  ret v1
}
func @thread_chain sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v2]
  v5: i64 = phi [b1: v0] [b2: v1]
  brif v1, b4, b5
b4:
  br b6
b5:
  br b6
b6:
  v6: i64 = phi [b4: v4] [b5: v2]
  v7: i64 = phi [b4: v5] [b5: v0]
  brif v6, b7, b8
b7:
  ret v7
b8:
  v8: i64 = add v7, v3
  ret v8
}
func @thread_switch sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 7
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v1]
  v5: i64 = icmp.eq v4, v3
  brif v5, b4, b5
b4:
  ret v0
b5:
  ret v1
}
func @thread_loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  br b1
b1:
  v4: i64 = phi [b0: v3] [b2: v2]
  v5: i64 = phi [b0: v0] [b2: v6]
  brif v4, b2, b3
b2:
  v6: i64 = add v5, v1
  br b1
b3:
  ret v5
}
func @refs sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 10
  brif v0, b1, b2
b1:
  v4: i64 = add v1, v2
  br b2
b2:
  v5: i64 = phi [b0.1: v1] [b1: v4]
  brif v0, b3, b4
b3:
  v6: i64 = sub v5, v2
  br b4
b4:
  v7: i64 = phi [b2.1: v5] [b3: v6]
  v8: i64 = icmp.lt v7, v3
  brif v8, b5, b6
b5:
  v9: i64 = add v7, v1
  br b6
b6:
  v10: i64 = phi [b4.1: v7] [b5: v9]
  v11: i64 = const 20
  v12: i64 = icmp.gt v7, v11
  brif v12, b7, b8
b7:
  ret v10
b8:
  ret v0
}
func @header sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  brif v0, b1, b4
b1:
  v3: i64 = phi [b0: v0] [b3: v5]
  v4: i64 = phi [b0: v1] [b3: v6]
  brif v3, b2, b3
b2:
  v7: i64 = add v4, v2
  br b3
b3:
  v6: i64 = phi [b1.1: v4] [b2: v7]
  v5: i64 = shr v3, v2
  brif v5, b1, b4
b4:
  v8: i64 = phi [b0.1: v1] [b3.1: v6]
  ret v8
}
func @large sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = icmp.lt v0, v1
  brif v4, b1, b2
b1:
  br b2
b2:
  v5: i64 = phi [b0.1: v1] [b1: v0]
  v6: i64 = mul v5, v0
  v7: i64 = add v6, v1
  v8: i64 = xor v7, v0
  v9: i64 = mul v8, v7
  v10: i64 = sub v9, v1
  brif v4, b3, b4
b3:
  ret v10
b4:
  ret v5
}
func @other sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 10
  v3: i64 = icmp.lt v0, v2
  brif v3, b1, b2
b1:
  br b2
b2:
  v4: i64 = const 5
  v5: i64 = icmp.lt v0, v4
  brif v5, b3, b4
b3:
  ret v0
b4:
  ret v1
}
func @across sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v3: i64 = phi [b1: v1] [b2: v2]
  v4: i64 = mul v3, v1
  brif v0, b4, b5
b4:
  br b6
b5:
  br b6
b6:
  v5: i64 = phi [b4: v4] [b5: v0]
  v6: i64 = xor v3, v2
  brif v0, b7, b8
b7:
  br b9
b8:
  br b9
b9:
  v7: i64 = phi [b7: v6] [b8: v5]
  v8: i64 = add v3, v4
  v9: i64 = sub v5, v6
  v10: i64 = mul v8, v9
  v11: i64 = add v7, v10
  ret v11
}

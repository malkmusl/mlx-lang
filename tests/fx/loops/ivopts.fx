; passes ivopts,dce
func @sum sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v1
  v3: i64 = const 0
  v4: i64 = icmp.gt v2, v3
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v12]
  v6: i64 = phi [b0: v3] [b1: v10]
  v7: i64 = const 24
  v8: i64 = mul v5, v7
  v9: i64 = add v0, v8
  v10: i64 = add v6, v9
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v12: i64 = sext32 v13
  v14: i64 = icmp.lt v12, v2
  brif v14, b1, b2
b2:
  v15: i64 = phi [b0.1: v3] [b1.1: v10]
  ret v15
}
func @keeps sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v0
  v3: i64 = const 0
  v4: i64 = icmp.gt v2, v3
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v12]
  v6: i64 = phi [b0: v3] [b1: v10]
  v8: i64 = mul v5, v1
  v9: i64 = add v8, v5
  v10: i64 = add v6, v9
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v12: i64 = sext32 v13
  v14: i64 = icmp.lt v12, v2
  brif v14, b1, b2
b2:
  v15: i64 = phi [b0.1: v3] [b1.1: v10]
  ret v15
}
func @wraps sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v3: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v3] [b1: v12]
  v6: i64 = phi [b0: v3] [b1: v10]
  v10: i64 = add v6, v5
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v12: i64 = sext32 v13
  v14: i64 = icmp.ne v12, v0
  brif v14, b1, b2
b2:
  ret v10
}
func @wide sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v3: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v3] [b1: v12]
  v6: i64 = phi [b0: v3] [b1: v10]
  v10: i64 = add v6, v5
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v12: i64 = sext32 v13
  v14: i64 = icmp.lt v12, v0
  brif v14, b1, b2
b2:
  ret v10
}
func @inner sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v3: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v3] [b1: v13]
  v6: i64 = phi [b0: v3] [b1: v10]
  v8: i64 = mul v6, v1
  v10: i64 = add v8, v5
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v14: i64 = const 9
  v15: i64 = icmp.lt v13, v14
  brif v15, b1, b2
b2:
  ret v10
}
func @cint sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v1
  v3: i64 = const 0
  v4: i64 = sext32 v3
  v5: i64 = const 1
  v6: i64 = sext32 v5
  v7: i64 = const 3
  v8: i64 = sext32 v7
  v9: i64 = icmp.lt v4, v2
  brif v9, b1, b2
b1:
  v10: i64 = phi [b0: v4] [b1: v17]
  v11: i64 = phi [b0: v4] [b1: v15]
  v12: i64 = mul v10, v8
  v13: i64 = sext32 v12
  v14: i64 = add v11, v13
  v15: i64 = sext32 v14
  v16: i64 = add v10, v6
  v17: i64 = sext32 v16
  v18: i64 = icmp.lt v17, v2
  brif v18, b1, b2
b2:
  v19: i64 = phi [b0.1: v4] [b1.1: v15]
  ret v19
}
func @shifted sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v1
  v3: i64 = const 0
  v4: i64 = icmp.gt v2, v3
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v12]
  v6: i64 = phi [b0: v3] [b1: v10]
  v7: i64 = const 5
  v8: i64 = shl v5, v7
  v9: i64 = xor v0, v8
  v10: i64 = add v6, v9
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v12: i64 = sext32 v13
  v14: i64 = icmp.lt v12, v2
  brif v14, b1, b2
b2:
  v15: i64 = phi [b0.1: v3] [b1.1: v10]
  ret v15
}
func @shift_stays sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v1
  v3: i64 = const 0
  v4: i64 = icmp.gt v2, v3
  brif v4, b1, b2
b1:
  v5: i64 = phi [b0: v3] [b1: v12]
  v6: i64 = phi [b0: v3] [b1: v10]
  v7: i64 = const 3
  v8: i64 = shl v5, v7
  v16: i64 = shl v7, v5
  v17: i64 = xor v8, v16
  v9: i64 = xor v0, v17
  v10: i64 = add v6, v9
  v11: i64 = const 1
  v13: i64 = add v5, v11
  v12: i64 = sext32 v13
  v14: i64 = icmp.lt v12, v2
  brif v14, b1, b2
b2:
  v15: i64 = phi [b0.1: v3] [b1.1: v10]
  ret v15
}

func @consts sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 4
  v3: i64 = const 4
  v4: i64 = icmp.eq v2, v3
  brif v4, b1, b2
b1:
  v5: i64 = const 1
  br b3
b2:
  v6: i64 = const 2
  br b3
b3:
  v7: i64 = phi [b1: v5] [b2: v6]
  v8: i64 = add v7, v0
  ret v8
}
func @ranges sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.1 v0 + 0 !w
  v3: i64 = const 300
  v4: i64 = icmp.lt v2, v3
  v5: i64 = sext32 v2
  v6: i64 = const 1
  v7: i64 = add v2, v6
  v8: i64 = sdiv v1, v7
  v9: i64 = add v4, v5
  v10: i64 = add v9, v8
  ret v10
}
func @below sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = icmp.gt v0, v2
  brif v3, b1, b4
b1:
  v4: i64 = const 2
  v5: i64 = icmp.gt v0, v4
  brif v5, b2, b4
b2:
  v6: i64 = icmp.lt v1, v0
  brif v6, b3, b4
b3:
  v7: i64 = icmp.ge v1, v0
  v8: i64 = sdiv v1, v0
  v9: i64 = add v7, v8
  brif v3, b5, b4
b5:
  ret v9
b4:
  ret v1
}
func @notbelow sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = icmp.gt v0, v2
  brif v3, b1, b2
b1:
  br b2
b2:
  v4: i64 = const 2
  v5: i64 = icmp.gt v0, v4
  v6: i64 = icmp.ult v0, v2
  v7: i64 = add v5, v6
  ret v7
}
func @count_bottom sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = sext32 v1
  br b1
b1:
  v5: i64 = phi [b0: v2] [b2: v7]
  v6: i64 = add v5, v3
  v7: i64 = sext32 v6
  v8: i64 = icmp.lt v7, v4
  brif v8, b2, b3
b2:
  br b1
b3:
  ret v7
}
func @count_top sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = sext32 v1
  br b1
b1:
  v5: i64 = phi [b0: v2] [b2: v7]
  v8: i64 = icmp.lt v5, v4
  brif v8, b2, b3
b2:
  v6: i64 = add v5, v3
  v7: i64 = sext32 v6
  br b1
b3:
  ret v5
}
func @count_const sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 100
  br b1
b1:
  v5: i64 = phi [b0: v2] [b2: v7]
  v9: i64 = phi [b0: v0] [b2: v10]
  v6: i64 = add v5, v3
  v7: i64 = sext32 v6
  v10: i64 = add v9, v5
  v8: i64 = icmp.lt v7, v4
  brif v8, b2, b3
b2:
  br b1
b3:
  v11: i64 = zext8 v5
  v12: i64 = add v10, v11
  ret v12
}
func @count_wraps sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = sext32 v1
  br b1
b1:
  v5: i64 = phi [b0: v2] [b2: v7]
  v6: i64 = add v5, v4
  v7: i64 = sext32 v6
  v8: i64 = icmp.ne v7, v0
  brif v8, b2, b3
b2:
  br b1
b3:
  ret v7
}
func @count_le sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = sext32 v1
  br b1
b1:
  v5: i64 = phi [b0: v2] [b2: v7]
  v6: i64 = add v5, v3
  v7: i64 = sext32 v6
  v8: i64 = icmp.le v7, v4
  brif v8, b2, b3
b2:
  br b1
b3:
  ret v7
}
func @count_edge sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = sext32 v1
  br b1
b1:
  v5: i64 = phi [b0: v2] [b1: v7]
  v6: i64 = add v5, v3
  v7: i64 = sext32 v6
  v8: i64 = icmp.lt v7, v4
  brif v8, b1, b2
b2:
  ret v7
}
func @count_down sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const -3
  v4: i64 = sext32 v1
  br b1
b1:
  v5: i64 = phi [b0: v4] [b1: v7]
  v6: i64 = add v5, v3
  v7: i64 = sext32 v6
  v8: i64 = icmp.gt v7, v2
  brif v8, b1, b2
b2:
  ret v7
}
func @unsigned sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 10
  v5: i64 = const 100
  br b1
b1:
  v6: i64 = phi [b0: v2] [b1: v11]
  v7: i64 = phi [b0: v2] [b1: v10]
  v8: i64 = srem v6, v4
  v9: i64 = sdiv v6, v4
  v12: i64 = mul v7, v8
  v10: i64 = add v12, v9
  v11: i64 = add v6, v3
  v13: i64 = icmp.lt v11, v5
  brif v13, b1, b2
b2:
  ret v10
}
func @negative sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext8 v0
  v3: i64 = const 10
  v4: i64 = srem v2, v3
  v5: i64 = zext8 v1
  v6: i64 = const -10
  v7: i64 = sdiv v5, v6
  v8: i64 = add v4, v7
  ret v8
}
func @short_division sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 7
  v4: i64 = const 1
  v5: i64 = const 50000
  v6: i64 = zext16 v1
  v7: i64 = or v6, v4
  br b1
b1:
  v8: i64 = phi [b0: v2] [b1: v13]
  v9: i64 = phi [b0: v2] [b1: v12]
  v10: i64 = mul v8, v3
  v11: i64 = urem v10, v7
  v12: i64 = xor v9, v11
  v13: i64 = add v8, v4
  v14: i64 = icmp.lt v13, v5
  brif v14, b1, b2
b2:
  ret v12
}
func @long_division sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = const 7
  v4: i64 = mul v2, v3
  v5: i64 = zext16 v1
  v6: i64 = const 1
  v7: i64 = or v5, v6
  v8: i64 = udiv v4, v7
  ret v8
}
func @counter_below sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 0
  v2: i64 = const 1
  v3: i64 = const 3
  v4: i64 = const 64
  br b1
b1:
  v5: i64 = phi [b0: v1] [b1: v9]
  v6: i64 = phi [b0: v1] [b1: v8]
  v10: i64 = zext32 v5
  v7: i64 = urem v10, v3
  v8: i64 = add v6, v7
  store.8 v0 + v5*8 + 0, v7 !w
  v9: i64 = add v5, v2
  v11: i64 = icmp.ult v9, v4
  brif v11, b1, b2
b2:
  ret v8
}
func @checked_ranges mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v0
  v3: i64 = zext32 v1
  v4: i64 = addt v2, v3
  v5: i64 = mult v2, v3
  v6: i64 = sext32 v0
  v7: i64 = addt.4 v6, v3
  v8: i64 = subt.4 v6, v3
  v9: i64 = xor v4, v5
  v10: i64 = xor v7, v8
  v11: i64 = xor v9, v10
  v12: i64 = subt v2, v3
  v13: i64 = addt v0, v3
  v14: i64 = addt.4 v0, v3
  v15: i64 = mult v4, v3
  v16: i64 = xor v12, v13
  v17: i64 = xor v14, v15
  v18: i64 = xor v16, v17
  v19: i64 = xor v11, v18
  ret v19
}
func @checked_below mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = icmp.ult v0, v1
  brif v3, b1, b2
b1:
  v4: i64 = addt v0, v2
  v5: i64 = subt v1, v2
  v6: i64 = subt v1, v0
  v7: i64 = xor v4, v5
  v8: i64 = xor v7, v6
  ret v8
b2:
  v9: i64 = subt v0, v1
  ret v9
}
func @checked_below_not mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 2
  v4: i64 = icmp.ult v0, v1
  brif v4, b1, b2
b1:
  v5: i64 = addt v0, v3
  v6: i64 = subt v0, v2
  v7: i64 = addt.4 v0, v2
  v8: i64 = xor v5, v6
  v9: i64 = xor v7, v8
  ret v9
b2:
  v10: i64 = addt v0, v2
  v11: i64 = subt v1, v2
  v12: i64 = subt v1, v0
  v13: i64 = xor v10, v11
  v14: i64 = xor v12, v13
  ret v14
}
func @checked_not_zero mlx (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 1
  v2: i64 = const 2
  brif v0, b1, b2
b1:
  v3: i64 = subt v0, v1
  v4: i64 = subt v0, v2
  v5: i64 = xor v3, v4
  ret v5
b2:
  ret v1
}

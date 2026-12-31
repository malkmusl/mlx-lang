; passes switches
func @dense sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = sext32 v0
  v2: i64 = const 4
  v3: i64 = icmp.lt v1, v2
  brif v3, b1, b2
b1:
  v4: i64 = const 0
  v5: i64 = icmp.eq v1, v4
  brif v5, b10, b3
b3:
  v6: i64 = const 1
  v7: i64 = icmp.eq v1, v6
  brif v7, b11, b4
b4:
  v8: i64 = const 2
  v9: i64 = icmp.eq v1, v8
  brif v9, b12, b5
b5:
  v10: i64 = const 3
  v11: i64 = icmp.eq v1, v10
  brif v11, b13, b6
b6:
  br b20
b2:
  v12: i64 = const 4
  v13: i64 = icmp.eq v1, v12
  brif v13, b14, b7
b7:
  v14: i64 = const 5
  v15: i64 = icmp.eq v1, v14
  brif v15, b15, b8
b8:
  v16: i64 = const 7
  v17: i64 = icmp.eq v1, v16
  brif v17, b11, b9
b9:
  br b20
b10:
  v20: i64 = const 11
  ret v20
b11:
  v21: i64 = const 23
  ret v21
b12:
  v22: i64 = const 5
  ret v22
b13:
  v23: i64 = const 99
  ret v23
b14:
  v24: i64 = const 7
  ret v24
b15:
  v25: i64 = const 1
  ret v25
b20:
  v26: i64 = const -1
  ret v26
}
func @bits sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = icmp.eq v0, v2
  brif v3, b4, b1
b1:
  v4: i64 = const 9
  v5: i64 = icmp.eq v0, v4
  brif v5, b4, b2
b2:
  v6: i64 = const 10
  v7: i64 = icmp.eq v0, v6
  brif v7, b4, b3
b3:
  v8: i64 = const 13
  v9: i64 = icmp.eq v0, v8
  brif v9, b4, b5
b4:
  v10: i64 = phi [b0: v1] [b1: v1] [b2: v1] [b3: v1]
  v11: i64 = const 1
  v12: i64 = add v10, v11
  ret v12
b5:
  ret v0
}
func @range sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 48
  v3: i64 = icmp.ge v0, v2
  brif v3, b1, b3
b1:
  v4: i64 = const 57
  v5: i64 = icmp.le v0, v4
  brif v5, b2, b3
b2:
  v6: i64 = sub v0, v2
  ret v6
b3:
  ret v1
}
func @sparse sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v2: i64 = const 1
  v3: i64 = icmp.eq v0, v2
  brif v3, b4, b1
b1:
  v4: i64 = const 100
  v5: i64 = icmp.eq v0, v4
  brif v5, b5, b2
b2:
  v6: i64 = const 10000
  v7: i64 = icmp.eq v0, v6
  brif v7, b6, b3
b3:
  ret v0
b4:
  ret v2
b5:
  v8: i64 = const 2
  ret v8
b6:
  v9: i64 = const 3
  ret v9
}
func @halves sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 5
  v3: i64 = icmp.lt v0, v2
  brif v3, b1, b2
b1:
  v4: i64 = const 2
  v5: i64 = icmp.lt v0, v4
  brif v5, b3, b4
b2:
  ret v1
b3:
  ret v0
b4:
  ret v2
}
func @read sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 48
  v3: i64 = icmp.ge v0, v2
  brif v3, b1, b3
b1:
  v4: i64 = const 57
  v5: i64 = icmp.le v0, v4
  brif v5, b2, b3
b2:
  v6: i64 = sub v0, v4
  ret v6
b3:
  ret v1
}
func @line sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = const 40
  v4: i64 = const 4
  v5: i64 = const 41
  v6: i64 = const 5
  v7: i64 = const 42
  v8: i64 = const 6
  v9: i64 = const 43
  v10: i64 = const 7
  v11: i64 = const 44
  v12: i64 = const -1
  v13: i64 = icmp.eq v0, v2
  brif v13, b30, b11
b11:
  v14: i64 = icmp.eq v0, v4
  brif v14, b31, b12
b12:
  v15: i64 = icmp.eq v0, v6
  brif v15, b32, b13
b13:
  v16: i64 = icmp.eq v0, v8
  brif v16, b33, b14
b14:
  v17: i64 = icmp.eq v0, v10
  brif v17, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  br b1
b1:
  v18: i64 = phi [b30: v3] [b31: v5] [b32: v7] [b33: v9] [b34: v11] [b2: v12]
  v19: i64 = add v18, v1
  ret v19
}
func @line_by_four sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 5
  v5: i64 = const 2
  v6: i64 = const 9
  v7: i64 = const 3
  v8: i64 = const 13
  v9: i64 = const 4
  v10: i64 = const 17
  v11: i64 = icmp.eq v0, v2
  brif v11, b30, b11
b11:
  v12: i64 = icmp.eq v0, v3
  brif v12, b31, b12
b12:
  v13: i64 = icmp.eq v0, v5
  brif v13, b32, b13
b13:
  v14: i64 = icmp.eq v0, v7
  brif v14, b33, b14
b14:
  v15: i64 = icmp.eq v0, v9
  brif v15, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  store.8 v1 + 0, v0 !w
  br b1
b1:
  v16: i64 = phi [b30: v3] [b31: v4] [b32: v6] [b33: v8] [b34: v10] [b2: v2]
  v17: i64 = add v16, v1
  ret v17
}
func @packed sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 10
  v3: i64 = const 3
  v4: i64 = const 11
  v5: i64 = const 1
  v6: i64 = const 12
  v7: i64 = const 0
  v8: i64 = const 13
  v9: i64 = const 15
  v10: i64 = const 14
  v11: i64 = const 2
  v12: i64 = const 7
  v13: i64 = icmp.eq v0, v2
  brif v13, b30, b11
b11:
  v14: i64 = icmp.eq v0, v4
  brif v14, b31, b12
b12:
  v15: i64 = icmp.eq v0, v6
  brif v15, b32, b13
b13:
  v16: i64 = icmp.eq v0, v8
  brif v16, b33, b14
b14:
  v17: i64 = icmp.eq v0, v10
  brif v17, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  br b1
b1:
  v18: i64 = phi [b30: v3] [b31: v5] [b32: v7] [b33: v9] [b34: v11] [b2: v12]
  v19: i64 = add v18, v1
  ret v19
}
func @packed_negative sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const -3
  v4: i64 = const 1
  v5: i64 = const 100
  v6: i64 = const 2
  v7: i64 = const -128
  v8: i64 = const 3
  v9: i64 = const 7
  v10: i64 = const 4
  v11: i64 = icmp.eq v0, v2
  brif v11, b30, b11
b11:
  v12: i64 = icmp.eq v0, v4
  brif v12, b31, b12
b12:
  v13: i64 = icmp.eq v0, v6
  brif v13, b32, b13
b13:
  v14: i64 = icmp.eq v0, v8
  brif v14, b33, b14
b14:
  v15: i64 = icmp.eq v0, v10
  brif v15, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  br b1
b1:
  v16: i64 = phi [b30: v3] [b31: v5] [b32: v7] [b33: v9] [b34: v2] [b2: v4]
  v17: i64 = add v16, v1
  ret v17
}
func @packed_default_among sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 3
  v4: i64 = const 1
  v5: i64 = const 4
  v6: i64 = const 6
  v7: i64 = const 5
  v8: i64 = const 2
  v9: i64 = icmp.eq v0, v2
  brif v9, b30, b11
b11:
  v10: i64 = icmp.eq v0, v4
  brif v10, b31, b12
b12:
  v11: i64 = icmp.eq v0, v3
  brif v11, b32, b13
b13:
  v12: i64 = icmp.eq v0, v5
  brif v12, b33, b14
b14:
  v13: i64 = icmp.eq v0, v7
  brif v13, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  br b1
b1:
  v14: i64 = phi [b30: v3] [b31: v4] [b32: v2] [b33: v6] [b34: v8] [b2: v7]
  v15: i64 = add v14, v1
  ret v15
}
func @too_wide_for_one_word sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 70000
  v4: i64 = const 1
  v5: i64 = const -5
  v6: i64 = const 2
  v7: i64 = const 900000
  v8: i64 = const 3
  v9: i64 = const 17
  v10: i64 = const 4
  v11: i64 = icmp.eq v0, v2
  brif v11, b30, b11
b11:
  v12: i64 = icmp.eq v0, v4
  brif v12, b31, b12
b12:
  v13: i64 = icmp.eq v0, v6
  brif v13, b32, b13
b13:
  v14: i64 = icmp.eq v0, v8
  brif v14, b33, b14
b14:
  v15: i64 = icmp.eq v0, v10
  brif v15, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  br b1
b1:
  v16: i64 = phi [b30: v3] [b31: v5] [b32: v7] [b33: v9] [b34: v8] [b2: v4]
  v17: i64 = add v16, v1
  ret v17
}
func @values_not_constant sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 5
  v4: i64 = const 1
  v5: i64 = const 2
  v6: i64 = const 9
  v7: i64 = const 3
  v8: i64 = const 17
  v9: i64 = const 4
  v10: i64 = icmp.eq v0, v2
  brif v10, b30, b11
b11:
  v11: i64 = icmp.eq v0, v4
  brif v11, b31, b12
b12:
  v12: i64 = icmp.eq v0, v5
  brif v12, b32, b13
b13:
  v13: i64 = icmp.eq v0, v7
  brif v13, b33, b14
b14:
  v14: i64 = icmp.eq v0, v9
  brif v14, b34, b2
b30:
  br b1
b31:
  br b1
b32:
  br b1
b33:
  br b1
b34:
  br b1
b2:
  br b1
b1:
  v15: i64 = phi [b30: v3] [b31: v1] [b32: v6] [b33: v8] [b34: v7] [b2: v4]
  v16: i64 = add v15, v1
  ret v16
}

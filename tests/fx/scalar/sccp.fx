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
func @nothread sysv (int, int) -> (int) {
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

; passes addrfold,dce
func @field sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = add v0, v2
  v4: i64 = const 12
  v5: i64 = add v3, v4
  v6: i64 = load.4s v5 + 0 !w
  v7: i64 = const 2
  v8: i64 = shl v1, v7
  v9: i64 = add v3, v8
  v10: i64 = load.4s v9 + 4 !w
  v11: i64 = add v6, v10
  store.4 v9 + 0, v11 !w
  ret v11
}
func @index sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = add v1, v2
  v4: i64 = const 2
  v5: i64 = mul v3, v4
  v6: i64 = load.8 v0 + v5*4 + 0 !w
  v7: i64 = const 5
  v8: i64 = load.8 v0 + v7*8 + 16 !w
  v9: i64 = sub v0, v7
  v10: i64 = load.1 v9 + 0 !w
  v11: i64 = add v6, v8
  v12: i64 = add v11, v10
  ret v12
}
func @far sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0x80000000
  v3: i64 = add v0, v2
  v4: i64 = load.8 v3 + 0 !w
  v5: i64 = const 4
  v6: i64 = shl v1, v5
  v7: i64 = add v0, v6
  v8: i64 = load.8 v7 + 0 !w
  v9: i64 = add v4, v8
  ret v9
}
func @moved sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = add v0, v1
  br b1
b1:
  v4: i64 = phi [b0: v2] [b1: v7]
  v5: i64 = load.8 v3 + 0 !w
  v6: i64 = const 1
  v7: i64 = add v4, v6
  v8: i64 = icmp.lt v7, v5
  brif v8, b1, b2
b2:
  ret v7
}
; the next index is there: the load reads through it
func @next_index sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 5
  v5: i64 = const 2
  br b1
b1:
  v6: i64 = phi [b0: v2] [b2.1: v7]
  v7: i64 = add v6, v3
  v8: i64 = icmp.ult v7, v4
  brif v8, b2, b3
b2:
  v9: i64 = shl v7, v5
  v10: i64 = add v0, v9
  v11: i64 = load.4s v10 + 0 !w
  v12: i64 = icmp.eq v11, v1
  brif v12, b3, b1
b3:
  ret v7
}
; *p++ = *q++ + n: both through the next pointers
func @next_pointer sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = const 40
  v4: i64 = add v0, v3
  v5: i64 = const 100
  v6: i64 = add v0, v5
  br b1
b1:
  v7: i64 = phi [b0: v0] [b1: v9]
  v8: i64 = phi [b0: v6] [b1: v10]
  v9: i64 = add v7, v2
  v10: i64 = add v8, v2
  v11: i64 = load.8 v7 + 0 !w
  v12: i64 = add v11, v1
  store.8 v8 + 0, v12 !w
  v13: i64 = icmp.ult v9, v4
  brif v13, b1, b2
b2:
  v14: i64 = load.8 v0 + 108 !w
  ret v14
}
; the load is before the step: as it is
func @before sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = const 40
  v4: i64 = add v0, v3
  v5: i64 = const 0
  br b1
b1:
  v6: i64 = phi [b0: v0] [b1: v9]
  v7: i64 = phi [b0: v5] [b1: v10]
  v8: i64 = load.8 v6 + 0 !w
  v9: i64 = add v6, v2
  v10: i64 = add v7, v8
  v11: i64 = icmp.ult v9, v4
  brif v11, b1, b2
b2:
  ret v10
}
; a change in place, its load before the step: the store stays with it
func @in_place sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = const 40
  v4: i64 = add v0, v3
  br b1
b1:
  v5: i64 = phi [b0: v0] [b1: v7]
  v6: i64 = load.8 v5 + 0 !w
  v7: i64 = add v5, v2
  v8: i64 = add v6, v1
  store.8 v5 + 0, v8 !w
  v9: i64 = icmp.ult v7, v4
  brif v9, b1, b2
b2:
  v10: i64 = load.8 v0 + 8 !w
  ret v10
}
; the step is made on one of two ways round, the load is on both
func @one_way sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 9
  v5: i64 = const 3
  br b1
b1:
  v6: i64 = phi [b0: v2] [b4: v14]
  v7: i64 = phi [b0: v2] [b4: v15]
  v8: i64 = and v7, v3
  brif v8, b2, b3
b2:
  v9: i64 = add v6, v3
  br b4
b3:
  v10: i64 = add v6, v5
  br b4
b4:
  v14: i64 = phi [b2: v9] [b3: v10]
  v11: i64 = load.1 v0 + v6*1 + 0 !w
  v12: i64 = add v7, v11
  v15: i64 = add v12, v3
  v13: i64 = icmp.ult v14, v4
  brif v13, b1, b5
b5:
  ret v15
}

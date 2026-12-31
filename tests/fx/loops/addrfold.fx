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

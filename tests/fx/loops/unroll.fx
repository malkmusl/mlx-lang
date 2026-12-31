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
  v6: i64 = const 9
  v7: i64 = icmp.lt v5, v6
  brif v7, b1, b2
b2:
  ret v5
}
func @copied sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v8: i64 = load.4 v0 + v3*4 + 0 !w
  store.4 v0 + v3*4 + 64, v8 !w
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = const 9
  v7: i64 = icmp.lt v5, v6
  brif v7, b1, b2
b2:
  ret v5
}
func @object sysv (int, int) -> (int) {
  obj o0 68 align 4 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v20: i64 = oaddr o0 + 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v8: i64 = load.4 v0 + v3*4 + 0 !w
  store.4 v20 + v3*4 + 0, v8 !w
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = const 9
  v7: i64 = icmp.lt v5, v6
  brif v7, b1, b2
b2:
  v21: i64 = load.4 v20 + 32 !w
  ret v21
}
func @object_long sysv (int, int) -> (int) {
  obj o0 68 align 4 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v20: i64 = oaddr o0 + 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v5]
  v8: i64 = load.4 v0 + v3*4 + 0 !w
  store.4 v20 + v3*4 + 0, v8 !w
  v4: i64 = const 1
  v5: i64 = add v3, v4
  v6: i64 = const 17
  v7: i64 = icmp.lt v5, v6
  brif v7, b1, b2
b2:
  v21: i64 = load.4 v20 + 32 !w
  ret v21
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

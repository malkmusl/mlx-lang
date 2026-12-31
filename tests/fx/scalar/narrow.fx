func @stored sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4s v0 + 0 !w
  v3: i64 = sext32 v1
  v4: i64 = add v2, v3
  v5: i64 = sext32 v4
  store.4 v0 + 4, v5 !w
  v6: i64 = zext8 v1
  store.1 v0 + 8, v6 !w
  v7: i64 = const 255
  v8: i64 = and v1, v7
  store.1 v0 + 9, v8 !w
  ret v2
}
func @returned sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v3: i64 = sext32 v1
  v4: i64 = add v0, v3
  v5: i64 = sext32 v4
  ret v5
}
func @compared sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext16 v0
  v3: i64 = icmp.lt v2, v1
  v4: i64 = zext8 v3
  ret v4
}
func @shifted sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v1
  v3: i64 = const 32
  v4: i64 = shl v2, v3
  v5: i64 = sext32 v1
  v6: i64 = const 40
  v7: i64 = shl v5, v6
  v8: i64 = sext32 v0
  v9: i64 = const 8
  v10: i64 = shr v8, v9
  v11: i64 = zext32 v10
  v12: i64 = sext16 v0
  v13: i64 = sar v12, v9
  v14: i64 = zext8 v13
  store.8 v0 + 0, v4 !w
  store.8 v0 + 8, v7 !w
  store.8 v0 + 16, v11 !w
  store.8 v0 + 24, v14 !w
  ret v1
}
func @masks sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0xff00
  v3: i64 = or v1, v2
  v4: i64 = zext8 v3
  v5: i64 = xor v1, v2
  v6: i64 = zext16 v5
  v7: i64 = const 0xffff
  v8: i64 = and v1, v7
  v9: i64 = add v8, v0
  v10: i64 = zext8 v9
  v11: i64 = add v4, v6
  v12: i64 = add v11, v10
  ret v12
}
func @loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1.1: v6]
  v4: i64 = sext32 v3
  v5: i64 = add v4, v1
  v6: i64 = sext32 v5
  v7: i64 = zext8 v6
  v8: i64 = icmp.eq v7, v2
  brif v8, b2, b1
b2:
  store.4 v0 + 0, v6 !w
  ret v2
}
func @loop_read sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1.1: v6]
  v4: i64 = sext32 v3
  v5: i64 = add v4, v1
  v6: i64 = sext32 v5
  v8: i64 = icmp.gt v6, v0
  brif v8, b2, b1
b2:
  ret v6
}
func @half_word sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 0 !w
  v3: i64 = const -4294967296
  v4: i64 = and v2, v3
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = or v4, v5
  v7: f32 = bitcast v6
  store.4 v0 + 0, v7 !w
  ret v0
}
func @whole_word sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 0 !w
  v3: i64 = const -4294967296
  v4: i64 = and v2, v3
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = or v4, v5
  v7: f64 = bitcast v6
  store.8 v0 + 0, v7 !w
  ret v0
}
func @lanes_read sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v0 + 0 !w
  v3: i64 = zext16 v1
  v4: v128 = vinsert v2, v3, 3, 2
  v5: v128 = vinsert v4, v3, 1, 4
  v6: i64 = zext8 v1
  v7: v128 = vsplat v6, 1
  v8: v128 = vop paddb v5, v7
  store.16 v0 + 0, v8 !w
  ret v0
}

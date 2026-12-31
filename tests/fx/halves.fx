func @h_unpack sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 8, v1 !w
  v2: f64 = load.8 v0 + 8 !w
  v3: i64 = bitcast v2
  v4: i64 = zext32 v3
  v5: f32 = bitcast v4
  v6: i64 = const 32
  v7: i64 = shr v3, v6
  v8: f32 = bitcast v7
  v9: f32 = fmul v5, v8
  v10: i64 = bitcast v9
  ret v10
}
func @h_pack sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = bitcast v1
  v3: f32 = fadd v2, v2
  v4: i64 = bitcast v3
  v5: i64 = zext32 v4
  v6: i64 = bitcast v2
  v7: i64 = const 32
  v8: i64 = shl v6, v7
  v9: i64 = or v5, v8
  v10: f64 = bitcast v9
  store.8 v0 + 16, v10 !w
  v11: i64 = load.8 v0 + 16 !w
  ret v11
}
func @h_through sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = bitcast v0
  v3: f32 = bitcast v1
  v4: i64 = bitcast v2
  v5: i64 = zext32 v4
  v6: i64 = bitcast v3
  v7: i64 = const 32
  v8: i64 = shl v6, v7
  v9: i64 = or v5, v8
  v10: f64 = bitcast v9
  v11: i64 = bitcast v10
  v12: f32 = bitcast v11
  v13: i64 = shr v11, v7
  v14: f32 = bitcast v13
  v15: f32 = fsub v12, v14
  v16: i64 = bitcast v15
  ret v16
}
func @h_flags sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext8 v0
  v3: i64 = const 8
  v4: i64 = zext8 v1
  v5: i64 = shl v4, v3
  v6: i64 = or v2, v5
  v7: i64 = zext8 v6
  v8: i64 = shr v6, v3
  v9: i64 = zext8 v8
  v10: i64 = sub v7, v9
  ret v10
}
func @h_whole sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = zext32 v2
  v4: i64 = add v3, v2
  ret v4
}
func @h_sum sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = shl v1, v2
  v4: i64 = or v0, v3
  store.8 v0 + 0, v4 !w
  v5: i64 = load.8 v0 + 0 !w
  v6: i64 = sar v5, v2
  ret v6
}
func @h_index sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = and v1, v2
  store.8 v0 + v3*8 + 24, v1 !w
  v4: i64 = load.8 v0 + v3*8 + 24 !w
  v5: i64 = zext8 v4
  v6: i64 = const 32
  v7: i64 = shr v4, v6
  store.4 v0 + 0, v4 !w
  v8: i64 = xor v5, v7
  v9: i64 = load.4 v0 + 0 !w
  v10: i64 = add v8, v9
  ret v10
}
func @h_class sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  v2: f64 = load.8 v0 + 0 !w
  v3: i64 = bitcast v2
  v4: i64 = mul v3, v3
  ret v4
}
func @h_low32 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = bitcast v0
  v3: i64 = bitcast v2
  v4: i64 = add v3, v1
  ret v4
}
func @h_web sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 32
  brif v2, b1, b2
b1:
  v4: i64 = zext32 v0
  v5: i64 = shl v1, v3
  v6: i64 = or v4, v5
  br b3
b2:
  v7: i64 = zext32 v1
  v8: i64 = shl v0, v3
  v9: i64 = or v7, v8
  br b3
b3:
  v10: i64 = phi [b1: v6] [b2: v9]
  v11: i64 = shr v10, v3
  v12: i64 = sub v11, v10
  v13: i64 = sext32 v12
  ret v13
}
func @h_float sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 32
  v20: f32 = bitcast v0
  v21: f32 = bitcast v1
  v22: f32 = fadd v20, v21
  v23: f32 = fsub v20, v21
  brif v2, b1, b2
b1:
  v4: i64 = bitcast v22
  v14: i64 = bitcast v23
  v5: i64 = shl v14, v3
  v6: i64 = or v4, v5
  v15: f64 = bitcast v6
  br b3
b2:
  v7: i64 = bitcast v23
  v16: i64 = bitcast v22
  v8: i64 = shl v16, v3
  v9: i64 = or v7, v8
  v17: f64 = bitcast v9
  br b3
b3:
  v10: f64 = phi [b1: v15] [b2: v17]
  v18: i64 = bitcast v10
  v11: i64 = shr v18, v3
  v12: f32 = bitcast v11
  v13: f32 = bitcast v18
  v24: f32 = fmul v12, v13
  v25: i64 = bitcast v24
  ret v25
}
func @h_webwhole sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 32
  brif v2, b1, b2
b1:
  v4: i64 = zext32 v0
  v5: i64 = shl v1, v3
  v6: i64 = or v4, v5
  br b3
b2:
  br b3
b3:
  v10: i64 = phi [b1: v6] [b2: v1]
  v11: i64 = mul v10, v10
  ret v11
}
func @h_slot sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f32 = bitcast v0
  v4: i64 = bitcast v3
  v5: i64 = const -4294967296
  v6: i64 = const 0
  v7: i64 = const 1
  v8: i64 = const 7
  v9: i64 = and v2, v8
  br b1
b1:
  v10: i64 = phi [b0: v4] [b1: v16]
  v11: i64 = phi [b0: v6] [b1: v17]
  v12: f32 = bitcast v10
  v13: f32 = fadd v12, v3
  v14: i64 = bitcast v13
  v15: i64 = and v10, v5
  v16: i64 = or v14, v15
  v17: i64 = add v11, v7
  v18: i64 = icmp.lt v11, v9
  brif v18, b1, b2
b2:
  store.4 v1 + 0, v16 !w
  ret v11
}
func @h_double sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f64 = bitcast v0
  v4: f64 = fadd v3, v3
  brif v2, b1, b2
b1:
  v5: i64 = bitcast v4
  br b3
b2:
  v6: i64 = const 4607182418800017408
  br b3
b3:
  v7: i64 = phi [b1: v5] [b2: v6]
  v8: f64 = bitcast v7
  v9: f64 = fmul v8, v3
  v10: i64 = bitcast v9
  store.8 v1 + 0, v7 !w
  ret v10
}
func @h_both sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f64 = bitcast v0
  v4: f64 = fadd v3, v3
  brif v2, b1, b2
b1:
  v5: i64 = bitcast v4
  br b3
b2:
  br b3
b3:
  v7: i64 = phi [b1: v5] [b2: v1]
  v8: f64 = bitcast v7
  v9: f64 = fmul v8, v3
  v10: i64 = bitcast v9
  v11: i64 = add v10, v7
  ret v11
}
func @h_order sysv (int, int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = param int 3
  br b2
b1:
  v4: i64 = const 32
  v5: i64 = shl v2, v4
  v6: i64 = or v5, v8
  store.8 v0 + 0, v6 !w
  ret v3
b2:
  v7: i64 = load.8 v1 + 0 !w
  v8: i64 = zext32 v7
  v9: i64 = zext32 v2
  brif v3, b1, b3
b3:
  ret v9
}

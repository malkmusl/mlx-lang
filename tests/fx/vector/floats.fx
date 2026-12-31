func @less sysv (f32, f32) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f32 = param float 1
  v2: i64 = fcmp.lt v0, v1
  brif v2, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v3: f32 = phi [b1: v0] [b2: v1]
  ret v3
}
func @greater sysv (f64, f64) -> (float) {
b0: ; entry
  v0: f64 = param float 0
  v1: f64 = param float 1
  v2: i64 = fcmp.lt v0, v1
  brif v2, b2, b1
b1:
  br b2
b2:
  v3: f64 = phi [b0: v1] [b1: v0]
  ret v3
}
func @words sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: i64 = bitcast v2
  v5: i64 = sext32 v4
  v6: i64 = bitcast v3
  v7: i64 = sext32 v6
  v8: i64 = fcmp.gt v2, v3
  v9: i64 = select v8, v7, v5
  v10: f32 = bitcast v9
  store.4 v0 + 0, v10 !w
  ret v0
}
func @masked sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: i64 = const -1
  v5: i64 = const 0
  v6: i64 = fcmp.lt v3, v2
  brif v6, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v7: i64 = phi [b1: v4] [b2: v5]
  v8: i64 = bitcast v2
  v9: i64 = sext32 v8
  v10: i64 = bitcast v3
  v11: i64 = sext32 v10
  v12: i64 = and v11, v7
  v13: i64 = not v7
  v14: i64 = and v13, v9
  v15: i64 = or v14, v12
  v16: f32 = bitcast v15
  store.4 v0 + 0, v16 !w
  ret v0
}
func @through sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = add v0, v2
  v4: i64 = add v1, v2
  v5: f32 = load.4 v0 + 8 !w
  store.4 v0 + 0, v5 !w
  v6: f32 = load.4 v1 + 8 !w
  v7: i64 = fcmp.lt v5, v6
  brif v7, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v8: i64 = phi [b1: v3] [b2: v4]
  v9: f32 = load.4 v8 + 0 !w
  store.4 v0 + 8, v9 !w
  ret v0
}
func @back sysv (int) -> (float) {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = load.4 v0 + 0 !w
  v2: i64 = bitcast v1
  v3: i64 = zext32 v2
  v4: i64 = const 32
  v5: i64 = shl v3, v4
  v6: i64 = or v5, v3
  v7: i64 = shr v6, v4
  v8: f32 = bitcast v7
  ret v8
}
func @orequal sysv (f32, f32) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f32 = param float 1
  v2: i64 = fcmp.le v0, v1
  brif v2, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v3: f32 = phi [b1: v0] [b2: v1]
  ret v3
}
func @third sysv (f32, f32, f32) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f32 = param float 1
  v2: f32 = param float 2
  v3: i64 = fcmp.lt v0, v1
  brif v3, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v4: f32 = phi [b1: v0] [b2: v2]
  ret v4
}
func @written sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v0 + 0 !w
  v3: f32 = load.4 v1 + 0 !w
  v4: i64 = fcmp.lt v2, v3
  store.4 v1 + 4, v3 !w
  brif v4, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v5: i64 = phi [b1: v0] [b2: v1]
  v6: f32 = load.4 v5 + 0 !w
  store.4 v0 + 8, v6 !w
  ret v0
}
func @arm sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v0 + 0 !w
  v3: f32 = load.4 v1 + 0 !w
  v4: i64 = fcmp.lt v2, v3
  brif v4, b1, b2
b1:
  store.4 v1 + 4, v3 !w
  br b3
b2:
  br b3
b3:
  v5: i64 = phi [b1: v0] [b2: v1]
  v6: f32 = load.4 v5 + 0 !w
  store.4 v0 + 8, v6 !w
  ret v0
}
func @half sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: i64 = const 65535
  v5: i64 = const 0
  v6: i64 = fcmp.lt v3, v2
  v7: i64 = select v6, v4, v5
  v8: i64 = bitcast v2
  v9: i64 = bitcast v3
  v10: i64 = and v9, v7
  v11: i64 = not v7
  v12: i64 = and v11, v8
  v13: i64 = or v12, v10
  v14: f32 = bitcast v13
  store.4 v0 + 0, v14 !w
  ret v0
}
func @other sysv (int, int) -> (float) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v0 + 0 !w
  v3: f32 = load.4 v1 + 0 !w
  v4: i64 = fcmp.lt v2, v3
  brif v4, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v5: i64 = phi [b1: v0] [b2: v1]
  v6: f32 = load.4 v5 + 4 !w
  ret v6
}
func @between sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = add v0, v2
  v4: i64 = add v1, v2
  v5: f32 = load.4 v0 + 8 !w
  v6: f32 = load.4 v1 + 8 !w
  store.4 v0 + 0, v6 !w
  v7: i64 = fcmp.lt v5, v6
  brif v7, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v8: i64 = phi [b1: v3] [b2: v4]
  v9: f32 = load.4 v8 + 0 !w
  store.4 v0 + 8, v9 !w
  ret v0
}
func @product sysv (int, int) -> (float) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v0 + 0 !w
  v3: i64 = bitcast v2
  v4: i64 = const -4294967296
  v5: i64 = const 1
  v6: i64 = const 5
  br b1
b1:
  v7: i64 = phi [b0: v3] [b1: v14]
  v8: i64 = phi [b0: v5] [b1: v15]
  v9: f32 = load.4 v0 + v8*4 + 0 !w
  v10: f32 = bitcast v7
  v11: f32 = fmul v10, v9
  v12: i64 = bitcast v11
  v13: i64 = and v7, v4
  v14: i64 = or v13, v12
  v15: i64 = add v8, v5
  v16: i64 = icmp.lt v15, v6
  brif v16, b1, b2
b2:
  v17: f32 = bitcast v14
  ret v17
}
func @joined sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 4607182418800017408
  v3: f64 = load.8 v0 + 0 !w
  brif v1, b1, b4
b1:
  brif v0, b2, b3
b2:
  v4: f64 = fadd v3, v3
  v5: i64 = bitcast v4
  br b3
b3:
  v6: i64 = phi [b1.1: v2] [b2: v5]
  br b4
b4:
  v7: i64 = phi [b0.1: v2] [b3: v6]
  v8: f64 = bitcast v7
  v9: f64 = fmul v8, v3
  store.8 v0 + 8, v9 !w
  store.8 v0 + 16, v8 !w
  ret v0
}
func @word sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f64 = load.8 v0 + 0 !w
  v3: i64 = bitcast v2
  brif v1, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v1]
  v5: f64 = bitcast v4
  store.8 v0 + 8, v5 !w
  ret v0
}
func @folds sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 1
  v2: i64 = const 1132396544
  v3: f32 = bitcast v2
  v4: f32 = itof v1
  v5: f32 = fdiv v4, v3
  v6: i64 = bitcast v5
  v7: v128 = vconst 0x0 0x0
  v8: v128 = vinsert v7, v6, 0, 4
  v9: v128 = vop pshufd.0 v8
  v10: v128 = load.16 v0 + 0 !w
  v11: v128 = vop mulps v9, v10
  store.16 v0 + 16, v11 !w
  v12: f64 = fext v3
  v13: f64 = itof v1
  v14: f64 = fdiv v13, v12
  v15: f64 = fsub v14, v12
  store.8 v0 + 32, v15 !w
  v16: f64 = fmul v15, v14
  v17: f32 = ftrunc v16
  store.4 v0 + 40, v17 !w
  ret v0
}
func @flags sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 0
  v2: f32 = bitcast v1
  v3: i64 = const 1065353216
  v4: f32 = bitcast v3
  v5: f32 = fdiv v4, v2
  store.4 v0 + 0, v5 !w
  v6: i64 = const 2139095039
  v7: f32 = bitcast v6
  v8: f32 = fmul v7, v7
  store.4 v0 + 4, v8 !w
  v9: i64 = const 8388608
  v10: f32 = bitcast v9
  v11: f32 = fmul v10, v10
  store.4 v0 + 8, v11 !w
  v12: i64 = const 2143289344
  v13: f32 = bitcast v12
  v14: f32 = fadd v13, v4
  store.4 v0 + 12, v14 !w
  v15: i64 = const 1056964608
  v16: f32 = bitcast v15
  v17: f32 = fmul v10, v16
  store.4 v0 + 16, v17 !w
  v18: i64 = const 5183643171103440896
  v19: f64 = bitcast v18
  v20: f32 = ftrunc v19
  store.4 v0 + 20, v20 !w
  ret v0
}
func @reciprocals sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = const 0x40000000
  v4: f32 = fdiv v2, v3
  store.4 v0 + 0, v4 !w
  v5: f32 = const 0x40400000
  v6: f32 = fdiv v2, v5
  store.4 v0 + 4, v6 !w
  v7: f32 = const 0xc1800000
  v8: f32 = fdiv v2, v7
  store.4 v0 + 8, v8 !w
  v9: f32 = const 0x7f000000
  v10: f32 = fdiv v2, v9
  store.4 v0 + 12, v10 !w
  v11: f32 = const 0x800000
  v12: f32 = fdiv v2, v11
  store.4 v0 + 16, v12 !w
  v13: f32 = const 0x0
  v14: f32 = fdiv v2, v13
  store.4 v0 + 20, v14 !w
  v15: f64 = load.8 v1 + 8 !w
  v16: f64 = const 0x4070000000000000
  v17: f64 = fdiv v15, v16
  store.8 v0 + 24, v17 !w
  v18: f64 = const 0x3ff8000000000000
  v19: f64 = fdiv v15, v18
  store.8 v0 + 32, v19 !w
  v20: f32 = fdiv v3, v2
  store.4 v0 + 40, v20 !w
  ret v0
}
func @neutral sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = const 0x0
  v4: f32 = const 0x80000000
  v5: f32 = const 0x3f800000
  v6: f32 = fsub v2, v3
  store.4 v0 + 0, v6 !w
  v7: f32 = fadd v4, v2
  store.4 v0 + 4, v7 !w
  v8: f32 = fmul v2, v5
  store.4 v0 + 8, v8 !w
  v9: f32 = fdiv v2, v5
  store.4 v0 + 12, v9 !w
  v10: f64 = load.8 v1 + 8 !w
  v11: f64 = const 0x3ff0000000000000
  v12: f64 = fmul v11, v10
  store.8 v0 + 16, v12 !w
  v20: f32 = fsub v2, v4
  store.4 v0 + 24, v20 !w
  v21: f32 = fadd v2, v3
  store.4 v0 + 28, v21 !w
  v22: f32 = fsub v3, v2
  store.4 v0 + 32, v22 !w
  v23: f32 = fdiv v5, v2
  store.4 v0 + 36, v23 !w
  ret v0
}

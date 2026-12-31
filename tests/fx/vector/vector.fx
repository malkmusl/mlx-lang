func @floats sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: f32 = load.4 v1 + 8 !w
  v5: f32 = load.4 v1 + 12 !w
  v6: f32 = load.4 v1 + 16 !w
  v7: f32 = load.4 v1 + 20 !w
  v8: f32 = load.4 v1 + 24 !w
  v9: f32 = load.4 v1 + 28 !w
  v10: f32 = fadd v6, v2
  v11: f32 = fadd v3, v7
  v12: f32 = fadd v8, v4
  v13: f32 = fadd v5, v9
  store.4 v0 + 0, v10 !w
  store.4 v0 + 4, v11 !w
  store.4 v0 + 8, v12 !w
  store.4 v0 + 12, v13 !w
  ret v0
}
func @words sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = load.8 v0 + 8 !w
  v4: i64 = load.8 v1 + 0 !w
  v5: i64 = load.8 v1 + 8 !w
  v6: i64 = xor v2, v4
  v7: i64 = xor v3, v5
  store.8 v0 + 0, v6 !w
  store.8 v0 + 8, v7 !w
  ret v0
}
func @blend sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 77
  v3: i64 = const 300
  v4: i64 = const 8
  v5: i64 = load.1 v1 + 0 !w
  v6: i64 = mul v5, v2
  v7: i64 = add v6, v3
  v8: i64 = shr v7, v4
  v9: i64 = load.1 v1 + 1 !w
  v10: i64 = mul v9, v2
  v11: i64 = add v10, v3
  v12: i64 = shr v11, v4
  v13: i64 = load.1 v1 + 2 !w
  v14: i64 = mul v13, v2
  v15: i64 = add v14, v3
  v16: i64 = shr v15, v4
  v17: i64 = load.1 v1 + 3 !w
  v18: i64 = mul v17, v2
  v19: i64 = add v18, v3
  v20: i64 = shr v19, v4
  v21: i64 = load.1 v1 + 4 !w
  v22: i64 = mul v21, v2
  v23: i64 = add v22, v3
  v24: i64 = shr v23, v4
  v25: i64 = load.1 v1 + 5 !w
  v26: i64 = mul v25, v2
  v27: i64 = add v26, v3
  v28: i64 = shr v27, v4
  v29: i64 = load.1 v1 + 6 !w
  v30: i64 = mul v29, v2
  v31: i64 = add v30, v3
  v32: i64 = shr v31, v4
  v33: i64 = load.1 v1 + 7 !w
  v34: i64 = mul v33, v2
  v35: i64 = add v34, v3
  v36: i64 = shr v35, v4
  v37: i64 = load.1 v1 + 8 !w
  v38: i64 = mul v37, v2
  v39: i64 = add v38, v3
  v40: i64 = shr v39, v4
  v41: i64 = load.1 v1 + 9 !w
  v42: i64 = mul v41, v2
  v43: i64 = add v42, v3
  v44: i64 = shr v43, v4
  v45: i64 = load.1 v1 + 10 !w
  v46: i64 = mul v45, v2
  v47: i64 = add v46, v3
  v48: i64 = shr v47, v4
  v49: i64 = load.1 v1 + 11 !w
  v50: i64 = mul v49, v2
  v51: i64 = add v50, v3
  v52: i64 = shr v51, v4
  v53: i64 = load.1 v1 + 12 !w
  v54: i64 = mul v53, v2
  v55: i64 = add v54, v3
  v56: i64 = shr v55, v4
  v57: i64 = load.1 v1 + 13 !w
  v58: i64 = mul v57, v2
  v59: i64 = add v58, v3
  v60: i64 = shr v59, v4
  v61: i64 = load.1 v1 + 14 !w
  v62: i64 = mul v61, v2
  v63: i64 = add v62, v3
  v64: i64 = shr v63, v4
  v65: i64 = load.1 v1 + 15 !w
  v66: i64 = mul v65, v2
  v67: i64 = add v66, v3
  v68: i64 = shr v67, v4
  store.1 v0 + 0, v8 !w
  store.1 v0 + 1, v12 !w
  store.1 v0 + 2, v16 !w
  store.1 v0 + 3, v20 !w
  store.1 v0 + 4, v24 !w
  store.1 v0 + 5, v28 !w
  store.1 v0 + 6, v32 !w
  store.1 v0 + 7, v36 !w
  store.1 v0 + 8, v40 !w
  store.1 v0 + 9, v44 !w
  store.1 v0 + 10, v48 !w
  store.1 v0 + 11, v52 !w
  store.1 v0 + 12, v56 !w
  store.1 v0 + 13, v60 !w
  store.1 v0 + 14, v64 !w
  store.1 v0 + 15, v68 !w
  ret v0
}
func @rebuilt sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.1 v1 + 0 !w
  v3: i64 = load.1 v1 + 1 !w
  v4: i64 = const 8
  v5: i64 = shl v3, v4
  v6: i64 = or v2, v5
  v7: i64 = load.1 v1 + 2 !w
  v8: i64 = const 16
  v9: i64 = shl v7, v8
  v10: i64 = or v6, v9
  v11: i64 = load.1 v1 + 3 !w
  v12: i64 = const 24
  v13: i64 = shl v11, v12
  v14: i64 = or v10, v13
  v15: i64 = load.1 v1 + 4 !w
  v16: i64 = const 32
  v17: i64 = shl v15, v16
  v18: i64 = or v14, v17
  v19: i64 = load.1 v1 + 5 !w
  v20: i64 = const 40
  v21: i64 = shl v19, v20
  v22: i64 = or v18, v21
  v23: i64 = load.1 v1 + 6 !w
  v24: i64 = const 48
  v25: i64 = shl v23, v24
  v26: i64 = or v22, v25
  v27: i64 = load.1 v1 + 7 !w
  v28: i64 = const 56
  v29: i64 = shl v27, v28
  v30: i64 = or v26, v29
  v31: i64 = load.1 v1 + 8 !w
  v32: i64 = load.1 v1 + 9 !w
  v33: i64 = const 8
  v34: i64 = shl v32, v33
  v35: i64 = or v31, v34
  v36: i64 = load.1 v1 + 10 !w
  v37: i64 = const 16
  v38: i64 = shl v36, v37
  v39: i64 = or v35, v38
  v40: i64 = load.1 v1 + 11 !w
  v41: i64 = const 24
  v42: i64 = shl v40, v41
  v43: i64 = or v39, v42
  v44: i64 = load.1 v1 + 12 !w
  v45: i64 = const 32
  v46: i64 = shl v44, v45
  v47: i64 = or v43, v46
  v48: i64 = load.1 v1 + 13 !w
  v49: i64 = const 40
  v50: i64 = shl v48, v49
  v51: i64 = or v47, v50
  v52: i64 = load.1 v1 + 14 !w
  v53: i64 = const 48
  v54: i64 = shl v52, v53
  v55: i64 = or v51, v54
  v56: i64 = load.1 v1 + 15 !w
  v57: i64 = const 56
  v58: i64 = shl v56, v57
  v59: i64 = or v55, v58
  store.8 v0 + 0, v30 !w
  store.8 v0 + 8, v59 !w
  ret v0
}
func @one sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.4 v0 + 0, v1 !w
  store.4 v0 + 4, v1 !w
  store.4 v0 + 8, v1 !w
  store.4 v0 + 12, v1 !w
  ret v0
}
func @count sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vconst 0x0 0x0
  v4: i64 = const 12
  v5: v128 = vinsert v3, v4, 0, 8
  v6: v128 = vop psrld v2, v5
  v7: v128 = vconst 0x3e8 0x7
  v8: v128 = vop psllw v6, v7
  store.16 v0 + 0, v8 !w
  ret v0
}
func @through sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = load.16 v1 + 16 !w
  v4: v128 = vconst 0x0 0x0
  v5: i64 = vextract v2, 0, 8
  v6: i64 = vextract v3, 0, 8
  v7: i64 = or v5, v6
  v8: i64 = vextract v2, 1, 8
  v9: i64 = vextract v3, 1, 8
  v10: i64 = or v8, v9
  v11: v128 = vinsert v4, v7, 0, 8
  v12: v128 = vinsert v11, v10, 1, 8
  v13: v128 = vop paddd v12, v2
  store.16 v0 + 0, v13 !w
  ret v0
}
func @lane sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v0 + 0 !w
  v3: v128 = vinsert v2, v1, 5, 2
  v4: i64 = vextract v3, 5, 2
  v5: i64 = vextract v3, 0, 8
  v6: i64 = add v4, v5
  ret v6
}
func @column sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: f32 = load.4 v1 + 8 !w
  v5: f32 = load.4 v1 + 12 !w
  v6: f32 = load.4 v1 + 16 !w
  v7: f32 = load.4 v1 + 20 !w
  v8: f32 = load.4 v1 + 24 !w
  v9: f32 = load.4 v1 + 28 !w
  v10: f32 = load.4 v1 + 32 !w
  v11: f32 = load.4 v1 + 36 !w
  v12: f32 = fmul v2, v10
  v13: f32 = fmul v11, v6
  v14: f32 = fadd v12, v13
  v15: f32 = fmul v3, v10
  v16: f32 = fmul v11, v7
  v17: f32 = fadd v15, v16
  v18: f32 = fmul v4, v10
  v19: f32 = fmul v11, v8
  v20: f32 = fadd v18, v19
  v21: f32 = fmul v5, v10
  v22: f32 = fmul v11, v9
  v23: f32 = fadd v21, v22
  store.4 v0 + 8, v20 !w
  store.4 v0 + 0, v14 !w
  store.4 v0 + 12, v23 !w
  store.4 v0 + 4, v17 !w
  ret v0
}
func @wider sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.1 v1 + 0 !w
  v3: i64 = load.1 v1 + 1 !w
  v4: i64 = load.1 v1 + 2 !w
  v5: i64 = load.1 v1 + 3 !w
  v6: i64 = load.1 v1 + 4 !w
  v7: i64 = load.1 v1 + 5 !w
  v8: i64 = load.1 v1 + 6 !w
  v9: i64 = load.1 v1 + 7 !w
  store.2 v0 + 0, v2 !w
  store.2 v0 + 2, v3 !w
  store.2 v0 + 4, v4 !w
  store.2 v0 + 6, v5 !w
  store.2 v0 + 8, v6 !w
  store.2 v0 + 10, v7 !w
  store.2 v0 + 12, v8 !w
  store.2 v0 + 14, v9 !w
  ret v0
}
func @meets sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = fadd v2, v2
  store.4 v0 + 0, v3 !w
  v4: f32 = load.4 v1 + 4 !w
  v5: f32 = fadd v4, v4
  store.4 v0 + 4, v5 !w
  v6: f32 = load.4 v1 + 8 !w
  v7: f32 = fadd v6, v6
  store.4 v0 + 8, v7 !w
  v8: f32 = load.4 v1 + 12 !w
  v9: f32 = fadd v8, v8
  store.4 v0 + 12, v9 !w
  ret v0
}
func @unlike sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: f32 = load.4 v1 + 8 !w
  v5: f32 = load.4 v1 + 12 !w
  v6: f32 = fadd v2, v5
  v7: f32 = fsub v3, v4
  v8: f32 = fmul v4, v3
  v9: f32 = fdiv v5, v2
  store.4 v0 + 0, v6 !w
  store.4 v0 + 4, v7 !w
  store.4 v0 + 8, v8 !w
  store.4 v0 + 12, v9 !w
  ret v0
}
func @read sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 0 !w
  v3: i64 = load.8 v1 + 8 !w
  store.8 v0 + 0, v2 !w
  v4: i64 = load.8 v1 + 0 !w
  store.8 v0 + 8, v3 !w
  ret v4
}
func @called sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 0 !w
  v3: i64 = load.8 v1 + 8 !w
  store.8 v0 + 0, v2 !w
  v4: i64 = call @other sysv (v1) -> int
  store.8 v0 + 8, v3 !w
  ret v4
}
func @gap sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 0 !w
  v3: i64 = load.8 v1 + 8 !w
  store.8 v0 + 0, v2 !w
  store.8 v0 + 16, v3 !w
  ret v0
}
func @asked sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vconst 0x0 0x0
  v4: v128 = vinsert v3, v0, 0, 8
  v5: v128 = vop psrld v2, v4
  v6: i64 = vextract v5, 1, 4
  ret v6
}
func @scattered sysv (int, int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = param int 3
  v4: i64 = mul v1, v2
  store.4 v0 + 0, v4 !w
  v5: i64 = add v2, v2
  store.4 v0 + 4, v5 !w
  v6: i64 = shr v3, v2
  store.4 v0 + 8, v6 !w
  v7: i64 = sub v1, v2
  store.4 v0 + 12, v7 !w
  ret v0
}
func @turned sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 8 !w
  v3: i64 = load.8 v1 + 0 !w
  store.8 v0 + 0, v2 !w
  store.8 v0 + 8, v3 !w
  ret v0
}
func @halves sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f32 = load.4 v1 + 8 !w
  v4: f32 = load.4 v1 + 20 !w
  v5: f32 = load.4 v2 + 0 !w
  v6: f32 = load.4 v2 + 4 !w
  v7: f32 = load.4 v2 + 8 !w
  v8: f32 = load.4 v2 + 12 !w
  v9: f32 = fadd v8, v4
  v10: f32 = fadd v7, v3
  v11: f32 = fadd v6, v4
  v12: f32 = fadd v5, v3
  v13: f32 = fmin v12, v10
  v14: f32 = fmin v11, v9
  v15: f32 = fmax v10, v12
  v16: f32 = fmax v9, v11
  store.4 v0 + 0, v13 !w
  store.4 v0 + 4, v14 !w
  store.4 v0 + 8, v15 !w
  store.4 v0 + 12, v16 !w
  ret v0
}
func @word sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.8 v1 + 0 !w
  v3: v128 = load.8 v1 + 8 !w
  v4: i64 = vextract v2, 0, 4
  v5: i64 = vextract v2, 1, 4
  v6: i64 = vextract v3, 0, 2
  v7: i64 = vextract v3, 1, 2
  v8: i64 = const 16
  v9: i64 = shl v7, v8
  v10: i64 = or v9, v6
  v11: i64 = const 32
  v12: i64 = shl v5, v11
  v13: i64 = shl v10, v11
  v14: i64 = or v4, v13
  v15: i64 = add v14, v12
  ret v15
}
func @by sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.4s v1 + 0 !w
  v4: i64 = load.4s v1 + 4 !w
  v5: i64 = load.4s v1 + 8 !w
  v6: i64 = load.4s v1 + 12 !w
  v7: i64 = sar v3, v2
  v8: i64 = sar v4, v2
  v9: i64 = sar v5, v2
  v10: i64 = sar v6, v2
  store.4 v0 + 0, v7 !w
  store.4 v0 + 4, v8 !w
  store.4 v0 + 8, v9 !w
  store.4 v0 + 12, v10 !w
  ret v0
}
func @waited sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  store.4 v1 + 0, v0 !w
  store.4 v1 + 4, v0 !w
  store.8 v1 + 8, v0 !w
  v2: i64 = call @other sysv (v1) -> int
  store.4 v1 + 12, v2 !w
  v3: i64 = load.8 v1 + 0 !w
  v4: i64 = load.8 v1 + 8 !w
  store.8 v0 + 0, v3 !w
  store.8 v0 + 8, v4 !w
  ret v0
}
func @otherblock sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.4 v0 + 0 !w
  v4: i64 = load.4 v0 + 4 !w
  store.4 v0 + 8, v2 !w
  v5: i64 = load.4 v0 + 8 !w
  v6: i64 = load.4 v0 + 12 !w
  brif v2, b1, b2
b1:
  store.4 v1 + 0, v3 !w
  store.4 v1 + 4, v4 !w
  store.4 v1 + 8, v5 !w
  store.4 v1 + 12, v6 !w
  ret
b2:
  ret
}
func @made sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = const 0x3f800000
  v2: v128 = vsplat v1, 4
  v3: v128 = load.16 v0 + 0 !w
  v4: v128 = vop addps v3, v2
  store.16 v0 + 16, v4 !w
  v5: v128 = vconst 0x0 0x0
  v6: v128 = vinsert v5, v1, 3, 4
  v7: v128 = vop addps v3, v6
  store.16 v0 + 32, v7 !w
  ret v0
}
func @grown sysv (int, f64) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = param float 0
  v2: i64 = bitcast v1
  v3: f32 = bitcast v2
  v4: i64 = const 32
  v5: i64 = shr v2, v4
  v6: f32 = bitcast v5
  v7: f32 = load.4 v0 + 0 !w
  v8: f32 = fadd v7, v3
  store.4 v0 + 0, v8 !w
  v9: f32 = load.4 v0 + 4 !w
  v10: f32 = fadd v9, v6
  store.4 v0 + 4, v10 !w
  ret v0
}
func @given sysv (f64, f64) -> (float) {
b0: ; entry
  v0: f64 = param float 0
  v1: f64 = param float 1
  v2: i64 = bitcast v0
  v3: i64 = bitcast v1
  v4: f32 = bitcast v2
  v5: f32 = bitcast v3
  v6: i64 = const 32
  v7: i64 = shr v2, v6
  v8: i64 = shr v3, v6
  v9: f32 = bitcast v7
  v10: f32 = bitcast v8
  v11: f32 = fmul v4, v5
  v12: f32 = fmul v9, v10
  v13: i64 = bitcast v11
  v14: i64 = bitcast v12
  v15: i64 = shl v14, v6
  v16: i64 = or v13, v15
  v17: f64 = bitcast v16
  ret v17
}
func @integers sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = add v0, v1
  v4: i64 = zext32 v3
  v5: i64 = shr v0, v2
  v6: i64 = shr v1, v2
  v7: i64 = add v5, v6
  v8: i64 = shl v7, v2
  v9: i64 = or v4, v8
  ret v9
}
func @divided sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: f32 = load.4 v1 + 8 !w
  v5: f32 = load.4 v1 + 12 !w
  v6: f32 = fdiv v2, v4
  v7: f32 = fdiv v3, v5
  store.4 v0 + 0, v6 !w
  store.4 v0 + 4, v7 !w
  ret v0
}
func @converted sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.4s v1 + 0 !w
  v4: i64 = load.4s v1 + 4 !w
  v5: f32 = itof v3
  v6: f32 = itof v4
  store.4 v0 + 0, v5 !w
  store.4 v0 + 4, v6 !w
  v7: f64 = itof v3
  v8: f64 = itof v4
  store.8 v0 + 8, v7 !w
  store.8 v0 + 16, v8 !w
  v9: i64 = add v3, v4
  v10: i64 = add v3, v2
  v11: f32 = itof v9
  v12: f32 = itof v10
  store.4 v0 + 24, v11 !w
  store.4 v0 + 28, v12 !w
  ret v0
}
func @widened sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = load.4 v1 + 0 !w
  v3: f32 = load.4 v1 + 4 !w
  v4: f64 = fext v2
  v5: f64 = fext v3
  store.8 v0 + 0, v4 !w
  store.8 v0 + 8, v5 !w
  v6: f64 = load.8 v1 + 16 !w
  v7: f64 = load.8 v1 + 24 !w
  v8: f32 = ftrunc v6
  v9: f32 = ftrunc v7
  store.4 v0 + 16, v8 !w
  store.4 v0 + 20, v9 !w
  ret v0
}
func @known sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 1
  v2: i64 = const 200
  v3: i64 = const 0
  store.4 v0 + 0, v1 !w
  store.4 v0 + 4, v3 !w
  store.1 v0 + 8, v1 !w
  store.1 v0 + 9, v2 !w
  store.2 v0 + 10, v3 !w
  store.1 v0 + 12, v2 !w
  store.1 v0 + 13, v3 !w
  ret v0
}
func @bytes sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = const 16
  v4: i64 = const 24
  v5: i64 = shr v1, v2
  v6: i64 = shr v1, v3
  v7: i64 = shr v1, v4
  store.1 v0 + 0, v1 !w
  store.1 v0 + 1, v5 !w
  store.1 v0 + 2, v6 !w
  store.1 v0 + 3, v7 !w
  store.1 v0 + 8, v7 !w
  store.1 v0 + 9, v6 !w
  store.1 v0 + 10, v5 !w
  store.1 v0 + 11, v1 !w
  ret v0
}
func @fields sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.2 v1 + 0 !w
  v3: i64 = load.2s v1 + 2 !w
  store.2 v0 + 0, v2 !w
  store.2 v0 + 2, v3 !w
  ret v0
}
func @overlaps sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4 v1 + 0 !w
  store.4 v0 + 0, v2 !w
  v3: i64 = load.4 v1 + 4 !w
  store.4 v0 + 4, v3 !w
  ret v0
}
func @moved sysv (int, f64) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = param float 0
  v2: i64 = bitcast v1
  v3: f32 = bitcast v2
  v4: i64 = const 32
  v5: i64 = shr v2, v4
  v6: f32 = bitcast v5
  v7: f32 = load.4 v0 + 4 !w
  v8: f32 = fadd v7, v3
  store.4 v0 + 0, v8 !w
  v9: f32 = load.4 v0 + 0 !w
  v10: f32 = fadd v9, v6
  store.4 v0 + 4, v10 !w
  ret v0
}
func @lone sysv (f64) -> (float) {
b0: ; entry
  v0: f64 = param float 0
  v1: i64 = bitcast v0
  v2: f32 = bitcast v1
  v3: i64 = const 32
  v4: i64 = shr v1, v3
  v5: f32 = bitcast v4
  v6: f32 = fadd v2, v5
  ret v6
}
func @unlikepair sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = add v0, v1
  v4: i64 = zext32 v3
  v5: i64 = xor v0, v1
  v6: i64 = shl v5, v2
  v7: i64 = or v4, v6
  ret v7
}
func @knownfloats sysv (int, int, f32, f32) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = param float 0
  v3: f32 = param float 1
  v4: f32 = load.4 v1 + 0 !w
  v5: f32 = load.4 v1 + 4 !w
  v6: f32 = load.4 v1 + 8 !w
  v7: f32 = load.4 v1 + 12 !w
  v8: i64 = bitcast v2
  v9: i64 = const 2147483648
  v10: i64 = xor v8, v9
  v11: f32 = bitcast v10
  v12: f32 = const 0x3f800000
  v13: f32 = fmul v4, v2
  v14: f32 = fmul v5, v11
  v15: f32 = fmul v6, v3
  v16: f32 = fmul v7, v12
  store.4 v0 + 0, v13 !w
  store.4 v0 + 4, v14 !w
  store.4 v0 + 8, v15 !w
  store.4 v0 + 12, v16 !w
  ret
}
func @floatandint sysv (int, f32, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: i64 = param int 1
  store.4 v0 + 0, v1 !w
  store.4 v0 + 4, v2 !w
  v3: i64 = const 7
  store.4 v0 + 8, v3 !w
  v4: i64 = const 0
  store.4 v0 + 12, v4 !w
  ret
}
func @filledanew sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: v128 = load.16 v1 + 0 !w
  v4: i64 = const 0
  v5: i64 = const 1
  v6: i64 = const 4
  br b1
b1:
  v7: v128 = phi [b0: v3] [b1: v15]
  v8: i64 = phi [b0: v4] [b1: v18]
  v9: i64 = load.4 v1 + 4 !w
  v10: i64 = add v9, v2
  v11: i64 = xor v9, v8
  v12: v128 = vinsert v7, v10, 0, 4
  v13: v128 = vinsert v12, v11, 1, 4
  v14: v128 = vinsert v13, v2, 2, 4
  v15: v128 = vinsert v14, v8, 3, 4
  v16: v128 = vop paddd v15, v15
  store.16 v0 + 0, v16 !w
  v18: i64 = add v8, v5
  v19: i64 = icmp.lt v18, v6
  brif v19, b1, b2
b2:
  ret
}
func @onelaneleft sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: v128 = load.16 v1 + 0 !w
  v4: i64 = const 0
  v5: i64 = const 1
  v6: i64 = const 4
  br b1
b1:
  v7: v128 = phi [b0: v3] [b1: v13]
  v8: i64 = phi [b0: v4] [b1: v15]
  v9: i64 = add v8, v2
  v10: v128 = vop paddd v7, v7
  v11: v128 = vinsert v10, v9, 0, 4
  v12: v128 = vinsert v11, v2, 1, 4
  v13: v128 = vinsert v12, v8, 3, 4
  store.16 v0 + 0, v13 !w
  v15: i64 = add v8, v5
  v16: i64 = icmp.lt v15, v6
  brif v16, b1, b2
b2:
  ret
}
func @highhalfunread sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: v128 = load.16 v0 + 0 !w
  v4: v128 = load.16 v1 + 0 !w
  v5: v128 = vinsert v3, v2, 1, 8
  v6: v128 = vop paddd v5, v4
  v7: v128 = vop punpcklbw v6, v4
  v8: i64 = vextract v7, 1, 8
  ret v8
}
func @highhalfread sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: v128 = load.16 v0 + 0 !w
  v4: v128 = load.16 v1 + 0 !w
  v5: v128 = vinsert v3, v2, 1, 8
  v6: v128 = vop paddd v5, v4
  v7: v128 = vop shufps.228 v4, v6
  v8: i64 = vextract v7, 1, 8
  ret v8
}
func @asitwas sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vop paddd v2, v2
  v4: i64 = vextract v3, 0, 8
  v5: i64 = vextract v3, 1, 8
  v6: v128 = vconst 0x0 0x0
  v7: v128 = vinsert v6, v4, 0, 8
  v8: v128 = vinsert v6, v5, 0, 8
  v9: v128 = vop punpcklqdq v7, v8
  v10: v128 = vop pxor v9, v2
  store.16 v0 + 0, v10 !w
  ret
}
func @otherwayround sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vop paddd v2, v2
  v4: i64 = vextract v3, 0, 8
  v5: i64 = vextract v3, 1, 8
  v6: v128 = vconst 0x0 0x0
  v7: v128 = vinsert v6, v4, 0, 8
  v8: v128 = vinsert v6, v5, 0, 8
  v9: v128 = vop punpcklqdq v8, v7
  v10: v128 = vop pxor v9, v2
  store.16 v0 + 0, v10 !w
  ret
}
func @maskedtofloat sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vconst 0xff000000ff 0xff000000ff
  v4: v128 = vop pand v2, v3
  v5: i64 = vextract v4, 0, 4
  v6: i64 = vextract v4, 1, 4
  v7: i64 = vextract v4, 2, 4
  v8: i64 = vextract v4, 3, 4
  v9: f32 = itof v5
  v10: f32 = itof v6
  v11: f32 = itof v7
  v12: f32 = itof v8
  store.4 v0 + 0, v9 !w
  store.4 v0 + 4, v10 !w
  store.4 v0 + 8, v11 !w
  store.4 v0 + 12, v12 !w
  ret
}
func @wordstofloat sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vconst 0xff000000ff 0xffffffff000000ff
  v4: v128 = vop pand v2, v3
  v5: i64 = vextract v4, 0, 4
  v6: i64 = vextract v4, 1, 4
  v7: i64 = vextract v4, 2, 4
  v8: i64 = vextract v4, 3, 4
  v9: f32 = itof v5
  v10: f32 = itof v6
  v11: f32 = itof v7
  v12: f32 = itof v8
  store.4 v0 + 0, v9 !w
  store.4 v0 + 4, v10 !w
  store.4 v0 + 8, v11 !w
  store.4 v0 + 12, v12 !w
  ret
}
func @changeplaces sysv (int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = load.8 v0 + 0 !w
  v2: i64 = load.8 v0 + 8 !w
  v3: i64 = load.8 v0 + 32 !w
  v4: i64 = load.8 v0 + 40 !w
  store.8 v0 + 0, v3 !w
  store.8 v0 + 8, v4 !w
  store.8 v0 + 32, v1 !w
  store.8 v0 + 40, v2 !w
  ret
}
func @shiftedapart sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: v128 = vconst 0x0 0x0
  v4: v128 = vinsert v3, v1, 0, 8
  v5: v128 = vinsert v4, v2, 1, 8
  store.16 v0 + 32, v5 !w
  v7: v128 = vop pslldq.5 v5
  v8: i64 = vextract v7, 0, 8
  v9: i64 = vextract v7, 1, 8
  v10: v128 = vinsert v3, v8, 0, 8
  v11: v128 = vinsert v10, v9, 1, 8
  store.16 v0 + 0, v11 !w
  ret
}
func @shiftedback sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: v128 = vconst 0x0 0x0
  v4: v128 = vinsert v3, v1, 0, 8
  v5: v128 = vinsert v4, v2, 1, 8
  store.16 v0 + 32, v5 !w
  v7: v128 = vop psrldq.3 v5
  v8: i64 = vextract v7, 0, 8
  v9: i64 = vextract v7, 1, 8
  v10: v128 = vinsert v3, v8, 0, 8
  v11: v128 = vinsert v10, v9, 1, 8
  store.16 v0 + 0, v11 !w
  ret
}
func @arms sysv (int, f32, f32, f32) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: f32 = param float 1
  v3: f32 = param float 2
  v4: i64 = const 1
  v5: i64 = load.4s v0 + 64 !w
  brif v5, b1, b2
b1:
  v10: f32 = fmul v1, v3
  v11: f32 = fmul v2, v3
  v12: f32 = fadd v1, v2
  v13: f32 = fsub v1, v2
  br b3
b2:
  v20: f32 = load.4 v0 + 16 !w
  v21: f32 = load.4 v0 + 20 !w
  v22: f32 = load.4 v0 + 24 !w
  v23: f32 = load.4 v0 + 28 !w
  br b3
b3:
  v30: f32 = phi [b1: v10] [b2: v20]
  v31: f32 = phi [b1: v11] [b2: v21]
  v32: f32 = phi [b1: v12] [b2: v22]
  v33: f32 = phi [b1: v13] [b2: v23]
  store.4 v0 + 0, v30 !w
  store.4 v0 + 4, v31 !w
  store.4 v0 + 8, v32 !w
  store.4 v0 + 12, v33 !w
  ret
}
func @armsread sysv (int, f32, f32, f32) -> (float) {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: f32 = param float 1
  v3: f32 = param float 2
  v5: i64 = load.4s v0 + 64 !w
  brif v5, b1, b2
b1:
  v10: f32 = fmul v1, v3
  v11: f32 = fmul v2, v3
  v12: f32 = fadd v1, v2
  v13: f32 = fsub v1, v2
  br b3
b2:
  v20: f32 = load.4 v0 + 16 !w
  v21: f32 = load.4 v0 + 20 !w
  v22: f32 = load.4 v0 + 24 !w
  v23: f32 = load.4 v0 + 28 !w
  br b3
b3:
  v30: f32 = phi [b1: v10] [b2: v20]
  v31: f32 = phi [b1: v11] [b2: v21]
  v32: f32 = phi [b1: v12] [b2: v22]
  v33: f32 = phi [b1: v13] [b2: v23]
  store.4 v0 + 0, v30 !w
  store.4 v0 + 4, v31 !w
  store.4 v0 + 8, v32 !w
  store.4 v0 + 12, v33 !w
  ret v33
}
func @armswords sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v5: i64 = load.4s v0 + 64 !w
  brif v5, b1, b2
b1:
  v10: i64 = mul v1, v2
  v11: i64 = sub v1, v2
  v12: i64 = xor v1, v2
  v13: i64 = or v1, v2
  br b3
b2:
  v20: i64 = load.4s v0 + 16 !w
  v21: i64 = load.4s v0 + 24 !w
  v22: i64 = load.4s v0 + 32 !w
  v23: i64 = load.4s v0 + 40 !w
  br b3
b3:
  v30: i64 = phi [b1: v10] [b2: v20]
  v31: i64 = phi [b1: v11] [b2: v21]
  v32: i64 = phi [b1: v12] [b2: v22]
  v33: i64 = phi [b1: v13] [b2: v23]
  store.4 v0 + 0, v30 !w
  store.4 v0 + 4, v31 !w
  store.4 v0 + 8, v32 !w
  store.4 v0 + 12, v33 !w
  ret
}
func @turnsaround sysv (int, f32) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: f32 = param float 0
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 5
  v10: f32 = load.4 v0 + 16 !w
  v11: f32 = load.4 v0 + 20 !w
  v12: f32 = load.4 v0 + 24 !w
  v13: f32 = load.4 v0 + 28 !w
  br b1
b1:
  v20: i64 = phi [b0: v2] [b2: v21]
  v30: f32 = phi [b0: v10] [b2: v40]
  v31: f32 = phi [b0: v11] [b2: v31]
  v32: f32 = phi [b0: v12] [b2: v42]
  v33: f32 = phi [b0: v13] [b2: v43]
  store.4 v0 + 0, v30 !w
  store.4 v0 + 4, v31 !w
  store.4 v0 + 8, v32 !w
  store.4 v0 + 12, v33 !w
  v21: i64 = add v20, v3
  v22: i64 = icmp.ult v21, v4
  brif v22, b2, b3
b2:
  v40: f32 = load.4 v0 + 32 !w
  v42: f32 = load.4 v0 + 40 !w
  v43: f32 = load.4 v0 + 44 !w
  br b1
b3:
  ret
}
func @neutral sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vconst 0x0 0x0
  v4: v128 = vconst 0x8000000080000000 0x8000000080000000
  v5: v128 = vconst 0x3f8000003f800000 0x3f8000003f800000
  v6: v128 = vconst 0x3ff0000000000000 0x3ff0000000000000
  v7: v128 = vconst 0x8000000000000000 0x8000000000000000
  v10: v128 = vop subps v2, v3
  store.16 v0 + 0, v10 !w
  v11: v128 = vop addps v2, v4
  store.16 v0 + 16, v11 !w
  v12: v128 = vop addps v4, v2
  store.16 v0 + 32, v12 !w
  v13: v128 = vop mulps v2, v5
  store.16 v0 + 48, v13 !w
  v14: v128 = vop mulps v5, v2
  store.16 v0 + 64, v14 !w
  v15: v128 = vop divps v2, v5
  store.16 v0 + 80, v15 !w
  v16: v128 = vop subpd v2, v3
  store.16 v0 + 96, v16 !w
  v17: v128 = vop mulpd v6, v2
  store.16 v0 + 112, v17 !w
  v18: v128 = vop addpd v2, v7
  store.16 v0 + 128, v18 !w
  ret
}
func @notneutral sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vconst 0x0 0x0
  v4: v128 = vconst 0x8000000080000000 0x8000000080000000
  v5: v128 = vconst 0x3f8000003f800000 0x3f8000003f800000
  v6: v128 = vconst 0x0 0x8000000000000000
  v7: v128 = vconst 0x3f8000003f800000 0x400000003f800000
  v10: v128 = vop subps v2, v4
  store.16 v0 + 0, v10 !w
  v11: v128 = vop addps v2, v3
  store.16 v0 + 16, v11 !w
  v12: v128 = vop subps v3, v2
  store.16 v0 + 32, v12 !w
  v13: v128 = vop divps v5, v2
  store.16 v0 + 48, v13 !w
  v14: v128 = vop subps v2, v6
  store.16 v0 + 64, v14 !w
  v15: v128 = vop mulps v2, v7
  store.16 v0 + 80, v15 !w
  v16: v128 = vop mulpd v2, v5
  store.16 v0 + 96, v16 !w
  v17: v128 = vop addpd v2, v4
  store.16 v0 + 112, v17 !w
  ret
}
func @floatmasks sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = load.16 v1 + 16 !w
  v4: v128 = vconst 0x0 0x0
  v5: v128 = vconst 0x3f8000003f800000 0x3f8000003f800000
  v6: v128 = vconst 0xffffffffffffffff 0xffffffffffffffff
  v10: v128 = vop cmpps.1 v2, v3
  v11: v128 = vop andnps v10, v4
  v12: v128 = vop andps v10, v5
  v13: v128 = vop orps v12, v11
  store.16 v0 + 0, v13 !w
  v14: v128 = vop andps v2, v6
  store.16 v0 + 16, v14 !w
  v15: v128 = vop xorpd v2, v4
  store.16 v0 + 32, v15 !w
  v16: v128 = vop andnpd v6, v2
  store.16 v0 + 48, v16 !w
  v17: v128 = vop andnps v4, v2
  store.16 v0 + 64, v17 !w
  v18: v128 = vop xorps v2, v6
  store.16 v0 + 80, v18 !w
  ret
}
func @indices sysv (int, int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = param int 3
  v4: v128 = vconst 0x0 0x0
  v5: v128 = vconst 0xff000000ff 0xff000000ff
  v6: i64 = add v1, v2
  v7: i64 = add v6, v3
  v8: i64 = load.8 v7 + 0 !w
  v9: i64 = load.8 v7 + 8 !w
  v10: v128 = vinsert v4, v8, 0, 8
  v11: v128 = vinsert v10, v9, 1, 8
  v12: v128 = vop pand v11, v5
  store.16 v0 + 0, v12 !w
  v20: i64 = load.8 v6 + v3*2 + 16 !w
  v21: i64 = load.8 v6 + v3*2 + 24 !w
  v22: v128 = vinsert v4, v20, 0, 8
  v23: v128 = vinsert v22, v21, 1, 8
  v24: v128 = vop pand v23, v5
  store.16 v0 + 16, v24 !w
  ret
}
func @otherindices sysv (int, int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = param int 3
  v4: v128 = vconst 0x0 0x0
  v5: v128 = vconst 0xff000000ff 0xff000000ff
  v6: i64 = add v1, v2
  v7: i64 = add v6, v3
  v8: i64 = load.8 v7 + 0 !w
  v9: i64 = load.8 v6 + v2*1 + 8 !w
  v10: v128 = vinsert v4, v8, 0, 8
  v11: v128 = vinsert v10, v9, 1, 8
  v12: v128 = vop pand v11, v5
  store.16 v0 + 0, v12 !w
  v20: i64 = load.8 v6 + v3*2 + 16 !w
  v21: i64 = load.8 v6 + v3*1 + 24 !w
  v22: v128 = vinsert v4, v20, 0, 8
  v23: v128 = vinsert v22, v21, 1, 8
  v24: v128 = vop pand v23, v5
  store.16 v0 + 16, v24 !w
  ret
}

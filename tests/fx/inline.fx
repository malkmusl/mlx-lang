func @add3 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = const 3
  v4: i64 = add v2, v3
  ret v4
}
func @pick sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  ret v1
b2:
  v2: i64 = const 1
  v3: i64 = add v0, v2
  ret v3
}
func @put sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  ret
}
func @local sysv (int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  store.8 v1 + 0, v0 !w
  call @ext sysv (v1) -> none
  v2: i64 = load.8 v1 + 0 !w
  ret v2
}
func @sum sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 0
  br b1
b1:
  v2: i64 = phi [b0: v1] [b2: v6]
  v3: i64 = phi [b0: v1] [b2: v5]
  v4: i64 = icmp.ult v2, v0
  brif v4, b2, b3
b2:
  v5: i64 = add v3, v2
  v7: i64 = const 1
  v6: i64 = add v2, v7
  br b1
b3:
  ret v3
}
func @pair sysv (int, int) -> (int, int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = sub v0, v1
  ret v2, v3
}
func @scale sysv (f64, int) -> (float) {
b0: ; entry
  v0: f64 = param float 0
  v1: i64 = param int 0
  v2: f64 = bitcast v1
  v3: f64 = fmul v0, v2
  ret v3
}
func @never sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  store.8 v0 + 0, v0 !w
  trap 0
}
func @fact sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  brif v0, b1, b2
b1:
  v1: i64 = const 1
  v2: i64 = sub v0, v1
  v3: i64 = call @fact sysv (v2) -> int
  v4: i64 = mul v3, v0
  ret v4
b2:
  v5: i64 = const 1
  ret v5
}
func @outer sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = call @add3 sysv (v0, v0) -> int
  v2: i64 = call @pick sysv (v1, v0) -> int
  ret v2
}
func @kept sysv (int, int) -> (int) noinline {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  ret v2
}
func @big sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = xor v2, v1
  v4: i64 = add v3, v1
  v5: i64 = xor v4, v1
  v6: i64 = add v5, v1
  v7: i64 = xor v6, v1
  v8: i64 = add v7, v1
  v9: i64 = xor v8, v1
  v10: i64 = add v9, v1
  v11: i64 = xor v10, v1
  v12: i64 = add v11, v1
  v13: i64 = xor v12, v1
  v14: i64 = add v13, v1
  v15: i64 = xor v14, v1
  v16: i64 = add v15, v1
  v17: i64 = xor v16, v1
  v18: i64 = add v17, v1
  v19: i64 = xor v18, v1
  v20: i64 = add v19, v1
  v21: i64 = xor v20, v1
  v22: i64 = add v21, v1
  v23: i64 = xor v22, v1
  v24: i64 = add v23, v1
  v25: i64 = xor v24, v1
  v26: i64 = add v25, v1
  v27: i64 = xor v26, v1
  v28: i64 = add v27, v1
  v29: i64 = xor v28, v1
  v30: i64 = add v29, v1
  v31: i64 = xor v30, v1
  v32: i64 = add v31, v1
  v33: i64 = xor v32, v1
  v34: i64 = add v33, v1
  v35: i64 = xor v34, v1
  v36: i64 = add v35, v1
  v37: i64 = xor v36, v1
  v38: i64 = add v37, v1
  v39: i64 = xor v38, v1
  v40: i64 = add v39, v1
  v41: i64 = xor v40, v1
  v42: i64 = add v41, v1
  v43: i64 = xor v42, v1
  v44: i64 = add v43, v1
  v45: i64 = xor v44, v1
  v46: i64 = add v45, v1
  v47: i64 = xor v46, v1
  v48: i64 = add v47, v1
  v49: i64 = xor v48, v1
  v50: i64 = add v49, v1
  v51: i64 = xor v50, v1
  v52: i64 = add v51, v1
  v53: i64 = xor v52, v1
  v54: i64 = add v53, v1
  v55: i64 = xor v54, v1
  v56: i64 = add v55, v1
  v57: i64 = xor v56, v1
  v58: i64 = add v57, v1
  v59: i64 = xor v58, v1
  v60: i64 = add v59, v1
  v61: i64 = xor v60, v1
  ret v61
}
func @mid sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = xor v2, v1
  v4: i64 = add v3, v1
  v5: i64 = xor v4, v1
  v6: i64 = add v5, v1
  v7: i64 = xor v6, v1
  v8: i64 = add v7, v1
  v9: i64 = xor v8, v1
  v10: i64 = add v9, v1
  v11: i64 = xor v10, v1
  v12: i64 = add v11, v1
  v13: i64 = xor v12, v1
  v14: i64 = add v13, v1
  v15: i64 = xor v14, v1
  v16: i64 = add v15, v1
  v17: i64 = xor v16, v1
  v18: i64 = add v17, v1
  v19: i64 = xor v18, v1
  v20: i64 = add v19, v1
  v21: i64 = xor v20, v1
  ret v21
}
func @c_simple sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @add3 sysv (v0, v1) -> int
  v3: i64 = mul v2, v1
  ret v3
}
func @c_pick sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = xor v0, v1
  v3: i64 = call @pick sysv (v2, v1) -> int
  v4: i64 = add v3, v2
  brif v4, b1, b2
b1:
  v5: i64 = call @pick sysv (v1, v4) -> int
  ret v5
b2:
  ret v4
}
func @c_put sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  call @put sysv (v2, v0) -> none
  v3: i64 = load.8 v2 + 0 !w
  ret v3
}
func @c_local sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  v3: i64 = call @local sysv (v0) -> int
  v4: i64 = call @local sysv (v3) -> int
  v5: i64 = load.8 v2 + 0 !w
  v6: i64 = add v4, v5
  ret v6
}
func @c_sum sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 15
  v3: i64 = and v0, v2
  br b1
b1:
  v4: i64 = phi [b0: v3] [b2: v8]
  v5: i64 = phi [b0: v1] [b2: v7]
  brif v4, b2, b3
b2:
  v6: i64 = call @sum sysv (v4) -> int
  v7: i64 = add v5, v6
  v9: i64 = const 1
  v8: i64 = sub v4, v9
  br b1
b3:
  ret v5
}
func @c_pair sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: tuple = call @pair sysv (v0, v1) -> (int, int)
  v3: i64 = proj v2, 0
  v4: i64 = proj v2, 1
  v5: i64 = mul v3, v4
  ret v5
}
func @c_scale sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f64 = bitcast v0
  v3: f64 = call @scale sysv (v2, v1) -> float
  v4: i64 = bitcast v3
  ret v4
}
func @c_never sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = and v0, v2
  brif v3, b1, b2
b1:
  v4: i64 = call @never sysv (v1) -> int
  ret v4
b2:
  ret v1
}
func @c_fact sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  v3: i64 = and v0, v2
  v4: i64 = call @fact sysv (v3) -> int
  ret v4
}
func @c_outer sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @outer sysv (v1) -> int
  v3: i64 = add v2, v0
  ret v3
}
func @c_kept sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @kept sysv (v0, v1) -> int
  v3: i64 = call @big sysv (v2, v1) -> int
  v4: i64 = call @add3 sysv (v3) -> int
  v5: f64 = bitcast v4
  v6: i64 = call @add3 sysv (v5, v0) -> int
  v7: i64 = call @add3 sysv (v6, v0) -> int noinline
  ret v7
}
func @c_cold sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @mid sysv (v0, v1) -> int
  brif v2, b1, b2 likely
b1:
  ret v2
b2:
  v3: i64 = call @mid sysv (v1, v0) -> int
  store.8 v0 + 0, v3 !w
  trap 0
}
func @stacked sysv (int, f64) -> (int) {
  obj o0 24 align 8 words 0 escapes incoming pinned frame -16
  obj o1 4 align 4 words 0 escapes incoming pinned frame -44
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = param float 0
  v2: i64 = oaddr o0 + 0
  v3: i64 = load.8 v2 + 0 !w
  v4: i64 = load.8 v2 + 16 !w
  store.8 v2 + 8, v0 !w
  v5: i64 = load.8 v2 + 8 !w
  v6: i64 = oaddr o1 + 0
  v7: i64 = load.4 v6 + 0 !w
  v8: i64 = sub v3, v4
  v9: i64 = add v8, v5
  v10: i64 = xor v9, v7
  v11: i64 = bitcast v1
  v12: i64 = add v10, v11
  ret v12
}
func @narrow sysv (f32) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f64 = fext v0
  ret v1
}
func @c_stacked sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: f64 = bitcast v0
  v4: i64 = call @stacked sysv (v0, v3, v2, v2, v2, v2, v2, v1, v0, v0, v1) -> int
  v5: i64 = call @stacked sysv (v4, v3, v2, v2, v2, v2, v2, v0, v4, v1) -> int
  ret v5
}
func @c_unread sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  call @add3 sysv (v0, v1) -> none
  call @pick sysv (v0, v1) -> none
  call @pair sysv (v0, v1) -> none
  v2: i64 = call @put sysv (v0, v1) -> int
  v3: i64 = add v2, v0
  ret v3
}
func @c_narrow sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = bitcast v0
  v2: f64 = call @narrow sysv (v1) -> float
  v3: i64 = bitcast v2
  ret v3
}
func @single sysv (int, int) -> (int) once {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = xor v2, v1
  v4: i64 = add v3, v1
  v5: i64 = xor v4, v1
  v6: i64 = add v5, v1
  v7: i64 = xor v6, v1
  v8: i64 = add v7, v1
  v9: i64 = xor v8, v1
  v10: i64 = add v9, v1
  v11: i64 = xor v10, v1
  v12: i64 = add v11, v1
  v13: i64 = xor v12, v1
  v14: i64 = add v13, v1
  v15: i64 = xor v14, v1
  v16: i64 = add v15, v1
  v17: i64 = xor v16, v1
  v18: i64 = add v17, v1
  v19: i64 = xor v18, v1
  v20: i64 = add v19, v1
  v21: i64 = xor v20, v1
  v22: i64 = add v21, v1
  v23: i64 = xor v22, v1
  v24: i64 = add v23, v1
  v25: i64 = xor v24, v1
  v26: i64 = add v25, v1
  v27: i64 = xor v26, v1
  v28: i64 = add v27, v1
  v29: i64 = xor v28, v1
  v30: i64 = add v29, v1
  v31: i64 = xor v30, v1
  v32: i64 = add v31, v1
  v33: i64 = xor v32, v1
  v34: i64 = add v33, v1
  v35: i64 = xor v34, v1
  v36: i64 = add v35, v1
  v37: i64 = xor v36, v1
  v38: i64 = add v37, v1
  v39: i64 = xor v38, v1
  v40: i64 = add v39, v1
  v41: i64 = xor v40, v1
  v42: i64 = add v41, v1
  v43: i64 = xor v42, v1
  v44: i64 = add v43, v1
  v45: i64 = xor v44, v1
  v46: i64 = add v45, v1
  v47: i64 = xor v46, v1
  v48: i64 = add v47, v1
  v49: i64 = xor v48, v1
  v50: i64 = add v49, v1
  v51: i64 = xor v50, v1
  v52: i64 = add v51, v1
  v53: i64 = xor v52, v1
  v54: i64 = add v53, v1
  v55: i64 = xor v54, v1
  v56: i64 = add v55, v1
  v57: i64 = xor v56, v1
  v58: i64 = add v57, v1
  v59: i64 = xor v58, v1
  v60: i64 = add v59, v1
  v61: i64 = xor v60, v1
  ret v61
}
func @c_single sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @single sysv (v0, v1) -> int
  ret v2
}
func @c_trapped sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  v3: i64 = and v0, v2
  brif v3, b1, b2
b1:
  ret v1
b2:
  v4: i64 = call @mid sysv (v1, v0) -> int
  brif v4, b3, b4
b3:
  store.8 v0 + 0, v4 !w
  br b5
b4:
  br b5
b5:
  trap 0
}
func @stays sysv (int, int) -> () noinline {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  v2: i64 = call @report sysv (v1) -> int
  trap 0
}
func @c_stays sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 5
  v3: i64 = icmp.lt v1, v2
  brif v3, b1, b2
b1:
  v4: i64 = load.8 v0 + v1*8 + 0 !w
  ret v4
b2:
  call @stays sysv (v0, v1) -> none
  store.8 v0 + 8, v1 !w
  v5: i64 = call @report sysv (v0) -> int
  br b1
}
func @c_maystay sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @unknown sysv (v0, v1) -> int
  store.8 v0 + 8, v2 !w
  ret v1
}
func @modes sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 1
  v4: i64 = icmp.eq v1, v3
  brif v4, b1, b2
b1:
  v5: i64 = add v0, v2
  v6: i64 = add v5, v2
  ret v6
b2:
  v7: i64 = const 2
  v8: i64 = icmp.eq v1, v7
  brif v8, b3, b4
b3:
  v9: i64 = xor v0, v2
  v10: i64 = add v9, v2
  v11: i64 = xor v10, v2
  v12: i64 = add v11, v2
  v13: i64 = xor v12, v2
  v14: i64 = add v13, v2
  v15: i64 = xor v14, v2
  v16: i64 = add v15, v2
  v17: i64 = xor v16, v2
  v18: i64 = add v17, v2
  v19: i64 = xor v18, v2
  v20: i64 = add v19, v2
  v21: i64 = xor v20, v2
  v22: i64 = add v21, v2
  v23: i64 = xor v22, v2
  v24: i64 = add v23, v2
  v25: i64 = xor v24, v2
  v26: i64 = add v25, v2
  v27: i64 = xor v26, v2
  v28: i64 = add v27, v2
  v29: i64 = xor v28, v2
  v30: i64 = add v29, v2
  v31: i64 = xor v30, v2
  v32: i64 = add v31, v2
  v33: i64 = xor v32, v2
  v34: i64 = add v33, v2
  v35: i64 = xor v34, v2
  v36: i64 = add v35, v2
  v37: i64 = xor v36, v2
  v38: i64 = add v37, v2
  ret v38
b4:
  v39: i64 = add v0, v2
  v40: i64 = sub v39, v2
  v41: i64 = xor v40, v2
  v42: i64 = add v41, v2
  v43: i64 = sub v42, v2
  v44: i64 = xor v43, v2
  v45: i64 = add v44, v2
  v46: i64 = sub v45, v2
  v47: i64 = xor v46, v2
  v48: i64 = add v47, v2
  v49: i64 = sub v48, v2
  v50: i64 = xor v49, v2
  v51: i64 = add v50, v2
  v52: i64 = sub v51, v2
  v53: i64 = xor v52, v2
  v54: i64 = add v53, v2
  v55: i64 = sub v54, v2
  v56: i64 = xor v55, v2
  v57: i64 = add v56, v2
  v58: i64 = sub v57, v2
  v59: i64 = xor v58, v2
  v60: i64 = add v59, v2
  v61: i64 = sub v60, v2
  v62: i64 = xor v61, v2
  v63: i64 = add v62, v2
  v64: i64 = sub v63, v2
  v65: i64 = xor v64, v2
  v66: i64 = add v65, v2
  v67: i64 = sub v66, v2
  v68: i64 = xor v67, v2
  ret v68
}
func @c_mode_small sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = call @modes sysv (v0, v2, v1) -> int
  ret v3
}
func @c_mode_large sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2
  v3: i64 = call @modes sysv (v0, v2, v1) -> int
  ret v3
}
func @c_mode_any sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v3: i64 = call @modes sysv (v0, v1, v1) -> int
  ret v3
}
func @rounds sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = icmp.eq v1, v2
  brif v3, b3, b1
b1:
  v4: i64 = phi [b0.1: v0] [b1: v50]
  v5: i64 = phi [b0.1: v1] [b1: v52]
  v6: i64 = add v4, v5
  v7: i64 = xor v6, v5
  v8: i64 = sub v7, v5
  v9: i64 = add v8, v5
  v10: i64 = xor v9, v5
  v11: i64 = sub v10, v5
  v12: i64 = add v11, v5
  v13: i64 = xor v12, v5
  v14: i64 = sub v13, v5
  v15: i64 = add v14, v5
  v16: i64 = xor v15, v5
  v17: i64 = sub v16, v5
  v18: i64 = add v17, v5
  v19: i64 = xor v18, v5
  v20: i64 = sub v19, v5
  v21: i64 = add v20, v5
  v22: i64 = xor v21, v5
  v23: i64 = sub v22, v5
  v24: i64 = add v23, v5
  v25: i64 = xor v24, v5
  v26: i64 = sub v25, v5
  v27: i64 = add v26, v5
  v28: i64 = xor v27, v5
  v29: i64 = sub v28, v5
  v30: i64 = add v29, v5
  v31: i64 = xor v30, v5
  v32: i64 = sub v31, v5
  v33: i64 = add v32, v5
  v34: i64 = xor v33, v5
  v35: i64 = sub v34, v5
  v36: i64 = add v35, v5
  v37: i64 = xor v36, v5
  v38: i64 = sub v37, v5
  v39: i64 = add v38, v5
  v40: i64 = xor v39, v5
  v41: i64 = sub v40, v5
  v42: i64 = add v41, v5
  v43: i64 = xor v42, v5
  v44: i64 = sub v43, v5
  v45: i64 = add v44, v5
  v46: i64 = xor v45, v5
  v47: i64 = sub v46, v5
  v48: i64 = add v47, v5
  v49: i64 = xor v48, v5
  v50: i64 = sub v49, v5
  v51: i64 = const 1
  v52: i64 = sub v5, v51
  v53: i64 = icmp.ne v52, v2
  brif v53, b1, b2
b2:
  ret v50
b3:
  ret v2
}
func @c_rounds_none sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = call @rounds sysv (v0, v2) -> int
  v4: i64 = add v3, v1
  ret v4
}
func @c_rounds_nine sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 9
  v3: i64 = call @rounds sysv (v0, v2) -> int
  ret v3
}

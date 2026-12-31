func @fold sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 6
  v3: i64 = const 7
  v4: i64 = mul v2, v3
  v5: i64 = add v0, v4
  v6: i64 = const -42
  v7: i64 = add v5, v6
  ret v7
}
func @divs sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = sdiv v0, v2
  v4: i64 = udiv v0, v2
  v5: i64 = srem v0, v2
  v6: i64 = urem v0, v2
  v7: i64 = const 0
  v8: i64 = sdiv v0, v7
  v9: i64 = const -1
  v10: i64 = sdiv v0, v9
  v11: i64 = const 7
  v12: i64 = sdiv v0, v11
  v13: i64 = add v3, v4
  v14: i64 = add v13, v5
  v15: i64 = add v14, v6
  v16: i64 = add v15, v8
  v17: i64 = add v16, v10
  v18: i64 = add v17, v12
  ret v18
}
func @ext sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v0
  v3: i64 = sext32 v2
  v4: i64 = zext8 v1
  v5: i64 = sext32 v4
  v6: i64 = icmp.lt v3, v5
  v7: i64 = zext8 v6
  v8: i64 = const 0
  v9: i64 = icmp.ne v7, v8
  v10: i64 = sext8 v2
  v11: i64 = add v9, v10
  ret v11
}
func @branch sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = icmp.eq v0, v2
  brif v3, b1, b2
b1:
  ret v1
b2:
  ret v0
}
func @shifts sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = shl v0, v2
  v4: i64 = sar v3, v2
  v5: i64 = shr v3, v2
  v6: i64 = const 64
  v7: i64 = shl v0, v6
  v8: i64 = add v4, v5
  v9: i64 = add v8, v7
  ret v9
}
func @direct sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = gaddr $1 + 0
  v3: i64 = call v2 sysv (v0, v1) -> int
  ret v3
}
func @data sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = gaddr $2 + 0
  v3: i64 = call v2 sysv (v0, v1) -> int
  ret v3
}
func @behind sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = gaddr $1 + 4
  v3: i64 = call v2 sysv (v0, v1) -> int
  ret v3
}
func @classes sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1065353216
  v3: f32 = bitcast v2
  store.4 v0 + 0, v3 !w
  v4: i64 = zext32 v1
  v5: f32 = bitcast v4
  v6: i64 = const 545460846592
  v7: i64 = or v1, v6
  v8: f32 = bitcast v7
  v9: f32 = fadd v5, v8
  store.4 v0 + 4, v9 !w
  v10: f64 = bitcast v1
  v11: i64 = bitcast v10
  v12: i64 = const 3
  v13: f64 = itof v12
  store.8 v0 + 8, v13 !w
  v14: i64 = const -96
  v15: f32 = itof v14
  store.4 v0 + 16, v15 !w
  ret v11
}
func @rounded sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 16777217
  v3: f32 = itof v2
  store.4 v0 + 0, v3 !w
  v4: f32 = bitcast v1
  v5: i64 = bitcast v4
  ret v5
}
func @narrowed sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v0
  v3: i64 = zext32 v1
  v4: i64 = add v2, v3
  v5: i64 = sext32 v4
  v6: i64 = const 4294967295
  v7: i64 = mul v3, v6
  v8: i64 = zext32 v7
  v9: i64 = const 5
  v10: i64 = shl v2, v9
  v11: i64 = zext8 v10
  v12: i64 = add v5, v8
  v13: i64 = xor v12, v11
  ret v13
}
func @wide sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v0
  v3: i64 = zext32 v1
  v4: i64 = add v2, v3
  v5: i64 = sext32 v4
  v6: i64 = shr v2, v3
  v7: i64 = zext32 v6
  v8: i64 = zext8 v1
  v9: i64 = add v2, v8
  v10: i64 = zext32 v9
  v11: i64 = xor v4, v5
  v12: i64 = add v7, v10
  v13: i64 = xor v11, v12
  ret v13
}
func @known_load sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v3: i64 = gaddr $1002 + 0
  v4: i64 = load.2s v3 + 14 !c
  v5: i64 = load.8 v3 + 9 !c
  v6: i64 = load.8 v3 + v0 + 0 !c
  v7: i64 = gaddr $1004 + 0
  v8: i64 = load.8 v7 + 0 !w
  v1: i64 = gaddr $1000 + 1
  v2: i64 = load.4 v1 + 3 !c
  v9: i64 = add v2, v4
  v10: i64 = add v9, v5
  v11: i64 = add v10, v6
  v12: i64 = add v11, v8
  ret v12
}
func @low_of_word sysv (int, int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = param int 3
  v4: i64 = const 32
  v5: i64 = zext32 v0
  v6: i64 = shl v1, v4
  v7: i64 = or v5, v6
  v8: i64 = zext32 v2
  v9: i64 = shl v3, v4
  v10: i64 = or v9, v8
  v11: i64 = sub v7, v10
  v12: i64 = sext32 v11
  ret v12
}
func @low_of_other sysv (int, int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = param int 3
  v4: i64 = const 31
  v5: i64 = zext32 v0
  v6: i64 = shl v1, v4
  v7: i64 = or v5, v6
  v8: i64 = sub v7, v2
  v9: i64 = sext32 v8
  ret v9
}
func @two_parts sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = zext32 v2
  v4: i64 = const 1095216660480
  v5: i64 = and v2, v4
  v6: i64 = or v3, v5
  v7: i64 = zext8 v1
  v8: i64 = and v1, v4
  v9: i64 = xor v7, v8
  v10: i64 = const 511
  v11: i64 = and v1, v10
  v12: i64 = xor v7, v11
  v13: i64 = const -256
  v14: i64 = and v1, v13
  v15: i64 = or v7, v14
  v16: i64 = and v0, v13
  v17: i64 = or v7, v16
  v18: i64 = call @use sysv (v6, v9, v12, v15, v17) -> int
  ret v18
}
func @atomic_difference sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2
  v3: i64 = armw.4.5 sub v0 + 0, v2 !w
  v4: i64 = armw.4.5 sub v0 + 4, v1 !w
  v5: i64 = armw.4.5 xchg v0 + 8, v2 !w
  v6: i64 = add v3, v4
  v7: i64 = add v6, v5
  ret v7
}
; Two places a constant apart: how far, and whether they are one.
func @places_apart sysv (int) -> (int) {
  obj o0 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 24
  v2: i64 = const -8
  v3: i64 = add v0, v1
  v4: i64 = add v0, v2
  v5: i64 = sub v3, v4
  v6: i64 = gaddr $1000 + 9
  v7: i64 = gaddr $1000 + 2
  v8: i64 = add v6, v1
  v9: i64 = sub v7, v8
  v10: i64 = icmp.eq v3, v4
  v11: i64 = oaddr o0 + 24
  v12: i64 = oaddr o0 + 0
  v13: i64 = add v12, v1
  v14: i64 = icmp.ne v13, v11
  v15: i64 = icmp.eq v0, v3
  store.8 v0 + 0, v5 !w
  store.8 v0 + 8, v9 !w
  store.8 v0 + 16, v10 !w
  store.8 v0 + 24, v14 !w
  ret v15
}
; An object of the frame is no other one, no global and nothing that came
; in with the parameters.
func @strange_places sysv (int, int) -> (int) {
  obj o0 32 align 8 words 0
  obj o1 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 24
  v4: i64 = const 40
  v5: i64 = add v0, v4
  v6: i64 = gaddr $1000 + 0
  v7: i64 = icmp.eq v2, v3
  v8: i64 = icmp.ne v5, v3
  v9: i64 = icmp.eq v6, v2
  store.8 v0 + 0, v7 !w
  store.8 v0 + 8, v8 !w
  store.8 v0 + 16, v9 !w
  ret v1
}
; Not: two symbols, an object's end, what a pointer in memory says, a sum
; with an index, the order of sums that may wrap.
func @places_unknown sysv (int, int) -> (int) {
  obj o0 32 align 8 words 0
  obj o1 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 24
  v2: i64 = add v0, v1
  v3: i64 = icmp.ult v0, v2
  v4: i64 = gaddr $1000 + 0
  v5: i64 = gaddr $1002 + 0
  v6: i64 = icmp.eq v4, v5
  v7: i64 = oaddr o0 + 32
  v8: i64 = oaddr o1 + 0
  v9: i64 = icmp.eq v7, v8
  v10: i64 = load.8 v0 + 0 !w
  v11: i64 = icmp.eq v10, v8
  v12: i64 = param int 1
  v13: i64 = add v0, v12
  v14: i64 = icmp.eq v13, v8
  store.8 v0 + 0, v3 !w
  store.8 v0 + 8, v6 !w
  store.8 v0 + 16, v11 !w
  store.8 v0 + 24, v14 !w
  ret v9
}

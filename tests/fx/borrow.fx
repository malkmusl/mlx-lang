func @grow sysv (int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = load.4 v0 + 12 !w
  v2: i64 = add v1, v1
  store.4 v0 + 12, v2 !w
  v3: i64 = load.8 v0 + 0 !w
  v4: i64 = call @move sysv (v3, v2) -> int
  store.8 v0 + 0, v4 !w
  ret
}
func @growing sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = icmp.eq v0, v2
  brif v3, b1, b2
b1:
  ret
b2:
  v4: i64 = const 8
  v5: i64 = add v0, v4
  store.8 v5 + 0, v1 !w
  call @grow sysv (v0) -> none
  ret
}
func @keeps sysv (int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = gaddr @last + 0
  store.8 v1 + 0, v0 !w
  ret
}
func @back sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 7
  store.4 v0 + 8, v1 !w
  ret v0
}
func @reads sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = add v2, v1
  ret v3
}
func @fixed sysv (int) -> () noinline {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = load.4 v0 + 12 !w
  v2: i64 = add v1, v1
  store.4 v0 + 12, v2 !w
  ret
}
func @apart sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  store.8 v1 + 0, v2 !w
  v3: i64 = load.4 v1 + 4 !w
  v4: i64 = add v3, v3
  store.4 v0 + 4, v4 !w
  ret
}
func @l_vector sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @grow sysv (v1) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @l_nested sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @growing sysv (v1, v3) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v14: i64 = call @reads sysv (v1, v3) -> int
  call @other sysv (v14) -> none
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @l_inside sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  v15: i64 = const 0
  v16: i64 = add v1, v15
  call @grow sysv (v16) -> none
  call @other sysv (v3) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @l_back sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  v15: i64 = call @back sysv (v1) -> int
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @l_twice sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  v16: i64 = const 8
  v17: i64 = add v1, v16
  call @apart sysv (v1, v17) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @l_fails sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @grow sysv (v1) -> none noreturn
  trap 0
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @s_kept sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @keeps sysv (v1) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @s_unknown sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @other sysv (v1) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @s_back sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  v15: i64 = call @back sysv (v1) -> int
  store.8 v15 + 0, v3 !w
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @s_often sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  br b3
b3:
  call @grow sysv (v1) -> none
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @s_stored sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  v14: i64 = gaddr @last + 0
  store.8 v14 + 0, v1 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @grow sysv (v1) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @s_index sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @grow sysv (v1) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v14: i64 = const 1
  v15: i64 = and v0, v14
  store.8 v1 + v15*8 + 0, v0 !w
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}
func @l_fixed sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = const 0
  store.8 v1 + 0, v2 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b4: v4]
  v5: i64 = load.4 v1 + 8 !w
  v6: i64 = load.4 v1 + 12 !w
  v7: i64 = icmp.eq v5, v6
  brif v7, b2, b3 unlikely
b2:
  call @fixed sysv (v1) -> none
  br b3
b3:
  v8: i64 = load.8 v1 + 0 !w
  v9: i64 = load.4 v1 + 8 !w
  store.8 v8 + v9*8 + 0, v3 !w
  v10: i64 = const 1
  v11: i64 = add v9, v10
  store.4 v1 + 8, v11 !w
  v4: i64 = add v3, v10
  v12: i64 = icmp.lt v4, v0
  brif v12, b4, b5
b4:
  br b1
b5:
  v13: i64 = load.4 v1 + 8 !w
  ret v13
}

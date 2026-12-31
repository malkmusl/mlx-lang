func @cse sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = add v1, v0
  v4: i64 = mul v2, v3
  brif v0, b1, b2
b1:
  v5: i64 = add v0, v1
  v6: i64 = sdiv v5, v1
  v7: i64 = sdiv v5, v1
  v8: i64 = add v6, v7
  ret v8
b2:
  v9: i64 = sub v0, v1
  br b3
b3:
  v10: i64 = sub v0, v1
  v11: i64 = add v10, v9
  v12: i64 = add v11, v4
  ret v12
}
func @mem sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4s v0 + 0 !w
  v3: i64 = load.4s v0 + 0 !w
  store.4 v0 + 8, v1 !w
  v4: i64 = load.4s v0 + 0 !w
  v5: i64 = load.4s v0 + 8 !w
  v6: i64 = load.4 v0 + 8 !w
  store.8 v1 + 0, v2 !w
  v7: i64 = load.4s v0 + 0 !w
  call @callee sysv (v0) -> none
  v8: i64 = load.4s v0 + 0 !w
  v9: i64 = add v2, v3
  v10: i64 = add v9, v4
  v11: i64 = add v10, v5
  v12: i64 = add v11, v6
  v13: i64 = add v12, v7
  v14: i64 = add v13, v8
  ret v14
}
func @loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = load.8 v0 + 0 !w
  br b1
b1:
  v4: i64 = phi [b0: v2] [b2: v8]
  v5: i64 = load.8 v0 + 0 !w
  v6: i64 = icmp.lt v4, v5
  brif v6, b2, b3
b2:
  v7: i64 = const 1
  v8: i64 = add v4, v7
  br b1
b3:
  v9: i64 = load.8 v0 + 0 !w
  v10: i64 = add v9, v3
  ret v10
}
func @loopw sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = load.8 v0 + 0 !w
  br b1
b1:
  v4: i64 = phi [b0: v2] [b2: v8]
  v5: i64 = load.8 v0 + 0 !w
  v6: i64 = icmp.lt v4, v5
  brif v6, b2, b3
b2:
  v7: i64 = const 1
  v8: i64 = add v4, v7
  store.8 v1 + 0, v8 !w
  br b1
b3:
  v9: i64 = load.8 v0 + 0 !w
  v10: i64 = add v9, v3
  ret v10
}
func @ordered sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  fence 0
  v3: i64 = load.8 v0 + 0 !w
  barrier
  v4: i64 = load.8 v0 + 0 !w
  v5: i64 = aload.8.5 v1 + 0 !w
  v6: i64 = load.8 v0 + 0 !w
  v7: i64 = aload.8.5 v1 + 0 !w
  v8: i64 = aload.8.1 v1 + 8 !w
  v9: i64 = load.8 v0 + 0 !w
  keepalive v0
  keepalive v0
  v10: i64 = add v2, v3
  v11: i64 = add v10, v4
  v12: i64 = add v11, v5
  v13: i64 = add v12, v6
  v14: i64 = add v13, v7
  v15: i64 = add v14, v8
  v16: i64 = add v15, v9
  ret v16
}
func @kept_alive sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  keepalive v0
  v3: i64 = aload.8.1 v1 + 8 !w
  v4: i64 = load.8 v0 + 0 !w
  v5: i64 = add v2, v3
  v6: i64 = add v5, v4
  ret v6
}
func @either sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = add v0, v2
  v4: i64 = add v1, v2
  v5: i64 = load.4s v0 + 8 !w
  v6: i64 = load.4s v1 + 8 !w
  v7: i64 = icmp.lt v5, v6
  v8: i64 = select v7, v3, v4
  v9: i64 = load.4s v8 + 0 !w
  ret v9
}
func @either_one sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = const 7
  v4: i64 = icmp.lt v2, v3
  v5: i64 = select v4, v0, v1
  v6: i64 = load.8 v5 + 0 !w
  ret v6
}
func @either_written sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = load.8 v1 + 0 !w
  v4: i64 = icmp.lt v2, v3
  v5: i64 = select v4, v0, v1
  store.8 v0 + 4, v3 !w
  v6: i64 = load.8 v5 + 0 !w
  ret v6
}
func @either_stored sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.8 v0 + 8 !w
  store.8 v0 + 0, v2 !w
  v4: i64 = const 8
  v5: i64 = add v0, v4
  v6: i64 = select v1, v0, v5
  v7: i64 = load.8 v6 + 0 !w
  v8: i64 = add v7, v3
  ret v8
}
func @either_float sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f32 = load.4 v0 + 0 !w
  v4: f32 = load.4 v1 + 0 !w
  v5: i64 = fcmp.lt v4, v3
  v6: i64 = select v5, v1, v0
  v7: f32 = load.4 v6 + 0 !w
  store.4 v2 + 0, v7 !w
  ret
}
func @either_float_other sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f32 = load.4 v0 + 0 !w
  v4: f32 = load.4 v1 + 0 !w
  v5: f32 = load.4 v1 + 4 !w
  v6: i64 = fcmp.lt v4, v5
  v7: i64 = select v6, v1, v0
  v8: f32 = load.4 v7 + 0 !w
  store.4 v2 + 0, v8 !w
  ret
}
func @copies sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 6
  v4: i64 = const 0
  br b1
b1:
  v5: i64 = phi [b0: v0] [b1: v9]
  v6: i64 = phi [b0: v0] [b1: v10]
  v7: i64 = phi [b0: v4] [b1: v11]
  v8: i64 = phi [b0: v4] [b1: v12]
  v9: i64 = add v5, v2
  v10: i64 = add v6, v2
  v13: i64 = load.1 v5 + 0 !w
  v14: i64 = load.1 v6 + 0 !w
  v15: i64 = add v13, v14
  v11: i64 = add v7, v2
  v12: i64 = add v8, v15
  v16: i64 = icmp.ult v11, v3
  brif v16, b1, b2
b2:
  v17: i64 = add v8, v9
  v18: i64 = add v17, v10
  ret v18
}
func @not_copies sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 6
  v4: i64 = const 0
  v5: i64 = const 2
  br b1
b1:
  v6: i64 = phi [b0: v4] [b1: v9]
  v7: i64 = phi [b0: v4] [b1: v10]
  v8: i64 = phi [b0: v2] [b1: v11]
  v9: i64 = add v6, v2
  v10: i64 = add v7, v5
  v11: i64 = add v8, v2
  v12: i64 = icmp.ult v9, v3
  brif v12, b1, b2
b2:
  v13: i64 = shl v7, v3
  v14: i64 = add v6, v13
  v15: i64 = mul v8, v14
  ret v15
}
func @either_frame sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  brif v1, b1, b2
b1:
  store.8 v2 + 0, v1 !w
  br b2
b2:
  v3: i64 = load.8 v0 + 0 !w
  v4: i64 = icmp.ult v3, v1
  v5: i64 = select v4, v0, v2
  v6: i64 = load.8 v5 + 0 !w
  ret v6
}
func @sign_again sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = load.4 v0 + 0 !w
  v2: i64 = load.4s v0 + 0 !w
  v3: i64 = load.8 v0 + 8 !w
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = add v1, v2
  v6: i64 = add v3, v4
  v7: i64 = xor v5, v6
  ret v7
}
func @taken_apart sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.8 v0 + 0 !w
  brif v1, b1, b2
b1:
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = const 32
  v6: i64 = shr v4, v5
  v7: i64 = zext32 v4
  br b3
b2:
  v8: i64 = const 32
  v9: i64 = shr v3, v8
  v10: i64 = zext32 v3
  br b3
b3:
  v11: i64 = phi [b1: v6] [b2: v9]
  v12: i64 = phi [b1: v7] [b2: v10]
  v13: i64 = phi [b1: v4] [b2: v3]
  v14: i64 = mul v11, v12
  store.8 v0 + 16, v13 !w
  ret v14
}
func @not_taken_apart sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.8 v0 + 0 !w
  brif v1, b1, b2
b1:
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = const 32
  v6: i64 = shr v4, v5
  v7: i64 = zext32 v4
  br b3
b2:
  v8: i64 = const 31
  v9: i64 = shr v3, v8
  v10: i64 = sext32 v3
  br b3
b3:
  v11: i64 = phi [b1: v6] [b2: v9]
  v12: i64 = phi [b1: v7] [b2: v10]
  v13: i64 = phi [b1: v4] [b2: v3]
  v14: i64 = mul v11, v12
  store.8 v0 + 16, v13 !w
  ret v14
}
func @given sysv (int, int, int) -> (int) {
  obj o0 64 align 8 words 0 escapes
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.8 v1 + 0 !w
  v4: i64 = oaddr o0 + 0
  store.8 v4 + 8, v3 !w
  v5: i64 = call @keep sysv (v4) -> int
  v6: i64 = load.8 v1 + 0 !w
  v7: i64 = load.8 v2 + 0 !w
  store.8 v4 + 16, v0 !w
  v8: i64 = load.8 v1 + 0 !w
  store.8 v4 + 24, v2 !w
  v9: i64 = load.8 v7 + 0 !w
  store.8 v4 + 32, v2 !w
  v10: i64 = load.8 v7 + 0 !w
  v11: i64 = xor v6, v8
  v12: i64 = xor v9, v10
  v13: i64 = add v11, v12
  v14: i64 = add v13, v3
  ret v14
}
func @given_index sysv (int, int, int) -> (int) {
  obj o0 64 align 8 words 0 escapes
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v4: i64 = oaddr o0 + 0
  v5: i64 = call @keep sysv (v4) -> int
  v6: i64 = add v0, v5
  v7: i64 = load.8 v6 + 0 !w
  store.8 v4 + 16, v0 !w
  v8: i64 = load.8 v6 + 0 !w
  v9: i64 = and v2, v0
  v10: i64 = load.8 v1 + v9*8 + 0 !w
  store.8 v4 + 24, v0 !w
  v11: i64 = load.8 v1 + v9*8 + 0 !w
  v12: i64 = xor v7, v8
  v13: i64 = sub v10, v11
  v14: i64 = add v12, v13
  ret v14
}
func @address_in_a_phi sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = const 8
  v5: i64 = oaddr o0 + 0
  store.8 v5 + 0, v2 !w
  br b1
b1:
  v6: i64 = phi [b0: v5] [b1: v7]
  v8: i64 = phi [b0: v2] [b1: v9]
  store.1 v6 + 0, v0 !w
  v7: i64 = add v6, v3
  v9: i64 = add v8, v3
  v10: i64 = icmp.lt v9, v4
  brif v10, b1, b2
b2:
  v11: i64 = load.8 v5 + 0 !w
  ret v11
}
func @past_the_marks sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0 escapes
  obj o1 40 align 8 words 0 escapes
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = load.8 v1 + 64 !w
  objlive o0
  objlive o1
  v4: i64 = oaddr o1 + 0
  memzero v4, 40 !w
  v5: i64 = oaddr o0 + 0
  store.8 v5 + 0, v3 !w
  v6: i64 = load.8 v1 + 64 !w
  v7: i64 = load.8 v5 + 0 !w
  memcpy v5, v4, 16 !w
  v8: i64 = load.8 v5 + 0 !w
  v9: i64 = load.8 v1 + 64 !w
  v10: i64 = call @keep sysv (v5, v4) -> int
  objdead o0
  objdead o1
  v11: i64 = load.8 v1 + 64 !w
  v12: i64 = sub v6, v9
  v13: i64 = xor v12, v11
  v14: i64 = add v13, v8
  v15: i64 = add v14, v7
  ret v15
}
func @checked_twice mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = addt v0, v1
  v3: i64 = addt v1, v0
  v4: i64 = add v0, v1
  v5: i64 = xor v2, v3
  v6: i64 = add v4, v5
  ret v6
}
func @checked_twice_not mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = addt v0, v1
  v4: i64 = addt.4 v0, v1
  v5: i64 = subt v0, v1
  v6: i64 = subt v1, v0
  v7: i64 = xor v2, v3
  v8: i64 = xor v4, v5
  v9: i64 = xor v6, v7
  v10: i64 = add v8, v9
  ret v10
}

func @thread sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v0
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v2]
  brif v4, b4, b5
b4:
  ret v0
b5:
  ret v1
}
func @thread_value sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v0
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v2]
  brif v4, b4, b5
b4:
  v5: i64 = add v4, v0
  ret v5
b5:
  ret v1
}
func @thread_chain sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v2]
  v5: i64 = phi [b1: v0] [b2: v1]
  brif v1, b4, b5
b4:
  br b6
b5:
  br b6
b6:
  v6: i64 = phi [b4: v4] [b5: v2]
  v7: i64 = phi [b4: v5] [b5: v0]
  brif v6, b7, b8
b7:
  ret v7
b8:
  v8: i64 = add v7, v3
  ret v8
}
func @thread_switch sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 7
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v4: i64 = phi [b1: v3] [b2: v1]
  v5: i64 = icmp.eq v4, v3
  brif v5, b4, b5
b4:
  ret v0
b5:
  ret v1
}
func @thread_loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  br b1
b1:
  v4: i64 = phi [b0: v3] [b2: v2]
  v5: i64 = phi [b0: v0] [b2: v6]
  brif v4, b2, b3
b2:
  v6: i64 = add v5, v1
  br b1
b3:
  ret v5
}
func @refs sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 10
  brif v0, b1, b2
b1:
  v4: i64 = add v1, v2
  br b2
b2:
  v5: i64 = phi [b0.1: v1] [b1: v4]
  brif v0, b3, b4
b3:
  v6: i64 = sub v5, v2
  br b4
b4:
  v7: i64 = phi [b2.1: v5] [b3: v6]
  v8: i64 = icmp.lt v7, v3
  brif v8, b5, b6
b5:
  v9: i64 = add v7, v1
  br b6
b6:
  v10: i64 = phi [b4.1: v7] [b5: v9]
  v11: i64 = const 20
  v12: i64 = icmp.gt v7, v11
  brif v12, b7, b8
b7:
  ret v10
b8:
  ret v0
}
func @header sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  brif v0, b1, b4
b1:
  v3: i64 = phi [b0: v0] [b3: v5]
  v4: i64 = phi [b0: v1] [b3: v6]
  brif v3, b2, b3
b2:
  v7: i64 = add v4, v2
  br b3
b3:
  v6: i64 = phi [b1.1: v4] [b2: v7]
  v5: i64 = shr v3, v2
  brif v5, b1, b4
b4:
  v8: i64 = phi [b0.1: v1] [b3.1: v6]
  ret v8
}
func @large sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = icmp.lt v0, v1
  brif v4, b1, b2
b1:
  br b2
b2:
  v5: i64 = phi [b0.1: v1] [b1: v0]
  v6: i64 = mul v5, v0
  v7: i64 = add v6, v1
  v8: i64 = xor v7, v0
  v9: i64 = mul v8, v7
  v10: i64 = sub v9, v1
  brif v4, b3, b4
b3:
  ret v10
b4:
  ret v5
}
func @other sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 10
  v3: i64 = icmp.lt v0, v2
  brif v3, b1, b2
b1:
  br b2
b2:
  v4: i64 = const 5
  v5: i64 = icmp.lt v0, v4
  brif v5, b3, b4
b3:
  ret v0
b4:
  ret v1
}
func @across sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v3: i64 = phi [b1: v1] [b2: v2]
  v4: i64 = mul v3, v1
  brif v0, b4, b5
b4:
  br b6
b5:
  br b6
b6:
  v5: i64 = phi [b4: v4] [b5: v0]
  v6: i64 = xor v3, v2
  brif v0, b7, b8
b7:
  br b9
b8:
  br b9
b9:
  v7: i64 = phi [b7: v6] [b8: v5]
  v8: i64 = add v3, v4
  v9: i64 = sub v5, v6
  v10: i64 = mul v8, v9
  v11: i64 = add v7, v10
  ret v11
}
func @ask sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v2
  v4: i64 = add v1, v2
  br b3
b2:
  v5: i64 = load.8 v1 + 0 !w
  v6: i64 = icmp.eq v5, v2
  br b3
b3:
  v7: i64 = phi [b1: v3] [b2: v6]
  v8: i64 = phi [b1: v4] [b2: v5]
  brif v7, b4, b5
b4:
  v9: i64 = const 1
  v10: i64 = add v8, v9
  ret v10
b5:
  v11: i64 = xor v8, v2
  ret v11
}
func @ask_one_way sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v2
  br b3
b2:
  v4: i64 = load.1 v1 + 0 !w
  br b3
b3:
  v5: i64 = phi [b1: v3] [b2: v4]
  brif v5, b4, b5
b4:
  store.8 v2 + 0, v1 !w
  br b5
b5:
  v6: i64 = const 0
  ret v6
}
func @ask_twice_read sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v2
  br b3
b2:
  v4: i64 = load.8 v1 + 0 !w
  v5: i64 = icmp.eq v4, v2
  br b3
b3:
  v6: i64 = phi [b1: v3] [b2: v5]
  brif v6, b4, b5
b4:
  store.8 v2 + 0, v1 !w
  br b5
b5:
  ret v6
}
func @ask_work sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v2
  br b3
b2:
  v4: i64 = load.8 v1 + 0 !w
  v5: i64 = icmp.eq v4, v2
  br b3
b3:
  v6: i64 = phi [b1: v3] [b2: v5]
  v7: i64 = load.8 v2 + 0 !w
  brif v6, b4, b5
b4:
  store.8 v2 + 0, v1 !w
  br b5
b5:
  ret v7
}
func @ask_round sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = const 1
  br b1
b1:
  v5: i64 = phi [b0: v3] [b4.0: v6]
  v6: i64 = add v5, v4
  v7: i64 = load.8 v0 + v5*8 + 0 !w
  brif v7, b2, b3
b2:
  v8: i64 = icmp.lt v6, v1
  br b4
b3:
  v9: i64 = icmp.lt v6, v2
  br b4
b4:
  v10: i64 = phi [b2: v8] [b3: v9]
  brif v10, b1, b5
b5:
  ret v6
}
func @flag_beside sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  brif v0, b1, b2
b1:
  v3: i64 = load.4 v1 + 0 !w
  v4: i64 = const 4294967296
  v5: i64 = or v3, v4
  br b2
b2:
  v6: i64 = phi [b0.1: v2] [b1: v5]
  v7: i64 = zext32 v6
  v8: i64 = const 32
  v9: i64 = shr v6, v8
  brif v9, b3, b4
b3:
  v10: i64 = add v7, v1
  ret v10
b4:
  ret v1
}
func @flag_unknown sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  brif v0, b1, b2
b1:
  v3: i64 = load.8 v1 + 0 !w
  v4: i64 = const 1
  v5: i64 = or v3, v4
  br b2
b2:
  v6: i64 = phi [b0.1: v2] [b1: v5]
  v7: i64 = zext32 v6
  v8: i64 = const 32
  v9: i64 = shr v6, v8
  brif v9, b3, b4
b3:
  v10: i64 = add v7, v1
  ret v10
b4:
  ret v1
}
func @flag_compared sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  brif v0, b1, b2
b1:
  v3: i64 = load.4 v1 + 0 !w
  v4: i64 = const 6
  v5: i64 = or v3, v4
  br b2
b2:
  v6: i64 = phi [b0.1: v2] [b1: v5]
  v7: i64 = const 7
  v8: i64 = and v6, v7
  v9: i64 = const 5
  v10: i64 = icmp.eq v8, v9
  brif v10, b3, b4
b3:
  v11: i64 = add v6, v1
  ret v11
b4:
  ret v6
}
func @flag_signed sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  brif v0, b1, b2
b1:
  v3: i64 = load.4 v1 + 0 !w
  v4: i64 = const 2147483648
  v5: i64 = or v3, v4
  br b2
b2:
  v6: i64 = phi [b0.1: v2] [b1: v5]
  v7: i64 = sext32 v6
  v8: i64 = const 40
  v9: i64 = shr v7, v8
  brif v9, b3, b4
b3:
  v11: i64 = add v6, v1
  ret v11
b4:
  ret v6
}
func @flag_round sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  br b1
b1:
  v4: i64 = phi [b0: v2] [b2: v9]
  v5: i64 = phi [b0: v0] [b2: v6]
  v6: i64 = shr v5, v3
  v7: i64 = or v4, v3
  v8: i64 = and v4, v3
  brif v8, b3, b2
b2:
  v9: i64 = add v7, v5
  v10: i64 = icmp.ult v9, v1
  brif v10, b1, b3
b3:
  ret v5
}
func @lives sysv (int, int) -> (int) {
  obj o0 32 align 8 words 0 frame 32
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = oaddr o0 + 0
  objlive o0
  brif v1, b1, b2
b1:
  store.8 v3 + 8, v1 !w
  v4: i64 = and v1, v0
  v5: i64 = load.8 v3 + v4*8 + 0 !w
  br b2
b2:
  v6: i64 = phi [b0.1: v2] [b1: v5]
  objdead o0
  brif v6, b3, b4
b3:
  v7: i64 = load.8 v0 + 0 !w
  ret v7
b4:
  ret v2
}

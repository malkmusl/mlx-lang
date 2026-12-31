func @t_returns sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  brif v2, b1, b2
b1:
  v3: i64 = const 1
  store.8 v0 + 8, v3 !w
  v4: i64 = call @end sysv (v0, v1) -> int
  v5: i64 = const 0
  ret v5
b2:
  v6: i64 = load.8 v0 + 16 !w
  brif v6, b3, b4
b3:
  v7: i64 = const 2
  store.8 v0 + 8, v7 !w
  v8: i64 = call @end sysv (v0, v1) -> int
  v9: i64 = const 0
  ret v9
b4:
  v10: i64 = load.8 v0 + 24 !w
  store.8 v1 + 8, v10 !w
  v11: i64 = call @end sysv (v0, v1) -> int
  ret v10
}
func @t_joined sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v2: i64 = load.8 v1 + 0 !w
  v3: i64 = add v2, v0
  store.8 v1 + 8, v3 !w
  v4: i64 = call @end sysv (v1, v3) -> int
  br b3
b2:
  v5: i64 = load.8 v1 + 16 !w
  v6: i64 = add v5, v0
  store.8 v1 + 8, v6 !w
  v7: i64 = call @end sysv (v1, v6) -> int
  br b3
b3:
  v8: i64 = phi [b1: v4] [b2: v7]
  v9: i64 = load.8 v1 + 8 !w
  v10: i64 = add v8, v9
  ret v10
}
func @t_branches sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v20: i64 = const 7
  v21: i64 = and v0, v20
  v22: i64 = icmp.eq v21, v20
  brif v22, b1, b2
b1:
  v2: i64 = load.8 v1 + 0 !w
  store.8 v1 + 8, v2 !w
  v3: i64 = call @end sysv (v1, v0) -> int
  v4: i64 = icmp.lt v3, v0
  brif v4, b3, b4
b2:
  v5: i64 = load.8 v1 + 32 !w
  store.8 v1 + 24, v5 !w
  v6: i64 = call @end sysv (v1, v0) -> int
  v7: i64 = icmp.lt v6, v0
  brif v7, b3, b4
b3:
  v8: i64 = phi [b1: v3] [b2: v6]
  ret v8
b4:
  v9: i64 = phi [b1.1: v2] [b2.1: v5]
  ret v9
}
func @t_whole sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v1 + 0 !w
  switch v2, b4 [b1, b2, b3]
b1:
  v3: i64 = load.8 v1 + 8 !w
  v4: i64 = call @end sysv (v1, v3) -> int
  br b5
b2:
  v5: i64 = load.8 v1 + 8 !w
  v6: i64 = call @end sysv (v1, v5) -> int
  br b5
b3:
  v7: i64 = load.8 v1 + 8 !w
  v8: i64 = call @end sysv (v1, v7) -> int
  br b5
b4:
  br b5
b5:
  v9: i64 = phi [b1: v4] [b2: v6] [b3: v8] [b4: v0]
  ret v9
}
func @t_lives sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
  obj o2 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  objlive o0
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  brif v0, b1, b2
b1:
  objlive o1
  v3: i64 = oaddr o1 + 0
  store.8 v3 + 0, v0 !w
  v4: i64 = call @end sysv (v3, v1) -> int
  objdead o1
  v5: i64 = call @end sysv (v2, v1) -> int
  objdead o0
  ret v1
b2:
  objlive o2
  v6: i64 = oaddr o2 + 0
  store.8 v6 + 0, v1 !w
  v7: i64 = call @end sysv (v6, v0) -> int
  objdead o2
  v8: i64 = call @end sysv (v2, v1) -> int
  objdead o0
  ret v1
}
func @t_traps sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = icmp.ult v2, v1
  brif v3, b1, b2
b1:
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = icmp.ult v4, v1
  brif v5, b3, b4
b2:
  call @report sysv (v0, v1, v1) -> none
  trap 0
b3:
  v6: i64 = add v2, v4
  ret v6
b4:
  call @report sysv (v0, v1, v1) -> none
  trap 0
}
func @s_loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  store.8 v0 + 8, v2 !w
  v3: i64 = call @end sysv (v0, v1) -> int
  br b1
b1:
  v4: i64 = phi [b0: v2] [b2: v7]
  v5: i64 = load.8 v0 + 0 !w
  v6: i64 = icmp.ult v4, v5
  brif v6, b2, b3
b2:
  v8: i64 = const 1
  v7: i64 = add v4, v8
  store.8 v0 + 8, v2 !w
  v9: i64 = call @end sysv (v0, v1) -> int
  br b1
b3:
  ret v4
}
func @s_object sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  v3: i64 = call @end sysv (v2, v0, v1, v1) -> int
  ret v3
b2:
  v4: i64 = oaddr o1 + 0
  store.8 v4 + 0, v1 !w
  v5: i64 = call @end sysv (v4, v0, v1, v1) -> int
  ret v5
}
func @s_order sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v2: i64 = call @end sysv (v0, v1) -> int
  v3: i64 = call @other sysv (v0, v1) -> int
  ret v0
b2:
  v4: i64 = call @other sysv (v0, v1) -> int
  v5: i64 = call @end sysv (v0, v1) -> int
  ret v0
}
func @s_readers sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v2: i64 = load.8 v1 + 0 !w
  store.8 v1 + 8, v2 !w
  v3: i64 = call @end sysv (v1, v2) -> int
  ret v3
b2:
  v4: i64 = load.8 v1 + 0 !w
  store.8 v1 + 8, v1 !w
  v5: i64 = call @end sysv (v1, v4) -> int
  ret v5
}
func @s_between sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v9: i64 = const 3
  brif v0, b1, b2
b1:
  v2: i64 = call @end sysv (v0, v1) -> int
  v3: i64 = add v2, v9
  v4: i64 = call @other sysv (v1, v3, v0) -> int
  ret v4
b2:
  v5: i64 = call @end sysv (v0, v1) -> int
  v6: i64 = sub v5, v9
  v7: i64 = call @other sysv (v1, v6, v0) -> int
  ret v7
}
func @s_small sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  store.8 v1 + 8, v0 !w
  ret v0
b2:
  store.8 v1 + 8, v1 !w
  ret v1
}
func @t_checks sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.4 v0 + 0 !w
  v4: i64 = icmp.ult v1, v3
  brif v4, b1, b2 likely
b1:
  v5: i64 = icmp.ult v2, v3
  brif v5, b3, b4 likely
b2:
  call @overflowed sysv () -> none noreturn
  trap 0
b3:
  v6: i64 = load.8 v0 + v1*8 + 8 !w
  v7: i64 = load.8 v0 + v2*8 + 8 !w
  v8: i64 = add v6, v7
  ret v8
b4:
  call @overflowed sysv () -> none noreturn
  trap 0
}

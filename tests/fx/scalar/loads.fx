func @both sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  v2: i64 = load.8 v0 + 0 !w
  store.8 v0 + 8, v2 !w
  br b3
b2:
  v3: i64 = const 9
  store.8 v0 + 8, v3 !w
  store.8 v0 + 24, v1 !w
  br b3
b3:
  v4: i64 = load.8 v0 + 8 !w
  ret v4
}
func @lexer sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 0
  store.1 v0 + 24, v1 !w
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = const 1
  v4: i64 = add v2, v3
  store.8 v0 + 0, v4 !w
  v5: i64 = load.8 v0 + 8 !w
  v6: i64 = icmp.ult v4, v5
  brif v6, b1, b2
b1:
  v7: i64 = load.1 v4 + 0 !w
  store.1 v0 + 24, v7 !w
  br b2
b2:
  v8: i64 = load.1 v0 + 24 !w
  v9: i64 = const 47
  v10: i64 = icmp.eq v8, v9
  ret v10
}
func @signs sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  store.4 v0 + 4, v2 !w
  br b3
b2:
  v3: i64 = load.4 v0 + 4 !w
  store.8 v0 + 8, v3 !w
  br b3
b3:
  v4: i64 = load.4s v0 + 4 !w
  ret v4
}
func @negative sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 255
  brif v1, b1, b2
b1:
  store.1 v0 + 0, v2 !w
  br b3
b2:
  store.1 v0 + 0, v1 !w
  br b3
b3:
  v3: i64 = load.1s v0 + 0 !w
  ret v3
}
func @floats sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  v3: f32 = load.4 v2 + 0 !w
  store.4 v0 + 0, v3 !w
  br b3
b2:
  v4: f32 = const 0x0
  store.4 v0 + 0, v4 !w
  br b3
b3:
  v5: f32 = load.4 v0 + 0 !w
  store.4 v2 + 4, v5 !w
  ret
}
func @over_loop sysv (int, int) -> (int) {
  obj o0 80 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 0, v0 !w
  br b3
b3:
  v3: i64 = const 0
  v4: i64 = const 1
  v5: i64 = const 10
  br b4
b4:
  v6: i64 = phi [b3: v3] [b4: v7]
  store.8 v2 + v6*8 + 0, v6 !w
  v7: i64 = add v6, v4
  v8: i64 = icmp.ult v7, v5
  brif v8, b4, b5
b5:
  v9: i64 = load.8 v0 + 0 !w
  v10: i64 = and v9, v4
  v11: i64 = load.8 v2 + v10*8 + 8 !w
  ret v11
}
func @carried sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  store.8 v0 + 8, v2 !w
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v8]
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = load.8 v1 + v3*8 + 0 !w
  v6: i64 = add v4, v5
  store.8 v0 + 8, v6 !w
  v7: i64 = const 1
  v8: i64 = add v3, v7
  v9: i64 = const 6
  v10: i64 = icmp.ult v8, v9
  brif v10, b1, b2
b2:
  v11: i64 = load.8 v0 + 8 !w
  ret v11
}
func @one_bad_way sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 0
  v4: i64 = const 1
  v5: i64 = const 6
  br b1
b1:
  v6: i64 = phi [b0: v3] [b4: v12]
  v7: i64 = phi [b0: v3] [b4: v11]
  v8: i64 = and v6, v4
  brif v8, b2, b3
b2:
  store.8 v0 + 0, v6 !w
  br b4
b3:
  store.8 v2 + v6*8 + 0, v7 !w
  br b4
b4:
  v10: i64 = load.8 v0 + 0 !w
  v11: i64 = add v7, v10
  v12: i64 = add v6, v4
  v13: i64 = icmp.ult v12, v5
  brif v13, b1, b5
b5:
  ret v11
}
func @one_bad_way_once sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 8, v1 !w
  br b3
b3:
  v2: i64 = load.8 v0 + 0 !w
  ret v2
}
func @other_width sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.4 v0 + 0, v1 !w
  br b3
b3:
  v2: i64 = load.4 v0 + 0 !w
  ret v2
}
func @overlap sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v0 !w
  brif v1, b1, b2
b1:
  store.1 v0 + 7, v1 !w
  br b2
b2:
  v2: i64 = load.8 v0 + 0 !w
  ret v2
}
func @other_place sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 0, v0 !w
  store.8 v2 + 0, v1 !w
  br b3
b3:
  v3: i64 = load.8 v0 + 0 !w
  ret v3
}
func @called sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 0, v0 !w
  call @other sysv (v0) -> none
  br b3
b3:
  v2: i64 = load.8 v0 + 0 !w
  ret v2
}
func @made_between sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.8 v0 + 0 !w
  store.8 v3 + 0, v1 !w
  brif v1, b1, b2
b1:
  store.8 v3 + 0, v2 !w
  br b2
b2:
  v4: i64 = phi [b0.1: v3] [b1: v0]
  v5: i64 = load.8 v4 + 0 !w
  ret v5
}
func @chased sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 0
  v2: i64 = const 1
  v3: i64 = const 3
  br b1
b1:
  v4: i64 = phi [b0: v0] [b1: v6]
  v5: i64 = phi [b0: v1] [b1: v7]
  v6: i64 = load.8 v4 + 0 !w
  v7: i64 = add v5, v2
  v8: i64 = icmp.ult v7, v3
  brif v8, b1, b2
b2:
  ret v6
}
func @ordered sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 0, v0 !w
  fence 5
  br b3
b3:
  v2: i64 = load.8 v0 + 0 !w
  ret v2
}
func @lives sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 0, v0 !w
  br b3
b3:
  objlive o0
  v2: i64 = oaddr o0 + 0
  v3: i64 = load.8 v0 + 0 !w
  v4: i64 = call @fill sysv (v2) -> int
  objdead o0
  ret v3
}
func @found sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v5: i64 = load.8 v0 + 8 !w
  brif v1, b1, b2
b1:
  store.8 v5 + 0, v1 !w
  br b3
b2:
  store.8 v5 + 0, v0 !w
  br b3
b3:
  objlive o0
  v2: i64 = oaddr o0 + 0
  v3: i64 = load.8 v5 + 0 !w
  v4: i64 = call @fill sysv (v2) -> int
  objdead o0
  ret v3
}

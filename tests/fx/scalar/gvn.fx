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

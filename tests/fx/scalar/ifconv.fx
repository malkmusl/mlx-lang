func @diamond sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  brif v2, b1, b2
b1:
  v3: i64 = const 1
  v4: i64 = add v0, v3
  br b3
b2:
  v5: i64 = const 3
  v6: i64 = shl v1, v5
  br b3
b3:
  v7: i64 = phi [b1: v4] [b2: v6]
  ret v7
}
func @triangle sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v3: i64 = sub v1, v0
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v3]
  v5: i64 = add v4, v0
  ret v5
}
func @triangle_no sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.ult v0, v1
  brif v2, b2, b1
b1:
  br b2
b2:
  v4: i64 = phi [b0: v1] [b1: v0]
  ret v4
}
func @three sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 5
  brif v0, b1, b2
b1:
  v3: i64 = add v1, v0
  br b4
b2:
  br b4
b3:
  br b4
b4:
  v4: i64 = phi [b1: v3] [b2: v2] [b3: v0]
  v5: i64 = icmp.eq v4, v2
  brif v5, b3, b5
b5:
  ret v4
}
func @load sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v3: i64 = load.8 v0 + 0 !w
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v3]
  ret v4
}
func @division sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v3: i64 = sdiv v1, v0
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v3]
  ret v4
}
func @many sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v3: i64 = add v1, v0
  v4: i64 = xor v3, v0
  v5: i64 = sub v4, v1
  v6: i64 = and v5, v3
  v7: i64 = or v6, v0
  br b2
b2:
  v8: i64 = phi [b0.1: v1] [b1: v7]
  ret v8
}
func @store sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b2
b2:
  ret v1
}
func @float sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f64 = bitcast v0
  v3: f64 = bitcast v1
  brif v0, b1, b2
b1:
  br b2
b2:
  v4: f64 = phi [b0.1: v2] [b1: v3]
  v5: i64 = bitcast v4
  ret v5
}
func @clamp sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 100
  v3: i64 = icmp.gt v0, v2
  brif v3, b1, b2
b1:
  br b5
b2:
  v4: i64 = const -100
  v5: i64 = icmp.lt v0, v4
  brif v5, b3, b4
b3:
  br b4
b4:
  v6: i64 = phi [b2.1: v0] [b3: v4]
  br b5
b5:
  v7: i64 = phi [b1: v2] [b4: v6]
  v8: i64 = add v7, v1
  ret v8
}
func @clampload sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 100
  v3: i64 = icmp.gt v0, v2
  brif v3, b1, b2
b1:
  br b5
b2:
  v4: i64 = load.8 v1 + 0 !w
  v5: i64 = icmp.lt v0, v4
  brif v5, b3, b4
b3:
  br b4
b4:
  v6: i64 = phi [b2.1: v0] [b3: v4]
  br b5
b5:
  v7: i64 = phi [b1: v2] [b4: v6]
  ret v7
}
func @smaller_float sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f32 = load.4 v0 + 0 !w
  v4: f32 = load.4 v1 + 0 !w
  v5: i64 = fcmp.lt v4, v3
  brif v5, b1, b2
b1:
  br b2
b2:
  v6: f32 = phi [b0.1: v3] [b1: v4]
  store.4 v2 + 0, v6 !w
  ret
}
func @other_float sysv (int, int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: f32 = load.4 v0 + 0 !w
  v4: f32 = load.4 v1 + 0 !w
  v5: i64 = fcmp.le v4, v3
  brif v5, b1, b2
b1:
  br b2
b2:
  v6: f32 = phi [b0.1: v3] [b1: v4]
  store.4 v2 + 0, v6 !w
  ret
}

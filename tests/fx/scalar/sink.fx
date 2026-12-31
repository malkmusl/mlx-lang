func @oneside mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = load.8 v0 + 8 !w
  v4: i64 = load.8 v0 + 16 !w
  v5: i64 = add v3, v1
  v6: i64 = const 7
  v7: i64 = icmp.eq v2, v6
  brif v7, b1, b2 unlikely
b1:
  v8: i64 = add v5, v4
  ret v8
b2:
  ret v1
}
func @writer mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = load.8 v0 + 8 !w
  v4: i64 = load.8 v0 + 16 !w
  v5: i64 = const 7
  v6: i64 = icmp.eq v2, v5
  brif v6, b1, b2
b1:
  store.8 v1 + 0, v5 !w
  br b3
b2:
  ret v1
b3:
  v7: i64 = icmp.eq v1, v5
  brif v7, b4, b5
b4:
  ret v3
b5:
  ret v4
}
func @apart mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = load.8 v0 + 8 !w
  v4: i64 = const 7
  v5: i64 = icmp.eq v2, v4
  store.8 v0 + 16, v4 !w
  brif v5, b1, b2
b1:
  ret v3
b2:
  ret v1
}
func @athome mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = add v2, v1
  store.8 v0 + 8, v2 !w
  brif v1, b1, b2
b1:
  ret v2
b2:
  ret v1
}
func @bothsides mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0 !w
  v3: i64 = mul v1, v1
  brif v1, b1, b2
b1:
  v4: i64 = add v2, v3
  ret v4
b2:
  v5: i64 = sub v2, v3
  ret v5
}
func @deeper mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = load.8 v0 + 8 !w
  v5: i64 = const 7
  v6: i64 = icmp.eq v1, v5
  brif v6, b1, b4
b1:
  br b2
b2:
  v7: i64 = phi [b1: v2] [b2: v8]
  v8: i64 = add v7, v3
  v9: i64 = add v4, v8
  v10: i64 = icmp.lt v9, v1
  brif v10, b2, b3
b3:
  ret v9
b4:
  ret v2
}
func @asked mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  v3: i64 = icmp.eq v0, v2
  brif v3, b1, b2
b1:
  store.8 v1 + 0, v2 !w
  br b2
b2:
  store.8 v1 + 8, v2 !w
  brif v3, b3, b4
b3:
  ret v0
b4:
  ret v1
}
func @notasked mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.eq v0, v1
  brif v2, b1, b2
b1:
  store.8 v1 + 0, v0 !w
  br b2
b2:
  store.8 v1 + 8, v0 !w
  brif v2, b3, b4
b3:
  ret v0
b4:
  ret v1
}
func @atomic mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 8 !w
  v3: i64 = aload.8.0 v0 + 0 !w
  v4: i64 = const 7
  v5: i64 = icmp.eq v3, v4
  brif v5, b1, b2
b1:
  fence 0
  ret v2
b2:
  ret v1
}
func @fenced mlx (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 8 !w
  fence 0
  v3: i64 = const 7
  v4: i64 = icmp.eq v1, v3
  brif v4, b1, b2
b1:
  ret v2
b2:
  ret v1
}

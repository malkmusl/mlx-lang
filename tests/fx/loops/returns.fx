; passes returns
func @early sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v2: i64 = call @work sysv (v0, v1) -> int
  v3: i64 = add v2, v1
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v3]
  ret v4
}
func @three sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  brif v0, b1, b2
b1:
  v3: i64 = icmp.lt v1, v2
  brif v3, b3, b4
b2:
  br b4
b3:
  v4: i64 = call @work sysv (v0, v1) -> int
  br b4
b4:
  v5: i64 = phi [b1.1: v0] [b2: v2] [b3: v4]
  v6: i64 = add v5, v1
  v7: i64 = const 3
  v8: i64 = xor v6, v7
  ret v8
}
func @quiet sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v3: i64 = add v0, v1
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v3]
  ret v4
}
func @always sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @work sysv (v0, v1) -> int
  brif v2, b1, b2
b1:
  v3: i64 = add v0, v1
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v3]
  ret v4
}
func @stores sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v1, b1, b2
b1:
  v2: i64 = call @work sysv (v0, v1) -> int
  br b2
b2:
  v4: i64 = phi [b0.1: v1] [b1: v2]
  store.8 v0 + 0, v4 !w
  ret v4
}

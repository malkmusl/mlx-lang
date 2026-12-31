func @dominance sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  brif v0, b1, b2
b1:
  v1: i64 = const 1
  br b3
b2:
  v2: i64 = add v1, v0
  br b3
b3:
  ret v0
}

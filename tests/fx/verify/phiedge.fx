func @phiedge sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  brif v0, b1, b2
b1:
  br b2
b2:
  v1: i64 = phi [b0.1: v0]
  ret v1
}

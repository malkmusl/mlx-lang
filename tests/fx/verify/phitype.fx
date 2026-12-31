func @phitype sysv (int, f64) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = param float 0
  brif v0, b1, b2
b1:
  br b2
b2:
  v2: i64 = phi [b0.1: v0] [b1: v1]
  ret v2
}

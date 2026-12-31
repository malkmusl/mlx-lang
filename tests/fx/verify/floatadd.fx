func @floatadd sysv (int) -> (float) {
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = fadd v0, v0
  ret v1
}

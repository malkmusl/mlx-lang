func @branchvalue sysv (f64) -> (none) {
b0: ; entry
  v0: f64 = param float 0
  brif v0, b1, b1
b1:
  ret
}

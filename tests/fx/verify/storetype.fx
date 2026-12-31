func @storetype sysv (int) -> (none) {
b0: ; entry
  v0: i64 = param int 0
  v1: f64 = load.8 v0 + 0 !w
  v2: i64 = load.8 v1 + 0 !w
  ret
}

func @terminator sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  br b1
b1:
  v1: i64 = add v0, v0
}

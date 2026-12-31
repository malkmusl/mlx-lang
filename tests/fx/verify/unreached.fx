func @unreached sysv () -> (int) {
b0: ; entry
  v0: i64 = const 1
  ret v0
b1:
  v1: i64 = const 2
  ret v1
}

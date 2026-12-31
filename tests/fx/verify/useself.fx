func @useself sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = add v2, v0
  v2: i64 = add v1, v0
  ret v2
}

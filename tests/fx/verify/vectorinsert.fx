func @vectorinsert sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: v128 = vinsert v2, v1, 2, 8
  store.16 v0 + 0, v3 !w
  ret v0
}

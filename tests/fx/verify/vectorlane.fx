func @vectorlane sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: v128 = load.16 v1 + 0 !w
  v3: i64 = vextract v2, 4, 4
  store.8 v0 + 0, v3 !w
  ret v0
}

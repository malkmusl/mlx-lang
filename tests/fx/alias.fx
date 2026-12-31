func @local sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  store.8 v0 + 0, v1 !w
  v3: i64 = call @callee sysv (v0) -> int
  v4: i64 = load.8 v2 + 0 !w
  v5: i64 = load.8 v0 + 0 !w
  v6: i64 = add v4, v5
  ret v6
}
func @given sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  store.8 v2 + 0, v1 !w
  store.8 v3 + 0, v2 !w
  v4: i64 = call @callee sysv (v3) -> int
  v5: i64 = load.8 v2 + 0 !w
  ret v5
}
func @merged sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
  obj o2 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  v4: i64 = oaddr o2 + 0
  store.8 v2 + 0, v0 !w
  store.8 v3 + 0, v1 !w
  store.8 v4 + 0, v1 !w
  v5: i64 = select v0, v2, v3
  v6: i64 = load.8 v5 + 0 !w
  v7: i64 = load.8 v4 + 0 !w
  v8: i64 = add v6, v7
  ret v8
}
func @ranges sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = const 8
  v4: i64 = add v0, v3
  v5: i64 = add v0, v1
  store.8 v0 + 0, v2 !w
  store.8 v4 + 0, v2 !w
  store.4 v0 + 4, v2 !w
  store.8 v5 + 0, v2 !w
  store.8 v5 + 8, v2 !w
  store.8 v0 + v1*8 + 0, v2 !w
  store.8 v0 + v1*8 + 8, v2 !w
  store.8 v0 + v2*8 + 16, v2 !w
  v6: i64 = load.8 v2 + 0 !w
  ret v6
}
func @objects sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
  obj o1 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 8
  v4: i64 = call @callee sysv (v2, v3) -> int
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v0 !w
  store.8 v3 + 0, v1 !w
  store.8 v3 + v1*1 + 0, v1 !w
  store.8 v0 + 0, v1 !w
  v5: i64 = load.8 v2 + 0 !w
  ret v5
}
func @globals sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = gaddr @first + 0
  v3: i64 = gaddr @second + 0
  v4: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v0 !w
  store.8 v3 + 0, v1 !w
  store.8 v4 + 0, v1 !w
  store.8 v0 + 0, v1 !w
  v5: i64 = load.8 v2 + 0 !w
  v6: i64 = load.8 v4 + 0 !w
  v7: i64 = add v5, v6
  ret v7
}
func @compared sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  v4: i64 = const 0
  v5: i64 = icmp.ne v2, v4
  v6: i64 = icmp.eq v3, v0
  store.8 v2 + 0, v5 !w
  store.8 v3 + 0, v6 !w
  v7: i64 = load.8 v2 + 0 !w
  ret v7
}
func @copies sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
  obj o1 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  objlive o0
  memzero v2, 16 !w
  store.8 v2 + 8, v1 !w
  memcpy v3, v2, 16 !w
  memcpy v0, v3, 16 !w
  fence 7
  v4: i64 = load.8 v3 + 8 !w
  objdead o0
  ret v4
}
func @index sysv (int, int) -> (int) {
  obj o0 32 align 8 words 0
  obj o1 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  store.8 v2 + v0*8 + 0, v1 !w
  store.8 v3 + 0, v1 !w
  v4: i64 = add v1, v3
  v5: i64 = load.8 v2 + 8 !w
  v6: i64 = load.8 v4 + 0 !w
  v7: i64 = add v5, v6
  ret v7
}

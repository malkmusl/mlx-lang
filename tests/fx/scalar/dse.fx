func @over sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  store.4 v0 + 4, v2 !w
  store.8 v0 + 0, v1 !w
  store.8 v0 + 8, v2 !w
  store.8 v0 + 8, v1 !w
  ret v1
}
func @notover sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  store.8 v0 + 0, v2 !w
  v3: i64 = load.8 v1 + 0 !w
  store.8 v0 + 0, v1 !w
  store.8 v0 + 8, v2 !w
  v4: i64 = sdiv v1, v3
  store.8 v0 + 8, v4 !w
  store.8 v0 + 16, v2 !w
  store.4 v0 + 16, v1 !w
  ret v3
}
func @back sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4 v0 + 0 !w
  store.8 v0 + 8, v1 !w
  store.4 v0 + 0, v2 !w
  v3: i64 = load.8 v0 + 16 !w
  store.8 v1 + 0, v1 !w
  store.8 v0 + 16, v3 !w
  ret v2
}
func @unread sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
  obj o1 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v1 !w
  store.8 v3 + 0, v0 !w
  store.8 v0 + 0, v3 !w
  ret v1
}
func @ordered sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  store.8 v0 + 0, v1 !w
  fence 0
  store.8 v0 + 0, v0 !w
  barrier
  store.8 v0 + 0, v1 !w
  v2: i64 = aload.8.5 v1 + 0 !w
  store.8 v0 + 0, v0 !w
  astore.8.5 v1 + 0, v0 !w
  astore.8.5 v1 + 0, v1 !w
  store.8 v0 + 0, v1 !w
  keepalive v0
  store.8 v0 + 0, v2 !w
  ret v2
}
func @address_in_a_select sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 5
  v3: i64 = const 6
  v5: i64 = oaddr o0 + 0
  store.8 v5 + 0, v2 !w
  v6: i64 = select v0, v5, v1
  v7: i64 = load.8 v6 + 0 !w
  store.8 v5 + 0, v3 !w
  v8: i64 = load.8 v5 + 0 !w
  v9: i64 = add v7, v8
  ret v9
}

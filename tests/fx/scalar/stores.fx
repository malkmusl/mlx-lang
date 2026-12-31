func @zeros sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 5
  v4: i64 = const -1
  store.1 v0 + 48, v2 !w
  store.1 v0 + 49, v2 !w
  store.1 v0 + 50, v3 !w
  store.1 v0 + 51, v2 !w
  store.1 v0 + 52, v4 !w
  store.4 v0 + 8, v4 !w
  store.4 v0 + 12, v4 !w
  store.4 v0 + 16, v2 !w
  store.4 v0 + 20, v3 !w
  store.2 v0 + 30, v3 !w
  store.2 v0 + 28, v4 !w
  ret v2
}
func @floats sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: f32 = const 0x0
  v3: f32 = const 0x3f800000
  v4: i64 = const 0
  store.4 v0 + 0, v3 !w
  store.4 v0 + 4, v2 !w
  store.4 v0 + v1*4 + 8, v2 !w
  store.4 v0 + v1*4 + 12, v2 !w
  ret v4
}
func @copied sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4 v0 + 0 !w
  v3: i64 = load.4 v0 + 4 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v3 !w
  v4: f32 = load.4 v0 + 20 !w
  v5: f32 = load.4 v0 + 16 !w
  store.4 v1 + 20, v4 !w
  store.4 v1 + 16, v5 !w
  ret v0
}
func @may_overlap sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4 v0 + 0 !w
  store.4 v1 + 8, v2 !w
  v3: i64 = load.4 v0 + 4 !w
  store.4 v1 + 12, v3 !w
  ret v0
}
func @crossed sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4 v0 + 4 !w
  v3: i64 = load.4 v0 + 0 !w
  store.4 v1 + 8, v2 !w
  store.4 v1 + 12, v3 !w
  v4: i64 = load.4 v0 + 16 !w
  v5: i64 = load.4 v0 + 20 !w
  store.4 v1 + 24, v4 !w
  store.4 v1 + 28, v5 !w
  ret v5
}
func @read_between sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  store.4 v0 + 0, v2 !w
  v3: i64 = load.4 v1 + 0 !w
  store.4 v0 + 4, v2 !w
  store.4 v0 + 16, v2 !w
  v4: i64 = call @other sysv (v0) -> int
  store.4 v0 + 20, v2 !w
  store.4 v0 + 32, v2 !w
  astore.4 v0 + 36, v2 !w
  ret v3
}
func @written_between sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 7
  store.4 v0 + 0, v2 !w
  store.8 v0 + 0, v1 !w
  store.4 v0 + 4, v3 !w
  store.4 v0 + 16, v3 !w
  store.8 v0 + 24, v1 !w
  store.4 v0 + 20, v2 !w
  ret v1
}
func @wide_numbers sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 5
  v3: i64 = const 6
  v4: i64 = const 0
  store.4 v0 + 0, v2 !w
  store.4 v0 + 4, v3 !w
  store.8 v0 + 16, v4 !w
  store.8 v0 + 24, v4 !w
  store.2 v0 + 32, v4 !w
  store.4 v0 + 34, v4 !w
  ret v1
}
func @frame sysv (int, int) -> (int) {
  obj o0 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = oaddr o0 + 0
  store.4 v4 + 0, v2 !w
  v5: i64 = load.4 v1 + 0 !w
  store.4 v4 + 4, v3 !w
  store.4 v4 + 8, v5 !w
  store.4 v4 + 12, v0 !w
  v6: i64 = load.4 v4 + 8 !w
  v7: i64 = load.4 v4 + 12 !w
  store.4 v1 + 8, v6 !w
  store.4 v1 + 12, v7 !w
  v8: i64 = and v0, v3
  v9: i64 = load.8 v4 + v8*8 + 0 !w
  ret v9
}

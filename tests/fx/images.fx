func @i_indexed sysv (int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  memcpy v1, v2, 64 !w
  v3: i64 = load.8 v1 + v0*8 + 0 !w
  ret v3
}
func @i_inside sysv (int, int) -> (int) {
  obj o0 4096 align 16 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = gaddr $1006 + 32
  memcpy v2, v3, 4096 !w
  v4: i64 = const 4
  v5: i64 = shl v0, v4
  v6: i64 = oaddr o0 + 8
  v7: i64 = add v6, v5
  v8: i64 = load.8 v7 + 0 !w
  v9: i64 = add v2, v5
  v10: i64 = load.4s v9 + v1*4 + 0 !w
  v11: i64 = add v8, v10
  ret v11
}
func @i_branch sysv (int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  objlive o0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  memcpy v1, v2, 64 !w
  v3: i64 = const 7
  v4: i64 = icmp.ugt v0, v3
  brif v4, b1, b2
b1:
  objdead o0
  ret v3
b2:
  v5: i64 = load.8 v1 + v0*8 + 0 !w
  objdead o0
  ret v5
}
func @i_copied sysv (int, int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = gaddr $1004 + 0
  memcpy v2, v3, 64 !w
  memcpy v1, v2, 64 !w
  v4: i64 = load.8 v2 + v0*8 + 0 !w
  ret v4
}
func @s_written sysv (int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  memcpy v1, v2, 64 !w
  store.8 v1 + 16, v0 !w
  v3: i64 = load.8 v1 + v0*8 + 0 !w
  ret v3
}
func @s_twice sysv (int, int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = gaddr $1004 + 0
  memcpy v2, v3, 64 !w
  brif v1, b1, b2
b1:
  v4: i64 = gaddr $1006 + 0
  memcpy v2, v4, 64 !w
  br b2
b2:
  v5: i64 = load.8 v2 + v0*8 + 0 !w
  ret v5
}
func @s_part sysv (int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  memcpy v1, v2, 32 !w
  v3: i64 = load.8 v1 + v0*8 + 0 !w
  ret v3
}
func @s_escapes sysv (int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  memcpy v1, v2, 64 !w
  v3: i64 = call @see sysv (v1) -> int
  v4: i64 = load.8 v1 + v0*8 + 0 !w
  ret v4
}
func @s_variable sysv (int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $10 + 0
  memcpy v1, v2, 64 !w
  v3: i64 = load.8 v1 + v0*8 + 0 !w
  ret v3
}
func @s_memory sysv (int, int) -> (int) {
  obj o0 64 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  memcpy v2, v1, 64 !w
  v3: i64 = load.8 v2 + v0*8 + 0 !w
  ret v3
}
func @i_words sysv (int) -> (int) {
  obj o0 24 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v7: i64 = const 1
  v8: i64 = and v0, v7
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  v3: i64 = load.8 v2 + 0 !w
  store.8 v1 + 0, v3 !w
  v4: i64 = load.8 v2 + 8 !w
  store.8 v1 + 8, v4 !w
  v5: i64 = load.8 v2 + 16 !w
  store.8 v1 + 16, v5 !w
  v6: i64 = load.8 v1 + v8*8 + 0 !w
  ret v6
}
func @s_words_part sysv (int) -> (int) {
  obj o0 32 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  v3: i64 = load.8 v2 + 0 !w
  store.8 v1 + 0, v3 !w
  v4: i64 = load.8 v2 + 8 !w
  store.8 v1 + 8, v4 !w
  v5: i64 = load.8 v2 + 24 !w
  store.8 v1 + 24, v5 !w
  v6: i64 = load.8 v1 + v0*8 + 0 !w
  ret v6
}
func @s_words_moved sysv (int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = oaddr o0 + 0
  v2: i64 = gaddr $1004 + 0
  v3: i64 = load.8 v2 + 0 !w
  store.8 v1 + 8, v3 !w
  v4: i64 = load.8 v2 + 8 !w
  store.8 v1 + 0, v4 !w
  v5: i64 = load.8 v1 + v0*8 + 0 !w
  ret v5
}
func @s_words_else sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = gaddr $1004 + 0
  v4: i64 = load.8 v3 + 0 !w
  store.8 v2 + 0, v4 !w
  store.8 v2 + 8, v1 !w
  v5: i64 = load.8 v2 + v0*8 + 0 !w
  ret v5
}

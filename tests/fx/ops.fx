func @add sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  ret v2
}
func @sub sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sub v0, v1
  ret v2
}
func @mul sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = mul v0, v1
  ret v2
}
func @and sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = and v0, v1
  ret v2
}
func @or sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = or v0, v1
  ret v2
}
func @xor sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = xor v0, v1
  ret v2
}
func @shl sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = shl v0, v1
  ret v2
}
func @shr sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = shr v0, v1
  ret v2
}
func @sar sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sar v0, v1
  ret v2
}
func @sdiv sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sdiv v0, v1
  ret v2
}
func @srem sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = srem v0, v1
  ret v2
}
func @udiv sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = udiv v0, v1
  ret v2
}
func @urem sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = urem v0, v1
  ret v2
}
func @neg sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = neg v1
  ret v2
}
func @not sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = not v1
  ret v2
}
func @sext8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext8 v1
  ret v2
}
func @sext16 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext16 v1
  ret v2
}
func @sext32 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = sext32 v1
  ret v2
}
func @zext8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext8 v1
  ret v2
}
func @zext16 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext16 v1
  ret v2
}
func @zext32 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = zext32 v1
  ret v2
}
func @popcnt sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = popcnt v1
  ret v2
}
func @icmp_eq sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.eq v0, v1
  ret v2
}
func @icmp_ne sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.ne v0, v1
  ret v2
}
func @icmp_lt sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  ret v2
}
func @icmp_le sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.le v0, v1
  ret v2
}
func @icmp_gt sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.gt v0, v1
  ret v2
}
func @icmp_ge sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.ge v0, v1
  ret v2
}
func @icmp_ult sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.ult v0, v1
  ret v2
}
func @icmp_ule sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.ule v0, v1
  ret v2
}
func @icmp_ugt sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.ugt v0, v1
  ret v2
}
func @icmp_uge sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.uge v0, v1
  ret v2
}
func @select sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  v3: i64 = select v2, v0, v1
  ret v3
}
func @loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v2] [b1: v6]
  v4: i64 = phi [b0: v2] [b1: v5]
  v5: i64 = add v4, v3
  v7: i64 = const 1
  v6: i64 = add v3, v7
  v8: i64 = icmp.lt v6, v0
  brif v8, b1, b2
b2:
  ret v5
}
func @swap sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  br b1
b1:
  v3: i64 = phi [b0: v0] [b1: v4]
  v4: i64 = phi [b0: v1] [b1: v3]
  v5: i64 = phi [b0: v2] [b1: v6]
  v7: i64 = const 1
  v6: i64 = add v5, v7
  v8: i64 = const 3
  v9: i64 = icmp.lt v6, v8
  brif v9, b1, b2
b2:
  v10: i64 = shl v3, v8
  v11: i64 = add v10, v4
  ret v11
}
func @memory sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v1 !w
  store.4 v2 + 8, v0 !w
  store.1 v2 + 9, v1 !w
  v3: i64 = load.4s v2 + 4 !w
  v4: i64 = load.2 v2 + 8 !w
  v5: i64 = load.1s v2 + 9 !w
  v6: i64 = add v3, v4
  v7: i64 = add v6, v5
  ret v7
}
func @copy sysv (int, int) -> (int) {
  obj o0 16 align 8 words 0
  obj o1 16 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = oaddr o1 + 0
  store.8 v2 + 0, v0 !w
  store.8 v2 + 8, v1 !w
  memcpy v3, v2, 16 !w
  memzero v2, 8 !w
  v4: i64 = load.8 v3 + 8 !w
  v5: i64 = load.8 v2 + 0 !w
  v6: i64 = load.8 v3 + 0 !w
  v7: i64 = add v4, v5
  v8: i64 = add v7, v6
  ret v8
}
func @indexed sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  store.8 v2 + v0*8 + 16, v1 !w
  v3: i64 = const 72
  v4: i64 = add v2, v3
  v5: i64 = load.8 v4 + 0 !w
  ret v5
}
func @unknown sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = load.8 v2 + 0 !w
  v4: i64 = load.8 v2 + 0 !w
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @call sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  store.8 v2 + 0, v0 !w
  v3: i64 = call @callee sysv (v0, v1) -> int
  v4: i64 = load.8 v2 + 0 !w
  v5: i64 = icmp.eq v4, v0
  ret v5
}
func @private sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  v3: i64 = call @callee sysv (v0, v1) -> int
  v4: i64 = load.8 v2 + 0 !w
  v5: i64 = icmp.eq v4, v0
  ret v5
}
func @escaped sysv (int, int) -> (int) {
  obj o0 8 align 8 words 0
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  store.8 v2 + 0, v0 !w
  v3: i64 = call @callee sysv (v2, v1) -> int
  v4: i64 = load.8 v2 + 0 !w
  v5: i64 = icmp.eq v4, v0
  ret v5
}
func @trap sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  trap 3
}
func @fault sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = load.8 v2 + 0 !w
  ret v3
}
func @zero sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = sdiv v0, v2
  ret v3
}
func @fadd sysv () -> (int) {
b0: ; entry
  v0: i64 = const 4609434218613702656
  v1: i64 = const 4612248968380809216
  v2: f64 = bitcast v0
  v3: f64 = bitcast v1
  v4: f64 = fadd v2, v3
  v5: f64 = fmul v4, v3
  v6: f64 = fsub v5, v2
  v7: f64 = fdiv v6, v3
  v8: i64 = bitcast v7
  ret v8
}
func @fsingle sysv () -> (int) {
b0: ; entry
  v0: i64 = const 1069547520
  v1: i64 = const 1036831949
  v2: f32 = bitcast v0
  v3: f32 = bitcast v1
  v4: f32 = fadd v2, v3
  v5: f64 = fext v4
  v6: i64 = bitcast v5
  ret v6
}
func @fcmp sysv () -> (int) {
b0: ; entry
  v0: i64 = const 4609434218613702656
  v1: i64 = const 9221120237041090560
  v2: f64 = bitcast v0
  v3: f64 = bitcast v1
  v4: i64 = fcmp.lt v2, v3
  v5: i64 = fcmp.ne v2, v3
  v6: i64 = fcmp.ge v3, v2
  v7: i64 = fcmp.le v2, v2
  v8: i64 = shl v5, v7
  v9: i64 = add v8, v4
  v10: i64 = add v9, v6
  v11: i64 = shl v10, v7
  v12: i64 = add v11, v7
  ret v12
}

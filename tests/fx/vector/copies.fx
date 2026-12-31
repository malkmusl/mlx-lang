func @sized sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 24
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  v4: i64 = load.8 v3 + 16 !w
  ret v4
}
func @zeros sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 40
  v3: i64 = const 256
  v4: i64 = call @memset sysv (v1, v3, v2) -> int
  ret v4
}
func @nothing sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @asked sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @large sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 72
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @filled sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 1
  v2: i64 = const 16
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @moved sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 16
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @leastf sysv (f32, f32) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f32 = param float 1
  v2: f32 = call @fminf sysv (v0, v1) -> float
  ret v2
}
func @most sysv (f64, f64) -> (float) {
b0: ; entry
  v0: f64 = param float 0
  v1: f64 = param float 1
  v2: f64 = call @fmax sysv (v1, v0) -> float
  ret v2
}
func @sizes sysv (f32, f64) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f64 = param float 1
  v2: f32 = call @fabsf sysv (v0) -> float
  v3: f64 = call @fabs sysv (v1) -> float
  v4: f64 = fext v2
  v5: f64 = fmul v3, v4
  ret v5
}
func @others sysv (f32, f32) -> (float) {
b0: ; entry
  v0: f32 = param float 0
  v1: f32 = param float 1
  v2: f32 = call @fmin sysv (v0, v1) -> float
  v3: f32 = call @fminf sysv (v2) -> float
  v4: f32 = call @fmaxfs sysv (v3, v0) -> float
  v5: f32 = call @sqrtf sysv (v4) -> float
  v6: f32 = call @_Z5fabsff sysv (v5) -> float
  ret v6
}

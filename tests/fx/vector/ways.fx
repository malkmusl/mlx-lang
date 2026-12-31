func @nothing sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  brif v2, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v3: i64 = phi [b1: v0] [b2: v0]
  ret v3
}
func @oneway sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  brif v2, b1, b2
b1:
  br b2
b2:
  v3: i64 = add v0, v1
  ret v3
}
func @chosen sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  brif v2, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v3: i64 = phi [b1: v0] [b2: v1]
  ret v3
}
func @writes sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = icmp.lt v0, v1
  brif v2, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  br b3
b3:
  ret v0
}

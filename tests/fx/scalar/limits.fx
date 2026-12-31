func @saturated sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = add v0, v1
  v3: i64 = const -2147483648
  v4: i64 = icmp.lt v2, v3
  v5: i64 = select v4, v3, v2
  v6: i64 = const 2147483647
  v7: i64 = icmp.gt v2, v6
  v8: i64 = select v7, v6, v5
  ret v8
}
func @in_a_loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 15
  v4: i64 = and v0, v3
  v5: i64 = const 1
  v6: i64 = const 2147483647
  br b1
b1:
  v7: i64 = phi [b0: v2] [b1: v12]
  v8: i64 = phi [b0: v2] [b1: v11]
  v9: i64 = add v8, v1
  v10: i64 = icmp.gt v9, v6
  v11: i64 = select v10, v6, v9
  v12: i64 = add v7, v5
  v13: i64 = icmp.lt v12, v4
  brif v13, b1, b2
b2:
  ret v11
}
func @beside sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483648
  v3: i64 = icmp.ge v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v2, v0
  ret v5
}
func @turned sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483647
  v3: i64 = icmp.le v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v0, v2
  ret v5
}
func @turned_below sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -2147483648
  v3: i64 = icmp.ge v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v0, v4
  ret v5
}
; --- and where it must not
func @another_limit sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32767
  v3: i64 = icmp.gt v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v2, v0
  ret v5
}
func @unsigned sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483647
  v3: i64 = icmp.ugt v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v2, v0
  ret v5
}
func @no_constant sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483647
  v3: i64 = icmp.gt v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v1, v0
  ret v5
}
func @usual_way_constant sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483647
  v3: i64 = icmp.gt v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v1, v4
  ret v5
}
func @asked_elsewhere sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483647
  v3: i64 = icmp.gt v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v2, v0
  v6: i64 = add v5, v3
  ret v6
}
func @equal sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2147483647
  v3: i64 = icmp.eq v0, v2
  v4: i64 = const 7
  v5: i64 = select v3, v4, v0
  ret v5
}

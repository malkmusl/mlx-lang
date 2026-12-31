func @chain sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  brif v0, b1, b2
b1:
  br b3
b2:
  v3: i64 = load.8 v1 + 0 !w
  br b3
b3:
  v4: i64 = phi [b1: v2] [b2: v3]
  br b4
b4:
  br b5
b5:
  br b6
b6:
  v5: i64 = phi [b5: v4] [b7: v7]
  v6: i64 = icmp.ult v5, v0
  brif v6, b7, b8
b7:
  v7: i64 = add v5, v2
  br b6
b8:
  ret v5
}
func @phis sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 2
  brif v0, b1, b2
b1:
  v4: i64 = load.8 v0 + 0 !w
  brif v4, b3, b4
b2:
  v5: i64 = load.8 v0 + 8 !w
  brif v5, b4, b5
b3:
  store.8 v0 + 16, v1 !w
  br b6
b4:
  v6: i64 = phi [b1.1: v4] [b2: v5]
  br b6
b5:
  store.8 v0 + 24, v1 !w
  br b6
b6:
  v7: i64 = phi [b3: v2] [b4: v6] [b5: v3]
  v8: i64 = add v7, v1
  ret v8
}
func @phis_read_elsewhere sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 2
  brif v0, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  store.8 v0 + 8, v1 !w
  br b3
b3:
  v4: i64 = phi [b1: v2] [b2: v3]
  br b4
b4:
  v5: i64 = phi [b3: v4] [b5: v6]
  v6: i64 = add v5, v4
  store.8 v0 + 16, v6 !w
  brif v5, b5, b6
b5:
  store.8 v0 + 24, v6 !w
  br b4
b6:
  ret v4
}
func @ways_agree sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v2: i64 = phi [b1: v1] [b2: v1]
  v3: i64 = add v2, v0
  ret v3
}
func @ways_differ sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  br b3
b2:
  br b3
b3:
  v2: i64 = phi [b1: v1] [b2: v0]
  v3: i64 = add v2, v0
  ret v3
}
func @header_stays sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  brif v0, b1, b2
b1:
  store.8 v0 + 0, v1 !w
  br b3
b2:
  br b3
b3:
  br b4
b4:
  v3: i64 = phi [b3: v1] [b5: v4] [b6: v4]
  v4: i64 = sub v3, v2
  store.8 v0 + 8, v4 !w
  v5: i64 = icmp.gt v4, v2
  brif v5, b7, b8
b7:
  v6: i64 = load.8 v0 + 16 !w
  brif v6, b5, b6
b5:
  br b4
b6:
  store.8 v0 + 24, v4 !w
  br b4
b8:
  ret v4
}
func @table_ways_stay sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 2
  v4: i64 = const 3
  switch v0, b4 [b1, b2, b3, b1]
b1:
  br b5
b2:
  br b5
b3:
  br b5
b4:
  store.8 v1 + 0, v0 !w
  br b5
b5:
  v5: i64 = phi [b1: v2] [b2: v3] [b3: v4] [b4: v0]
  ret v5
}
func @table_ways_go sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  switch v0, b4 [b1, b2, b3, b1]
b1:
  br b5
b2:
  br b5
b3:
  store.8 v1 + 8, v0 !w
  br b5
b4:
  store.8 v1 + 0, v0 !w
  br b5
b5:
  store.8 v1 + 16, v1 !w
  ret
}
func @returns_one sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 2
  brif v0, b1, b2
b1:
  store.8 v1 + 0, v0 !w
  ret v2
b2:
  brif v1, b3, b4
b3:
  store.8 v1 + 8, v0 !w
  ret v3
b4:
  ret v0
}
func @many_copies_stay sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = const 2
  v4: i64 = const 3
  brif v0, b1, b2
b1:
  store.8 v1 + 0, v0 !w
  br b7
b2:
  brif v1, b3, b4
b3:
  store.8 v1 + 8, v0 !w
  br b7
b4:
  v5: i64 = load.8 v0 + 0 !w
  brif v5, b5, b6
b5:
  store.8 v1 + 16, v0 !w
  br b7
b6:
  store.8 v1 + 24, v0 !w
  br b8
b7:
  br b8
b8:
  v6: i64 = phi [b6: v5] [b7: v2]
  v7: i64 = phi [b6: v3] [b7: v4]
  v8: i64 = add v6, v7
  ret v8
}

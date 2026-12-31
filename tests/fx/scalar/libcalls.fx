func @copy0 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy1 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy2 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy3 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy4 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 4
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy5 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 5
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy7 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 7
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy11 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 11
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy12 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 12
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy16 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 16
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy24 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 24
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy40 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 40
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy64 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 64
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy65 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 65
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @copy_any sysv (int, int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = param int 2
  v3: i64 = call @memcpy sysv (v0, v1, v2) -> int
  ret v3
}
func @move0 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move1 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move3 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move4 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 4
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move6 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 6
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move13 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 13
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move16 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 16
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move31 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 31
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move32 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move33 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 33
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @move_apart sysv (int, int) -> (int) {
b0: ; entry
  obj o0 48 align 8 words 0
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = const 40
  v4: i64 = call @memmove sysv (v2, v0, v3) -> int
  v5: i64 = load.8 v2 + 32 !o0
  ret v5
}
func @move_within sysv (int, int) -> (int) {
b0: ; entry
  obj o0 96 align 8 words 0
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = oaddr o0 + 0
  v3: i64 = const 40
  store.8 v2 + 0, v0 !o0
  store.8 v2 + 32, v1 !o0
  v4: i64 = add v2, v3
  v5: i64 = const 8
  v6: i64 = add v2, v5
  v7: i64 = call @memmove sysv (v6, v2, v3) -> int
  v8: i64 = load.8 v2 + 40 !o0
  ret v8
}
func @zero0 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 0
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @zero1 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @zero3 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 3
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @zero8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 8
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @zero24 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 24
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @zero128 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 128
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @zero129 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 129
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill1 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 1
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill3 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 3
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill7 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 7
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 8
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill20 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 20
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill32 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 32
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill33 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const -86
  v3: i64 = const 33
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill_wide sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 65543
  v3: i64 = const 5
  v4: i64 = call @memset sysv (v0, v2, v3) -> int
  ret v4
}
func @fill_any1 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @fill_any2 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @fill_any6 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 6
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @fill_any8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @fill_any12 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 12
  v3: i64 = call @memset sysv (v0, v1, v2) -> int
  ret v3
}
func @bzero sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 24
  call @bzero sysv (v0, v1) -> none
  v2: i64 = load.8 v0 + 16
  ret v2
}
func @compare0 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  ret v3
}
func @compare1 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 1
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  ret v3
}
func @compare_order sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 4
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  ret v3
}
func @equal2 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 2
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @equal3 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 3
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @equal8 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @equal15 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 15
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @equal32 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 32
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @equal33 sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 33
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @equal_branch sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 12
  v3: i64 = call @bcmp sysv (v0, v1, v2) -> int
  brif v3, b1, b2
b1:
  ret v0
b2:
  ret v1
}
func @equal_twice sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.ne v3, v4
  v6: i64 = icmp.lt v3, v4
  v7: i64 = add v5, v6
  ret v7
}
func @equal_text sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = gaddr $1000 + 7
  v2: i64 = const 5
  v3: i64 = call @memcmp sysv (v0, v1, v2) -> int
  v4: i64 = const 0
  v5: i64 = icmp.eq v3, v4
  ret v5
}
func @length sysv () -> (int) {
b0: ; entry
  v0: i64 = gaddr $1000 + 0
  v1: i64 = call @strlen sysv (v0) -> int
  v2: i64 = const 7
  v3: i64 = add v0, v2
  v4: i64 = call @strlen sysv (v3) -> int
  v5: i64 = mul v1, v4
  ret v5
}
func @length_unknown sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = call @strlen sysv (v0) -> int
  v2: i64 = gaddr $1002 + 1
  v3: i64 = call @strlen sysv (v2) -> int
  v4: i64 = add v1, v3
  v5: i64 = gaddr $1004 + 0
  v6: i64 = call @strlen sysv (v5) -> int
  v7: i64 = add v4, v6
  ret v7
}
func @length_unread sysv (int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = call @strlen sysv (v0) -> int
  ret v0
}
func @other sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memcpz sysv (v0, v1, v2) -> int
  ret v3
}
func @few sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = call @memcpy sysv (v0, v1) -> int
  ret v2
}
func @memcpy sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 8
  v3: i64 = call @memmove sysv (v0, v1, v2) -> int
  ret v3
}
func @stopped sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  brif v0, b1, b2
b1:
  v2: i64 = load.8 v0 + 0
  br b3
b2:
  call @stop sysv (v1) -> none
  store.8 v1 + 0, v1
  br b3
b3:
  v3: i64 = phi [b1: v2] [b2: v1]
  ret v3
}
func @stopped_loop sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = const 0
  v3: i64 = const 1
  br b1
b1:
  v4: i64 = phi [b0: v2] [b2.1: v5]
  brif v0, b2, b3
b2:
  v5: i64 = add v4, v3
  call @stop sysv (v5) -> none
  brif v1, b3, b1
b3:
  v6: i64 = phi [b1.1: v4] [b2: v5]
  ret v6
}
func @between sysv (int, int) -> (int) {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.8 v0 + 0
  v3: i64 = call @strcmp sysv (v0, v1) -> int
  v4: i64 = load.8 v0 + 0
  v5: i64 = add v2, v4
  v6: i64 = add v5, v3
  ret v6
}

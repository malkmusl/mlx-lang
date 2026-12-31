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
func @more_nodes_than_the_list_held sysv (int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = const 1
  v2: i64 = const 2
  store.1 v0 + 0, v1 !w
  store.1 v0 + 1, v2 !w
  store.1 v0 + 2, v1 !w
  store.1 v0 + 3, v2 !w
  store.1 v0 + 4, v1 !w
  store.1 v0 + 5, v2 !w
  store.1 v0 + 6, v1 !w
  store.1 v0 + 7, v2 !w
  store.1 v0 + 8, v1 !w
  store.1 v0 + 9, v2 !w
  store.1 v0 + 10, v1 !w
  store.1 v0 + 11, v2 !w
  store.1 v0 + 12, v1 !w
  store.1 v0 + 13, v2 !w
  store.1 v0 + 14, v1 !w
  store.1 v0 + 15, v2 !w
  store.1 v0 + 16, v1 !w
  store.1 v0 + 17, v2 !w
  store.1 v0 + 18, v1 !w
  store.1 v0 + 19, v2 !w
  store.1 v0 + 20, v1 !w
  store.1 v0 + 21, v2 !w
  store.1 v0 + 22, v1 !w
  store.1 v0 + 23, v2 !w
  store.1 v0 + 24, v1 !w
  store.1 v0 + 25, v2 !w
  store.1 v0 + 26, v1 !w
  store.1 v0 + 27, v2 !w
  store.1 v0 + 28, v1 !w
  store.1 v0 + 29, v2 !w
  store.1 v0 + 30, v1 !w
  store.1 v0 + 31, v2 !w
  store.1 v0 + 32, v1 !w
  store.1 v0 + 33, v2 !w
  store.1 v0 + 34, v1 !w
  store.1 v0 + 35, v2 !w
  store.1 v0 + 36, v1 !w
  store.1 v0 + 37, v2 !w
  store.1 v0 + 38, v1 !w
  store.1 v0 + 39, v2 !w
  store.1 v0 + 40, v1 !w
  store.1 v0 + 41, v2 !w
  store.1 v0 + 42, v1 !w
  store.1 v0 + 43, v2 !w
  store.1 v0 + 44, v1 !w
  store.1 v0 + 45, v2 !w
  store.1 v0 + 46, v1 !w
  store.1 v0 + 47, v2 !w
  store.1 v0 + 48, v1 !w
  store.1 v0 + 49, v2 !w
  store.1 v0 + 50, v1 !w
  store.1 v0 + 51, v2 !w
  store.1 v0 + 52, v1 !w
  store.1 v0 + 53, v2 !w
  store.1 v0 + 54, v1 !w
  store.1 v0 + 55, v2 !w
  store.1 v0 + 56, v1 !w
  store.1 v0 + 57, v2 !w
  store.1 v0 + 58, v1 !w
  store.1 v0 + 59, v2 !w
  store.1 v0 + 60, v1 !w
  store.1 v0 + 61, v2 !w
  store.1 v0 + 62, v1 !w
  store.1 v0 + 63, v2 !w
  store.1 v0 + 64, v1 !w
  store.1 v0 + 65, v2 !w
  store.1 v0 + 66, v1 !w
  store.1 v0 + 67, v2 !w
  store.1 v0 + 68, v1 !w
  store.1 v0 + 69, v2 !w
  store.1 v0 + 70, v1 !w
  store.1 v0 + 71, v2 !w
  store.1 v0 + 72, v1 !w
  store.1 v0 + 73, v2 !w
  store.1 v0 + 74, v1 !w
  store.1 v0 + 75, v2 !w
  store.1 v0 + 76, v1 !w
  store.1 v0 + 77, v2 !w
  store.1 v0 + 78, v1 !w
  store.1 v0 + 79, v2 !w
  store.1 v0 + 80, v1 !w
  store.1 v0 + 81, v2 !w
  store.1 v0 + 82, v1 !w
  store.1 v0 + 83, v2 !w
  store.1 v0 + 84, v1 !w
  store.1 v0 + 85, v2 !w
  store.1 v0 + 86, v1 !w
  store.1 v0 + 87, v2 !w
  store.1 v0 + 88, v1 !w
  store.1 v0 + 89, v2 !w
  store.1 v0 + 90, v1 !w
  store.1 v0 + 91, v2 !w
  store.1 v0 + 92, v1 !w
  store.1 v0 + 93, v2 !w
  store.1 v0 + 94, v1 !w
  store.1 v0 + 95, v2 !w
  store.1 v0 + 96, v1 !w
  store.1 v0 + 97, v2 !w
  store.1 v0 + 98, v1 !w
  store.1 v0 + 99, v2 !w
  store.1 v0 + 100, v1 !w
  store.1 v0 + 101, v2 !w
  store.1 v0 + 102, v1 !w
  store.1 v0 + 103, v2 !w
  store.1 v0 + 104, v1 !w
  store.1 v0 + 105, v2 !w
  store.1 v0 + 106, v1 !w
  store.1 v0 + 107, v2 !w
  store.1 v0 + 108, v1 !w
  store.1 v0 + 109, v2 !w
  store.1 v0 + 110, v1 !w
  store.1 v0 + 111, v2 !w
  store.1 v0 + 112, v1 !w
  store.1 v0 + 113, v2 !w
  store.1 v0 + 114, v1 !w
  store.1 v0 + 115, v2 !w
  store.1 v0 + 116, v1 !w
  store.1 v0 + 117, v2 !w
  store.1 v0 + 118, v1 !w
  store.1 v0 + 119, v2 !w
  store.1 v0 + 120, v1 !w
  store.1 v0 + 121, v2 !w
  store.1 v0 + 122, v1 !w
  store.1 v0 + 123, v2 !w
  store.1 v0 + 124, v1 !w
  store.1 v0 + 125, v2 !w
  store.1 v0 + 126, v1 !w
  store.1 v0 + 127, v2 !w
  store.1 v0 + 128, v1 !w
  store.1 v0 + 129, v2 !w
  store.1 v0 + 130, v1 !w
  store.1 v0 + 131, v2 !w
  store.1 v0 + 132, v1 !w
  store.1 v0 + 133, v2 !w
  store.1 v0 + 134, v1 !w
  store.1 v0 + 135, v2 !w
  store.1 v0 + 136, v1 !w
  store.1 v0 + 137, v2 !w
  store.1 v0 + 138, v1 !w
  store.1 v0 + 139, v2 !w
  store.1 v0 + 140, v1 !w
  store.1 v0 + 141, v2 !w
  store.1 v0 + 142, v1 !w
  store.1 v0 + 143, v2 !w
  store.1 v0 + 144, v1 !w
  store.1 v0 + 145, v2 !w
  store.1 v0 + 146, v1 !w
  store.1 v0 + 147, v2 !w
  store.1 v0 + 148, v1 !w
  store.1 v0 + 149, v2 !w
  store.1 v0 + 150, v1 !w
  store.1 v0 + 151, v2 !w
  store.1 v0 + 152, v1 !w
  store.1 v0 + 153, v2 !w
  store.1 v0 + 154, v1 !w
  store.1 v0 + 155, v2 !w
  store.1 v0 + 156, v1 !w
  store.1 v0 + 157, v2 !w
  store.1 v0 + 158, v1 !w
  store.1 v0 + 159, v2 !w
  store.1 v0 + 160, v1 !w
  store.1 v0 + 161, v2 !w
  store.1 v0 + 162, v1 !w
  store.1 v0 + 163, v2 !w
  store.1 v0 + 164, v1 !w
  store.1 v0 + 165, v2 !w
  store.1 v0 + 166, v1 !w
  store.1 v0 + 167, v2 !w
  store.1 v0 + 168, v1 !w
  store.1 v0 + 169, v2 !w
  store.1 v0 + 170, v1 !w
  store.1 v0 + 171, v2 !w
  store.1 v0 + 172, v1 !w
  store.1 v0 + 173, v2 !w
  store.1 v0 + 174, v1 !w
  store.1 v0 + 175, v2 !w
  store.1 v0 + 176, v1 !w
  store.1 v0 + 177, v2 !w
  store.1 v0 + 178, v1 !w
  store.1 v0 + 179, v2 !w
  store.1 v0 + 180, v1 !w
  store.1 v0 + 181, v2 !w
  store.1 v0 + 182, v1 !w
  store.1 v0 + 183, v2 !w
  store.1 v0 + 184, v1 !w
  store.1 v0 + 185, v2 !w
  store.1 v0 + 186, v1 !w
  store.1 v0 + 187, v2 !w
  store.1 v0 + 188, v1 !w
  store.1 v0 + 189, v2 !w
  store.1 v0 + 190, v1 !w
  store.1 v0 + 191, v2 !w
  store.1 v0 + 192, v1 !w
  store.1 v0 + 193, v2 !w
  store.1 v0 + 194, v1 !w
  store.1 v0 + 195, v2 !w
  store.1 v0 + 196, v1 !w
  store.1 v0 + 197, v2 !w
  store.1 v0 + 198, v1 !w
  store.1 v0 + 199, v2 !w
  store.1 v0 + 200, v1 !w
  store.1 v0 + 201, v2 !w
  store.1 v0 + 202, v1 !w
  store.1 v0 + 203, v2 !w
  store.1 v0 + 204, v1 !w
  store.1 v0 + 205, v2 !w
  store.1 v0 + 206, v1 !w
  store.1 v0 + 207, v2 !w
  store.1 v0 + 208, v1 !w
  store.1 v0 + 209, v2 !w
  store.1 v0 + 210, v1 !w
  store.1 v0 + 211, v2 !w
  store.1 v0 + 212, v1 !w
  store.1 v0 + 213, v2 !w
  store.1 v0 + 214, v1 !w
  store.1 v0 + 215, v2 !w
  store.1 v0 + 216, v1 !w
  store.1 v0 + 217, v2 !w
  store.1 v0 + 218, v1 !w
  store.1 v0 + 219, v2 !w
  store.1 v0 + 220, v1 !w
  store.1 v0 + 221, v2 !w
  store.1 v0 + 222, v1 !w
  store.1 v0 + 223, v2 !w
  store.1 v0 + 224, v1 !w
  store.1 v0 + 225, v2 !w
  store.1 v0 + 226, v1 !w
  store.1 v0 + 227, v2 !w
  store.1 v0 + 228, v1 !w
  store.1 v0 + 229, v2 !w
  store.1 v0 + 230, v1 !w
  store.1 v0 + 231, v2 !w
  store.1 v0 + 232, v1 !w
  store.1 v0 + 233, v2 !w
  store.1 v0 + 234, v1 !w
  store.1 v0 + 235, v2 !w
  store.1 v0 + 236, v1 !w
  store.1 v0 + 237, v2 !w
  store.1 v0 + 238, v1 !w
  store.1 v0 + 239, v2 !w
  store.1 v0 + 240, v1 !w
  store.1 v0 + 241, v2 !w
  store.1 v0 + 242, v1 !w
  store.1 v0 + 243, v2 !w
  store.1 v0 + 244, v1 !w
  store.1 v0 + 245, v2 !w
  store.1 v0 + 246, v1 !w
  store.1 v0 + 247, v2 !w
  store.1 v0 + 248, v1 !w
  store.1 v0 + 249, v2 !w
  store.1 v0 + 250, v1 !w
  store.1 v0 + 251, v2 !w
  store.1 v0 + 252, v1 !w
  store.1 v0 + 253, v2 !w
  store.1 v0 + 254, v1 !w
  store.1 v0 + 255, v2 !w
  store.1 v0 + 256, v1 !w
  store.1 v0 + 257, v2 !w
  store.1 v0 + 258, v1 !w
  store.1 v0 + 259, v2 !w
  store.1 v0 + 260, v1 !w
  store.1 v0 + 261, v2 !w
  store.1 v0 + 262, v1 !w
  store.1 v0 + 263, v2 !w
  store.1 v0 + 264, v1 !w
  store.1 v0 + 265, v2 !w
  store.1 v0 + 266, v1 !w
  store.1 v0 + 267, v2 !w
  store.1 v0 + 268, v1 !w
  store.1 v0 + 269, v2 !w
  store.1 v0 + 270, v1 !w
  store.1 v0 + 271, v2 !w
  store.1 v0 + 272, v1 !w
  store.1 v0 + 273, v2 !w
  store.1 v0 + 274, v1 !w
  store.1 v0 + 275, v2 !w
  store.1 v0 + 276, v1 !w
  store.1 v0 + 277, v2 !w
  store.1 v0 + 278, v1 !w
  store.1 v0 + 279, v2 !w
  store.1 v0 + 280, v1 !w
  store.1 v0 + 281, v2 !w
  store.1 v0 + 282, v1 !w
  store.1 v0 + 283, v2 !w
  store.1 v0 + 284, v1 !w
  store.1 v0 + 285, v2 !w
  store.1 v0 + 286, v1 !w
  store.1 v0 + 287, v2 !w
  store.1 v0 + 288, v1 !w
  store.1 v0 + 289, v2 !w
  store.1 v0 + 290, v1 !w
  store.1 v0 + 291, v2 !w
  store.1 v0 + 292, v1 !w
  store.1 v0 + 293, v2 !w
  store.1 v0 + 294, v1 !w
  store.1 v0 + 295, v2 !w
  store.1 v0 + 296, v1 !w
  store.1 v0 + 297, v2 !w
  store.1 v0 + 298, v1 !w
  store.1 v0 + 299, v2 !w
  ret
}
func @widened sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.1 v1 + 3 !w
  v3: i64 = load.1 v1 + 4 !w
  store.4 v0 + 0, v2 !w
  store.4 v0 + 4, v3 !w
  v4: i64 = load.2 v1 + 8 !w
  v5: i64 = load.2 v1 + 10 !w
  store.4 v0 + 8, v4 !w
  store.4 v0 + 12, v5 !w
  ret
}
func @widened_signed sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.1s v1 + 3 !w
  v3: i64 = load.1s v1 + 4 !w
  store.2 v0 + 0, v2 !w
  store.2 v0 + 2, v3 !w
  ret
}
func @narrowed sysv (int, int) -> () {
b0: ; entry
  v0: i64 = param int 0
  v1: i64 = param int 1
  v2: i64 = load.4 v1 + 0 !w
  v3: i64 = load.4 v1 + 4 !w
  store.2 v0 + 0, v2 !w
  store.2 v0 + 2, v3 !w
  ret
}

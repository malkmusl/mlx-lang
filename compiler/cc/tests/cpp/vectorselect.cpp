// GCC vector types in C++ (compiler/cc/vector.mlx): what g++'s build prints.
#include <stdio.h>
typedef float f4 __attribute__((vector_size(16)));
typedef int i4 __attribute__((vector_size(16)));
typedef unsigned char b16 __attribute__((vector_size(16)));
int calls = 0;
static f4 side(f4 v) { calls++; return v; }
int main() {
    f4 a = {1, -2, 0, 4}, b = {0, 5, 0, -1}; i4 i = {0, 3, 0, -1}, j = {1, 1, 0, 0};
    i4 l1 = a && b, l2 = a || b, l3 = i && j, l4 = i || j, l5 = (a < b) && (i == j), l6 = i && 1, l7 = 0 || j;
    f4 s1 = (a < b) ? a : b; f4 s2 = i ? side(a) : side(b); i4 s3 = (a > b) ? i : j; i4 s4 = j ? 7 : i; f4 s5 = (a == b) ? 1.5f : a; i4 s6 = (i > j) ? 1 : 0;
    b16 x = {1, 0, 3}, y = {9, 9, 9, 9}; b16 s7 = x ? x : y;
    printf("%d %d %d %d | %d %d %d %d | %d %d | %d %d | %d %d | %d %d | %d %d\n", l1[0], l1[1], l1[2], l1[3], l2[0], l2[1], l2[2], l2[3], l3[1], l3[3], l4[0], l4[2], l5[0], l5[2], l6[0], l6[1], l7[0], l7[2]);
    printf("%g %g %g %g | %g %g %g | %d %d %d | %d %d | %g %g | %d %d | %d %d %d %d | calls %d\n", s1[0], s1[1], s1[2], s1[3], s2[0], s2[1], s2[2], s3[0], s3[1], s3[3], s4[0], s4[3], s5[2], s5[0], s6[1], s6[0], s7[0], s7[1], s7[2], s7[3], calls);
}

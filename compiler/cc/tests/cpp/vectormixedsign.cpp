// GCC vector types in C++ (compiler/cc/vector.mlx): what g++'s build prints.
#include <stdio.h>
typedef unsigned char b16 __attribute__((vector_size(16)));
typedef signed char c16 __attribute__((vector_size(16)));
typedef unsigned u4 __attribute__((vector_size(16)));
typedef int i4 __attribute__((vector_size(16)));
int main() {
    volatile unsigned char s[16] = {0, 1, 200, 255, 7, 0}; b16 a; c16 c; for (int i = 0; i < 16; i++) { a[i] = s[i]; c[i] = (signed char)(s[i] + 100); }
    auto g1 = a > c; auto g2 = c > a; auto g3 = a <= c; auto g4 = c < a; auto d1 = a / (c | 1); auto d2 = c / (a | 1); auto sh = c >> a; auto sh2 = a >> (c & 7); auto m = c * a;
    for (int i = 0; i < 6; i++) printf("%d %d %d %d %d %d %d %d %d\n", (int)g1[i], (int)g2[i], (int)g3[i], (int)g4[i], (int)d1[i], (int)d2[i], (int)sh[i], (int)sh2[i], (int)m[i]);
    u4 u = {1, 0x80000000u, 5, 0xffffffffu}; i4 w = {-1, 1, 5, 0}; auto x = u > w; auto y = w > u; auto z = w >> u; printf("%d %d %d %d %d %d %d %d %d\n", x[0], x[1], x[3], y[0], y[1], y[3], z[0], (int)sizeof(u / w), (u % (w | 1))[0]);
}

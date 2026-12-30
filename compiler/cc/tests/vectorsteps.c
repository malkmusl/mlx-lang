#include <stdio.h>
typedef int i4 __attribute__((vector_size(16)));
typedef float f4 __attribute__((vector_size(16)));
typedef unsigned char b4 __attribute__((vector_size(4)));
int main(void) {
    i4 a = {1, 2, 3, 4}, arr[2] = {{0, 0, 0, 0}, {9, 9, 9, 9}}; int k = 0;
    i4 b = a++; i4 c = ++a; i4 d = a--; i4 e = --a; arr[k++]++; --arr[k];
    f4 f = {0.5f, 1.5f, -1, 0}; f4 g = f++; f--; ++f;
    b4 s = {255, 0, 1, 2}; s++; b4 t = s--;
    printf("%d %d %d %d %d %d %d %d k=%d\n", b[0], c[1], d[2], e[3], a[0], arr[0][1], arr[1][2], a[3], k);
    printf("%g %g %g %g %d %d %d\n", g[0], f[1], f[2], f[3], s[0], t[0], t[1]);
    return 0;
}

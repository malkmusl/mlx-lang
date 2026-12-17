#include <stdio.h>

// Structs aligned to 16 passed in memory: each starts at a 16-byte
// boundary of the argument area (System V), after a padding word when
// the words before it are odd.
typedef struct __attribute__((aligned(16))) { unsigned char v[16]; } V;

__attribute__((noinline)) static long take(long a, long b, long c, long d, long e, long f, long g, V x, long h, V y) {
    long s = a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8;
    for (int i = 0; i < 16; i++) s += (long)x.v[i] * (i + 1) + (long)y.v[i] * (i + 17);
    return s;
}

__attribute__((noinline)) static V combine(V a, V b, V c, V d) {
    V r;
    for (int i = 0; i < 16; i++) r.v[i] = (unsigned char)(a.v[i] | b.v[i] | c.v[i] | d.v[i]);
    return r;
}

static V make(int seed) {
    V r;
    for (int i = 0; i < 16; i++) r.v[i] = (unsigned char)(seed * 7 + i * 13);
    return r;
}

int main(void) {
    V x = make(1), y = make(2);
    printf("%ld\n", take(1, 2, 3, 4, 5, 6, 7, x, 8, y));
    V r = combine(make(3), make(4), make(5), make(6));
    long s = 0;
    for (int i = 0; i < 16; i++) s = s * 3 + r.v[i];
    printf("%ld\n", s);
    return 0;
}

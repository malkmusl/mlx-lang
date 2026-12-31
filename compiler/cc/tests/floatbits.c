// A float's bits read as an integer are the low four bytes with zeros
// above them, also when the register held something there before: a
// conversion from an integer writes only the low four.
#include <stdio.h>
#include <string.h>
typedef unsigned long long ull;
__attribute__((noinline)) ull ofInt(long x) { float f = (float)x; unsigned b; memcpy(&b, &f, 4); return b; }
__attribute__((noinline)) int exponent(ull x, int shift) { union { float f; unsigned b; } u; u.f = (float)x; return (int)(u.b >> 23) + shift; }
__attribute__((noinline)) int above(double d) { float f = (float)d; unsigned b; memcpy(&b, &f, 4); return b > 0x3f800000u; }
__attribute__((noinline)) float turned(int x) { union { float f; unsigned b; } u; u.f = (float)x; u.b ^= 0x80000000u; return u.f; }
__attribute__((noinline)) ull both(int a, int b) { union { float f; unsigned b; } x, y; x.f = (float)a; y.f = (float)b; return (ull)x.b << 32 | y.b; }
__attribute__((noinline)) double fill(double x) { return x * 0x1.fffffffffffffp600; }
int main(void) {
    volatile double sink = 0;
    for (int k = 1; k < 5; k++) {
        sink = sink + fill(k);
        printf("%llx ", ofInt(k * 1000003L));
        sink = sink + fill(-k);
        printf("%d ", exponent(0x8000008000000001ull >> k, 37));
        sink = sink + fill(k);
        printf("%d ", above(k * 0.4));
        sink = sink + fill(-k);
        printf("%a ", (double)turned(k * 7));
        sink = sink + fill(k);
        printf("%llx\n", both(k, -k));
    }
    return 0;
}

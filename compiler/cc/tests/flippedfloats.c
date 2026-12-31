// The sign of a float turned, cleared or set: alone, in a sum, in rows,
// among known lanes; of zeroes, infinities and NaNs too, by their bits.
#include <stdio.h>
#include <string.h>

#define NOINLINE __attribute__((noinline))

typedef struct { float x, y; } Pair;
typedef struct { float x, y, w, h; } Four;
typedef struct { double x, y; } Wide;

NOINLINE float negated(float a) { return -a; }
NOINLINE double negatedWide(double a) { return -a; }
NOINLINE float cleared(float a) { return __builtin_fabsf(a); }
NOINLINE double clearedWide(double a) { return __builtin_fabs(a); }
NOINLINE float set(float a) { return -__builtin_fabsf(a); }
NOINLINE float inProduct(float a, float b) { return -a * b; }
NOINLINE float kept(float a, float* left) { *left = a; return -a + a * 2; }
NOINLINE Pair pair(Pair a) { Pair r = { -a.x, -a.y }; return r; }
NOINLINE void four(Four* o, const Four* a) { Four r = { -a->x, -a->y, -a->w, -a->h }; *o = r; }
NOINLINE void wide(Wide* o, const Wide* a) { Wide r = { -a->x, __builtin_fabs(a->y) }; *o = r; }
NOINLINE void translate(float* m, float x, float y) { m[0] = 1; m[1] = 0; m[2] = -x; m[3] = 0; m[4] = 1; m[5] = -y; m[6] = 0; m[7] = 1; }
NOINLINE void rotate(float* m, float s, float c) { m[0] = c; m[1] = -s; m[2] = s; m[3] = c; }
NOINLINE void ints(int* m, int x, int y) { m[0] = 1; m[1] = x; m[2] = -y; m[3] = 4; }
NOINLINE void mixed(unsigned* m, float x, unsigned y) { memcpy(m, &x, 4); m[1] = y; m[2] = 7; m[3] = 0; }
NOINLINE int close(float a, float b) { return __builtin_fabsf(a - b) < 0.001f; }
NOINLINE unsigned otherBits(float a) { unsigned u; memcpy(&u, &a, 4); return u ^ 0x00400000; }
NOINLINE float otherFloat(float a) { unsigned u; memcpy(&u, &a, 4); u ^= 0x00400000; memcpy(&a, &u, 4); return a; }
NOINLINE float withBits(float a) { unsigned u; memcpy(&u, &a, 4); u = (u & 0x7fffff) | 0x3f800000; memcpy(&a, &u, 4); return a; }

static unsigned bits(float a) { unsigned u; memcpy(&u, &a, 4); return u; }
static unsigned long long bitsWide(double a) { unsigned long long u; memcpy(&u, &a, 8); return u; }
static void row(const char* name, const float* m, int count) {
    printf("%s", name);
    for (int i = 0; i < count; i++) printf(" %08x", bits(m[i]));
    printf("\n");
}

int main(void) {
    float zero = 0, large = 3e38f;
    float values[7] = { 1.5f, -2.25f, 0.0f, -0.0f, large * 10, -large * 10, 1e-42f };
    for (int i = 0; i < 7; i++) {
        float v = values[i], left;
        printf("%08x: %08x %08x %08x %08x", bits(v), bits(negated(v)), bits(cleared(v)), bits(set(v)), bits(inProduct(v, 2)));
        printf(" %016llx %016llx", bitsWide(negatedWide(v)), bitsWide(clearedWide(v)));
        printf(" %08x %08x %08x", otherBits(v), bits(otherFloat(v)), bits(withBits(v)));
        if (i < 4) { float r = kept(v, &left); printf(" %08x %08x", bits(r), bits(left)); }
        printf("\n");
    }
    unsigned quiet = 0x7fc01234; float nan; memcpy(&nan, &quiet, 4);
    printf("nan %08x %08x %08x\n", bits(negated(nan)), bits(cleared(negated(nan))), bits(set(nan)));
    Pair p = { 1, -2 }; p = pair(p); row("pair", &p.x, 2);
    Four f = { 1, -2, zero, 4 }, g; four(&g, &f); row("four", &g.x, 4); four(&f, &f); row("four itself", &f.x, 4);
    Wide w = { 3, -4 }, v; wide(&v, &w); printf("wide %g %g\n", v.x, v.y);
    float m[8]; translate(m, 5, -6); row("translate", m, 8); rotate(m, 0.5f, 0.25f); row("rotate", m, 4);
    int n[4]; ints(n, 9, 8); printf("ints %d %d %d %d\n", n[0], n[1], n[2], n[3]);
    unsigned u[4]; mixed(u, 2.0f, 77); printf("mixed %08x %u %u %u\n", u[0], u[1], u[2], u[3]);
    printf("close %d %d %d\n", close(1, 1.0001f), close(1, 1.1f), close(1.0001f, 1));
    return 0;
}

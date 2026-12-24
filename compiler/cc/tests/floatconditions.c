// A floating value where a truth value is asked is true when it compares
// unequal to 0 (C11 6.8.4.1p2, 6.5.3.3p5, 6.5.13 to 6.5.15, 6.3.1.2): a
// NaN is, a fraction is, -0.0 is not. In constant expressions, in
// functions the LIR lowers and in ones only the stack machine does
// (variadic, with a long double, a wide integer divided).
#include <stdarg.h>
#include <stdio.h>
#define NOINLINE __attribute__((noinline))
#define NAN_ __builtin_nan("")

static int folded[] = { NAN_ ? 1 : 0, !NAN_, NAN_ && 1, __builtin_nanf("") || 0, (_Bool)NAN_, 0.5 ? 1 : 0, !0.5, 0.5 && 1, 0.25f || 0, (_Bool)0.5, 0.5L ? 1 : 0, !0.5L, -0.0 ? 1 : 0, !-0.0, (_Bool)-0.0f };
static double chosen_ = 0.5 ? 2.5 : 1.5;
_Static_assert(0.5 ? 1 : 0, "a fraction holds");

NOINLINE static int count(int n, ...) {
    va_list list;
    int set = 0;
    va_start(list, n);
    while (n-- > 0) {
        double d = va_arg(list, double);
        if (d) set += 1;
        set *= 2;
        set += d ? 1 : 0;
        set *= 2;
        set += !d;
        set *= 2;
        set += d && 1;
        set *= 2;
        set += 0 || d;
    }
    va_end(list);
    return set;
}
NOINLINE static int extended(long double d) {
    int loops = 0;
    for (; d && loops < 3;) loops++;
    do { loops += 10; } while (d && loops < 30);
    while (d) { loops += 100; break; }
    return loops * 100 + (d ? 1 : 0) * 10 + !d + ((_Bool)d) * 2 + (d || 0) * 4;
}
NOINLINE static int divided(double d, __int128 k) { if (!d) return 0; return (int)(k / 3) + 1; }
NOINLINE static int taken(double d) { if (d) return 1; return 0; }
NOINLINE static int either(float f, int i) { return f || i; }
NOINLINE static int looped(float f) { int n = 0; while (f && n < 4) n++; do n++; while (f && n < 8); return n * 10 + (f ? 1 : 0); }

int main(void) {
    volatile double zero = 0.0;
    double nan = zero / zero;
    for (int i = 0; i < (int)(sizeof folded / sizeof *folded); i++) printf("%d", folded[i]);
    printf(" %g\n", chosen_);
    printf("%d %d %d %d %d\n", NAN_ ? 1 : 0, !NAN_, NAN_ && 1, __builtin_nanf("") || 0, 0.5 ? 1 : 0);
    printf("%d %d %d %d\n", count(1, nan), count(1, 0.0), count(1, -0.0), count(1, 0.5));
    printf("%d %d %d %d\n", extended(nan), extended(0), extended(-0.0L), extended(0.25L));
    printf("%d %d %d\n", divided(nan, 9), divided(zero, 9), divided(0.1, 9));
    printf("%d %d %d\n", taken(nan), taken(zero), taken(-0.5));
    printf("%d %d %d\n", either((float)nan, 0), either(-0.0f, 0), either(0.5f, 0));
    printf("%d %d %d\n", looped((float)nan), looped(0), looped(0.5f));
    return 0;
}

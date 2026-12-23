// The same in constexpr evaluation: conditions, loops and operators on a
// floating value (../floatconditions.c).
#include <cstdio>
constexpr double nan = __builtin_nan("");
constexpr int holds(double d) { if (d) return 1; return 0; }
constexpr int all(double d) {
    int bits = d ? 1 : 0;
    bits = bits * 2 + !d;
    bits = bits * 2 + (d && true);
    bits = bits * 2 + (d || false);
    bits = bits * 2 + bool(d);
    int n = 0;
    while (d && n < 3) n++;
    do n++; while (d && n < 6);
    for (; d; ) { n += 10; break; }
    return bits * 100 + n;
}
template <int N> struct Is { static int value() { return N; } };
static_assert(holds(nan) && !holds(-0.0) && holds(0.5) && holds(-0.25f));
static_assert(nan && !!nan && !(-0.0) && 0.5);
int main() {
    std::printf("%d %d %d %d\n", Is<all(nan)>::value(), Is<all(0.0)>::value(), Is<all(-0.0)>::value(), Is<all(0.5)>::value());
    volatile double zero = 0;
    std::printf("%d %d %d %d\n", all(zero / zero), all(zero), all(-zero), all(zero + 0.5));
    return 0;
}

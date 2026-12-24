// Long double constants of a C++ program: compared and converted at
// compile time in the format itself, objects of them made at compile
// time, or when the program starts from a call.
#include <stdio.h>
#include <limits>
constexpr long double pi = 3.14159265358979323846264338327950288L;
static_assert(pi > 3 && pi < 3.2L && pi != 3.14159265358979323846);
static_assert(1.0L + 0x1p-60L != 1.0L && 9007199254740993.0L == 9007199254740993);
constexpr int digits = pi * 1000;
constexpr long long exact = 9007199254740993.0L;
constexpr unsigned long long top = 18446744073709551615.0L;
constexpr float near = 1.0L + 0x1p-24L + 0x1p-60L;
constexpr double tenth = 0.1L;
template <int N> struct Number { static constexpr int value = N; };
static int calls;
static long double compute(long double x) { calls++; return x / 3; }
static const long double made = compute(1);
static long double table[] = {1.0 / 3, compute(2), 1u, pi * 2};
struct Range { long double low, high; int count; };
static Range range = {-pi, compute(3), 4}, plain = {0.1f, 1 << 20, 5};
static long double once() { static long double value = compute(5) + 1; return value; }
int main() {
    printf("%d %lld %llu %a %a %d\n", digits, exact, top, near, tenth, Number<int(pi)>::value);
    printf("%.18Lf %.18Lf %.18Lf %.18Lf %.18Lf\n", made, table[0], table[1], table[2], table[3]);
    printf("%.18Lf %.18Lf %d %.18Lf %.1Lf %d\n", range.low, range.high, range.count, plain.low, plain.high, plain.count);
    long double a = once(), b = once();
    printf("%.18Lf %d %d\n", a, a == b, calls);
    char room[pi > 3.0 ? 3 : 5];
    printf("%d %d\n", (int)sizeof room, std::numeric_limits<long double>::max() > std::numeric_limits<double>::max());
    if constexpr (pi * pi > 9.8L) printf("yes\n"); else printf("no\n");
    return 0;
}

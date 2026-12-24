// A floating constant converted to bool in a constant expression is
// whether it compares unequal to 0: 0.5 is true, -0.0 false.
#include <stdio.h>
constexpr double opacity = 0.5;
constexpr double minus = -0.0;
constexpr int visible = opacity ? 1 : 2;
constexpr bool hidden = !opacity, zero = !minus;
static_assert(opacity && 1 && !minus);
static_assert(bool(0.25) && !bool(-0.0f));
template <int N> struct Number { static constexpr int value = N; };
constexpr int steps(double x) {
    int n = 0;
    while (x) { x = x > 0.25 ? x / 2 : -0.0; n++; }
    return n;
}
constexpr int count(float x) {
    int n = 0;
    if (x) n += 1;
    if (!x) n += 2;
    if (x && 1) n += 4;
    if (0 || x) n += 8;
    for (int i = 0; x && i < 3; i++) n += 16;
    do { n += 64; } while (x && n < 200);
    return n + (x ? 1000 : 2000);
}
template <typename T> int pick() {
    if constexpr (T(0.5) ? true : false) return 1;
    else return 2;
}
constexpr int first = steps(1.0), second = count(0.5f), third = count(-0.0f);
int main() {
    char room[opacity ? 3 : 5];
    printf("%d %d %d %d %d\n", visible, hidden, zero, (int)sizeof room, Number<opacity ? 7 : 8>::value);
    printf("%d %d %d\n", first, second, third);
    printf("%d %d\n", pick<double>(), pick<int>());
    volatile double x = 1.0; volatile float y = -0.0f;
    printf("%d %d %d\n", steps(x), count(y), count(0.5f));
    return 0;
}

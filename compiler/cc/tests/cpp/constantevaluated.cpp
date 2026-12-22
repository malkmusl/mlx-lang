// std::is_constant_evaluated() is true, and `if consteval` takes its
// first branch, while an expression that must be constant is evaluated
// ([meta.const.eval], [stmt.if]/4); the program itself takes the other.
#include <stdio.h>
#include <array>
#include <type_traits>
constexpr int pick(int x) { if (std::is_constant_evaluated()) return x * 2; return x * 3; }
constexpr int pick23(int x) { if consteval { return x + 1; } else { return x + 2; } }
constexpr int notpick(int x) { if !consteval { return x + 1; } else { return x + 2; } }
constexpr int alone(int x) { if consteval { x += 100; } return x; }
constexpr int notalone(int x) { if !consteval { x += 100; } return x; }
constexpr int nested(int x) { return pick(x) + pick23(x); }
constexpr int builtin(int x) { return __builtin_is_constant_evaluated() ? x : -x; }
constexpr double half(double x) { return std::is_constant_evaluated() ? x / 2 : x; }
consteval int immediate(int x) { return pick(x) + 1; }
consteval double immediateHalf(double x) { return half(x); }
consteval int through(int x) { return immediate(x) + immediate(1); }
constexpr int calls(int x) { if consteval { return immediate(x); } else { return x; } }
template <typename T> consteval T twice(T x) { if consteval { return x * 2; } return 0; }
struct Traced {
    int made;
    constexpr Traced(int x) : made(std::is_constant_evaluated() ? x : -x) {}
    constexpr int read() const { return made; }
    consteval int fixed() const { return std::is_constant_evaluated() ? 5 : 6; }
    static consteval int always() { return std::is_constant_evaluated() ? 7 : 8; }
};
template <int N> struct Number { static constexpr int value = N; };
constexpr std::array<int, 3> table(int x) {
    std::array<int, 3> a{};
    for (int i = 0; i < 3; i++) a[i] = pick(x + i);
    return a;
}
static int global = pick(5);
static const int constant = pick(6);
static constexpr Traced object(7);
static Traced started(8);
int main() {
    constexpr int a = pick(5);
    static constexpr int b = pick23(5);
    volatile int five = 5;
    int r = five, c = pick(r), d = pick23(r), e = pick(5);
    const int f = pick(5);
    const int g = pick(r);
    char sized[pick(2)];
    printf("%d %d %d %d %d %d %d %d\n", a, b, c, d, e, f, g, (int)sizeof sized);
    constexpr int h = notpick(5), i = alone(5), j = notalone(5), k = nested(5), l = builtin(5);
    printf("%d %d %d %d %d\n", h, i, j, k, l);
    printf("%d %d %d %d %d\n", notpick(r), alone(r), notalone(r), nested(r), builtin(r));
    printf("%d %d %d %d\n", global, constant, object.read(), started.read());
    constexpr double half1 = half(3);
    double half2 = half(3), half3 = immediateHalf(3);
    printf("%g %g %g %d %d %d\n", half1, half2, half3, immediate(5), through(5), Number<pick(4)>::value);
    constexpr int m = calls(5);
    printf("%d %d %d %g\n", m, calls(r), twice(21), twice(1.5));
    constexpr Traced local(9);
    Traced plain(9);
    const Traced fixed(9);
    printf("%d %d %d %d %d\n", local.read(), plain.read(), fixed.read(), local.fixed(), Traced::always());
    constexpr auto values = table(1);
    auto later = table(1);
    printf("%d %d %d %d %d %d\n", values[0], values[1], values[2], later[0], later[1], later[2]);
    static_assert(std::is_constant_evaluated() && pick(1) == 2);
    if constexpr (pick(1) == 2) printf("constant\n"); else printf("run time\n");
    switch (r) { case pick23(4): printf("five\n"); break; case pick(4): printf("eight\n"); break; default: printf("other\n"); }
    constexpr auto inLambda = [](int x) { return std::is_constant_evaluated() ? x : -x; }(4);
    printf("%d %d\n", inLambda, [](int x) { return std::is_constant_evaluated() ? x : -x; }(r));
    return 0;
}

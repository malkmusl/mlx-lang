// The temporaries of a constant expression are made and destroyed while
// compiling: static_assert, if constexpr, sizes, template arguments, case
// labels, enumerators, bit-fields, alignas, constexpr variables, consteval
// calls. In a function their destructors ran on memory where nothing had
// been made, and outside one an expression that makes some only on one of
// its ways (&&, ||, ?:) was no constant and a concept with it false.
#include <cstdio>
#include <cstdlib>
#include <type_traits>
#include <array>
struct T {
    int v;
    constexpr T(int v) : v(v) {
        if (!std::is_constant_evaluated()) printf("T%d ", v);
    }
    constexpr T(const T& o) : v(o.v) {
        if (!std::is_constant_evaluated()) printf("copy%d ", v);
    }
    constexpr ~T() {
        if (!std::is_constant_evaluated()) printf("~T%d ", v);
    }
    constexpr operator int() const { return v; }
};
constexpr T make(int v) { return T(v); }
consteval int twice(const T& t) { return t.v * 2; }
consteval int plus(T a, const T& b) { return a.v + b.v; }
struct M {
    int m;
    consteval int get(const T& t) const { return m + t.v; }
};
template <int N> struct Num {
    static constexpr int value = N;
};
template <int N = T(4).v> int def() { return N; }
template <auto V> int autoArg() { return V; }
enum E { A = T(1).v, B = make(2).v + T(3).v };
struct alignas(make(16).v) Al {
    char c;
};
struct Bits {
    int x : T(5).v;
    static constexpr int s = T(6).v;
    static constexpr auto sa = make(7).v;
};
template <typename X> struct Tm {
    static constexpr auto n = T(sizeof(X)).v;
    static constexpr int m = make(sizeof(X)).v;
    static inline auto r = make(sizeof(X));
};
template <typename X> constexpr auto vt = T(sizeof(X)).v;
struct In {
    int x;
};
struct Out {
    In i;
    int y;
};
int f(const T& t) { return t.v; }
struct Pair {
    int a, b;
};
int sw(int x) {
    switch (x) {
    case T(3).v: return 1;
    case make(4).v... make(6).v: return 2;
    default: return 0;
    }
}
template <typename X>
concept Both = (X(1).v == 1 && X(2).v == 2);
template <typename X>
concept Neither = X(1).v == 2 || (X(2).v == 1 ? X(3).v : X(4).v) == 3;
static_assert(T(0).v == 0 && T(1).v == 1);
static_assert(Both<T> && !Neither<T>);
int main() {
    static_assert(T(1).v == 1, "one");
    static_assert(make(2).v == 2 && T(3).v == 3 || T(1).v);
    if constexpr (T(1).v == 1 && make(1).v)
        printf("a\n");
    else
        printf("b\n");
    if constexpr (T(1)) printf("a\n");
    if constexpr (constexpr int q = T(2).v) printf("a%d\n", q);
    int arr[T(3).v] = {};
    printf("%zu\n", sizeof arr);
    printf("%d\n", Num<T(3).v>::value);
    printf("%d %d\n", def(), autoArg<make(9).v>());
    printf("%d %d %zu\n", A, B, alignof(Al));
    printf("%d %d\n", Bits::s, Bits::sa);
    printf("%d %d %d %d\n", Tm<int>::n, Tm<char>::n, Tm<long>::m, Tm<short>::r.v);
    printf("%zu %zu\n", (size_t)vt<int>, (size_t)vt<char>);
    printf("%d %d\n", sw(3), sw(5));
    constexpr int c1 = T(1).v;
    const int c2 = T(2).v;
    constexpr auto c3 = make(3).v;
    static constexpr int c4 = T(4).v;
    const int c5 = T(5).v;
    static constexpr auto c6 = make(6).v;
    printf("%d %d %d %d %d %d\n", c1, c2, c3, c4, c5, c6);
    constexpr float f1 = T(1).v;
    static constexpr double f2 = T(2).v;
    const double f3 = T(3).v;
    printf("%g %g %g\n", f1, f2, f3);
    static constexpr int ca[] = { T(1).v, T(2).v };
    static constexpr int cb[] = { T(1).v, make(2).v };
    printf("%d %d\n", ca[1], cb[1]);
    static int mixed[] = { T(1).v, f(T(2)), T(3).v, f(T(4)) };
    printf("%d %d %d %d\n", mixed[0], mixed[1], mixed[2], mixed[3]);
    static Pair mp = { T(1).v, f(T(2)) };
    printf("%d %d\n", mp.a, mp.b);
    Out o = { T(5).v, T(6).v };
    printf("%d %d\n", o.i.x, o.y);
    static Out so = { f(T(5)), T(6).v };
    printf("%d %d\n", so.i.x, so.y);
    printf("%d\n", twice(T(2)));
    printf("%d\n", twice(2));
    printf("%d\n", plus(T(1), T(2)) + f(T(9)));
    printf("%d\n", M { 3 }.get(T(4)));
    int k = twice(T(2)) + T(8).v;
    printf("%d\n", k);
    printf("%zu %zu\n", sizeof(T(1)), alignof(decltype(T(1))));
    enum { L1 = T(1).v, L2 = make(5).v };
    printf("%d\n", L1 + L2);
    std::array<int, T(2).v> sa { T(1).v, T(2).v };
    printf("%d\n", sa[1]);
    new char[T(3).v];
    do {
        constexpr bool bb = T(0).v;
        if (bb) printf("never\n");
    } while (false);
    static constexpr T cs = make(4);
    printf("%d\n", cs.v);
    static const auto ln = [](int x) { return T(x).v; }(3);
    printf("%d\n", ln);
    printf("end\n");
    fflush(stdout);
    _Exit(0);
}

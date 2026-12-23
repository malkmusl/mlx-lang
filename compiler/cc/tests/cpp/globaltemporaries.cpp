// The temporaries of the initializer of a global, a static data member, a
// static local, a member of a template: destroyed at its end. They were
// left to the next one (or never destroyed), and `static auto x = f();`
// destroyed one that had never been made.
#include <cstdio>
#include <cstdlib>
struct A {
    A* me;
    int v;
    A(int x) : me(this), v(x) { printf("A(%d) ", x); }
    A(const A& o) : me(this), v(o.v) { printf("copy "); }
    ~A() { printf(me == this ? "~A(%d) " : "BAD ", v); }
};
A make(int x) { return A(x); }
const A& ref(const A& a) { return a; }
int n = ref(make(2)).v;
A g = make(3);
auto k = make(4).v;
A h = make(5);
auto l = ref(make(6));
int arr[2] = { make(7).v, make(8).v };
struct S {
    static int m;
    static inline int j = make(9).v;
    static inline auto i = make(10).v;
};
int S::m = make(11).v;
template <typename T> struct U {
    static inline int j = make(12).v;
    static inline auto r = make(14);
};
A z = make(15);
int arg() {
    static auto a = ref(make(16)).v;
    return a;
}
int refd() {
    static const auto& a = make(17);
    return a.v;
}
int cond(bool b) {
    static auto a = b ? make(18) : make(19);
    return a.v;
}
int kept() {
    static auto a = ref(make(20));
    return a.v;
}
int constant() {
    constexpr auto a = 3;
    static const auto b = make(21).v + a;
    return b;
}
int held;
struct Lock {
    Lock() { ++held; }
    ~Lock() { --held; }
    int count() const { return held; }
};
int first = Lock().count(), second = Lock().count(), third = held;
int main() {
    printf("| main\n");
    for (int i = 0; i < 2; i++) {
        printf("%d ", arg());
        printf("%d ", refd());
        printf("%d ", cond(i == 1));
        printf("%d ", kept());
        printf("%d ", constant());
    }
    printf("%d %d %d\n", first, second, third);
    printf("| main %d\n", U<int>::j + U<int>::r.v);
    fflush(stdout);
    _Exit(0);
}

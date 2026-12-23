// A static local of a class whose constexpr constructor runs on constants
// is made at compile time, as a global is ([basic.start.static]): its
// constructor sees is_constant_evaluated(). One that takes what only the
// program knows is made when its declaration runs.
#include <cstdio>

struct S {
    int v;
    const char *s = "abc";
    constexpr S(int k) : v(k + (__builtin_is_constant_evaluated() ? 1000 : 0)) {}
};
struct N { int v; int *q = nullptr; constexpr N(int k) : v(k + __builtin_is_constant_evaluated()) {} };
struct R { int v; R(int k) : v(k) { printf("made%d ", k); } };
struct P { int *p; constexpr P(int *q) : p(q) {} };
struct Virtual { int k; constexpr Virtual(int n) : k(n) {} virtual int f() { return k; } };
struct Mix { S a; R b; };
struct L { S *p; };
static int g = 5;

// In the image of every thread's copy an address has no place: made by
// the program.
thread_local S withAddress(3);
thread_local N without(4);

template<class T> int instance() { static T t(3); static const T u{4}; return t.v++ * 10000 + u.v; }
inline int shared() { static S s(8); return ++s.v; }
static int fromParameter(int n) { static S s(n); return s.v; }

static void f(int n) {
    static S a(1);
    static S b = S(2);
    static const S c{3};
    static P p(&g);
    static Virtual v(9);
    static thread_local N t(11);
    static Mix m{S(12), R(13)};
    static L l{&a};
    (*p.p)++;
    a.v++;
    printf("%d %s %d %d %d %d %d %d %d\n", a.v, a.s, b.v, c.v, g, v.f(), t.v, m.a.v, l.p->v);
}

int main() {
    f(1);
    f(2);
    printf("%d %d\n", fromParameter(3), fromParameter(4));
    int first = instance<S>(), second = instance<S>();
    printf("%d %d\n", first, second);
    first = shared(), second = shared();
    printf("%d %d\n", first, second);
    printf("%s %d\n", withAddress.s, without.v);
}

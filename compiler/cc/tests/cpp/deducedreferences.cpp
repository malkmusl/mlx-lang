// `auto&& x = f();` is an rvalue reference and `const auto& x = a;` one to
// const, wherever they are declared; what forward<decltype(x)> does with
// one, and what an overload chosen by const does, follows from that. An
// array and a function keep their types behind a reference.
#include <cstdio>
#include <initializer_list>
#include <cstdlib>
#include <utility>
struct T {
    int v;
    T(int v = 0) : v(v) { printf("T%d ", v); }
    T(const T& o) : v(o.v) { printf("C%d ", v); }
    T(T&& o) : v(o.v) {
        o.v = -1;
        printf("M%d ", v);
    }
    ~T() { printf("~T%d ", v); }
};
T a(1);
const T ca(2);
auto& r = a;
const auto& cr = a;
auto&& ur = a;
auto&& ut = T(3);
auto& rc = ca;
static const auto& ext = T(4);
auto* p = &a;
int arr[3] = { 1, 2, 3 };
auto& ra = arr;
int fn(int x) { return x; }
auto& rf = fn;
auto pf = fn;
auto pa = arr;
namespace n {
inline auto& ir = a;
inline const auto& it = T(5);
}
struct S {
    static inline auto& m = a;
    static inline const auto& c = a;
    static inline auto&& u = T(6);
    static constexpr auto& k = arr;
    static constexpr const auto& kc = arr;
};
template <class X> struct P {
    static inline auto& m = a;
    static inline X& x = a;
};
T make() { return T(7); }
template <class X> void take(X&& x) { T t(std::forward<X>(x)); }
namespace pointers {
struct T {
    int f() { return 1; }
    int f() const { return 2; }
};
T a;
T* pp = &a;
const auto* g = &a;
auto* const gc = &a;
auto** g2 = &pp;
const auto* const g3 = &a;
struct S {
    static inline const auto* m = &a;
};
void run() {
    const auto* p = &a;
    auto* const q = &a;
    const auto* const r = &a;
    static const auto* s = &a;
    for (const auto* x : { &a }) printf("%d ", x->f());
    if (const auto* y = &a) printf("%d ", y->f());
    printf("%d %d %d %d %d %d %d %d %d\n", p->f(), q->f(), r->f(), s->f(), g->f(), gc->f(),
        (*g2)->f(), g3->f(), S::m->f());
    static_assert(__is_same(decltype(p), const T*));
    static_assert(__is_same(decltype(q), T* const));
}
}
namespace arrays {
void run() {
    int arr[2] = { 5, 6 };
    auto& e = arr;
    static int s[3] = { 5, 6 };
    static auto& f = s;
    static const auto& g = s;
    printf("%d %d %d\n", (int)sizeof(e), (int)sizeof(f), (int)sizeof(g));
}
int two(int x) { return x * 2; }
int garr[4];
auto& gr = garr;
const auto& gc = garr;
auto&& gm = garr;
auto& gf = two;
void more() {
    auto& f = two;
    auto&& a = garr;
    const auto& c = garr;
    auto& s = "text";
    const auto& t = "text";
    auto&& u = "text";
    decltype(auto) v = (garr);
    auto w = garr;
    garr[1] = 5;
    printf("%d %d %d %d %d %d %d %d %d\n", f(4), (int)sizeof(a), (int)sizeof(c), (int)sizeof(s),
        (int)sizeof(t), (int)sizeof(u), (int)sizeof(v), (int)sizeof(w), c[1]);
    static_assert(__is_same(decltype(c), const int(&)[4]));
    static_assert(__is_same(decltype(s), const char(&)[5]));
    static_assert(__is_same(decltype(f), int (&)(int)));
    for (auto x : c) printf("%d ", x);
    if (auto& z = garr; sizeof(z) == 16) printf("if ");
    printf("%d %d %d %d\n", (int)sizeof(gr), (int)sizeof(gc), (int)sizeof(gm), gf(8));
}
}
int main() {
    pointers::run();
    arrays::run();
    arrays::more();

    printf("\n%d %d %d %d %d %d %d %d\n", &r == &a, &cr == &a, &ur == &a, ut.v, &rc == &ca, ext.v,
        (int)sizeof(ra), rf(9));
    printf("%d %d %d %d %d %d %d %d %d\n", &n::ir == &a, n::it.v, &S::m == &a, &S::c == &a, S::u.v,
        (int)sizeof(S::k), (int)sizeof(S::kc), &P<T>::m == &a, &P<T>::x == &a);
    static_assert(__is_same(decltype(r), T&));
    static_assert(__is_same(decltype(cr), const T&));
    static_assert(__is_same(decltype(ur), T&));
    static_assert(__is_same(decltype(ut), T&&));
    static_assert(__is_same(decltype(rc), const T&));
    static_assert(__is_same(decltype(S::m), T&));
    static_assert(__is_same(decltype(S::u), T&&));
    static_assert(__is_same(decltype(pf), int (*)(int)));
    static_assert(__is_same(decltype(pa), int*));
    {
        auto&& x = make();
        static_assert(__is_same(decltype(x), T&&));
        take(std::forward<decltype(x)>(x));
    }
    printf("\n");
    {
        auto&& x = a;
        static_assert(__is_same(decltype(x), T&));
        take(std::forward<decltype(x)>(x));
    }
    printf("\n");
    {
        const auto&& x = make();
        static_assert(__is_same(decltype(x), const T&&));
        auto&& y = std::move(a);
        static_assert(__is_same(decltype(y), T&&));
        auto&& z = ca;
        static_assert(__is_same(decltype(z), const T&));
    }
    printf("\n");
    {
        static auto&& x = make();
        static_assert(__is_same(decltype(x), T&&));
        static auto& y = a;
        printf("%d ", &y == &a);
    }
    printf("\n");
    {
        T list[2] = { 8, 9 };
        for (auto&& x : list) {
            static_assert(__is_same(decltype(x), T&));
            take(std::forward<decltype(x)>(x));
        }
    }
    printf("\n");
    {
        if (auto&& x = make(); true) {
            static_assert(__is_same(decltype(x), T&&));
            take(std::forward<decltype(x)>(x));
        }
    }
    printf("\n");
    {
        auto f = [](auto&& x) {
            static_assert(__is_same(decltype(x), T&&));
            take(std::forward<decltype(x)>(x));
        };
        f(make());
    }
    printf("\n");
    {
        auto&& [x] = make();
        static_assert(__is_same(decltype(x), int));
        auto&& i = 5;
        static_assert(__is_same(decltype(i), int&&));
        auto&& s = "x";
        static_assert(__is_same(decltype(s), const char(&)[2]));
    }
    fflush(stdout);
    _Exit(0);
}

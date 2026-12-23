// A lambda written in the braces of an initializer whose type is deduced
// (class template argument deduction, `auto l = { ... }`, an array or a
// std::initializer_list parameter) is one closure class, read once for its
// type and once for its value: the second reading made another, and the
// captures were garbage.
#include <cstdio>
#include <array>
#include <functional>
#include <tuple>
#include <initializer_list>
#include <utility>
#include <optional>
#include <memory>
int live = 0;
struct T {
    int v;
    T(int v) : v(v) {
        ++live;
        printf("T%d ", v);
    }
    T(const T& o) : v(o.v) {
        ++live;
        printf("C%d ", v);
    }
    T(T&& o) : v(o.v) {
        ++live;
        printf("M%d ", v);
        o.v = -1;
    }
    ~T() {
        --live;
        printf("~T%d ", v);
    }
};
template <class... F> struct Over : F... {
    using F::operator()...;
};
template <class... F> Over(F...) -> Over<F...>;
template <class F> struct Exit {
    F f;
    explicit Exit(F&& g) : f(std::move(g)) { }
    explicit Exit(const F& g) : f(g) { }
    ~Exit() { f(); }
};
template <class F> struct Fn {
    F f;
};
template <class F> Fn(F) -> Fn<F>;
template <class A, class B> struct Two {
    A a;
    B b;
};
template <class A, class B> Two(A, B) -> Two<A, B>;
template <class F> struct Box {
    F* f;
    Box(F g) : f(new F(std::move(g))) { }
    Box(const Box&) = delete;
    ~Box() { delete f; }
};
struct S {
    int m = 40;
    int go(int k) {
        Fn e { [this, k] { return m + k; } };
        Fn g { [=, this] { return m - k; } };
        Two t { [&] { return m * k; }, [this, k] { return m * 2 + k; } };
        return e.f() * 10000 + g.f() * 100 + t.a() + t.b();
    }
};
template <class... A> int packs(A... a) {
    Fn e { [&] { return int((a + ...)); } };
    std::tuple t { [&, k = sizeof...(A)] { return int((a + ...) + k); } };
    return e.f() * 100 + std::get<0>(t)();
}
template <class X> X inst(X x) {
    static int calls = 0;
    ++calls;
    Exit e { [&] {
        x += 1;
        printf("e%d ", calls);
    } };
    std::tuple t { x, [&x] { return x * 2; } };
    return std::get<1>(t)();
}
static int plain() {
    Fn e { [] {
        static int n = 0;
        return ++n;
    } };
    e.f();
    return e.f();
}
int nested(int k) {
    Fn o { [&] {
        Fn i { [&] { return k + 1; } };
        Fn j { [v = k * 2, &i] { return v + i.f(); } };
        return i.f() * 100 + j.f();
    } };
    Two t { Fn { [&] { return k; } }, Fn { [k] { return k * 3; } } };
    return o.f() * 100 + t.a.f() + t.b.f();
}
template <class T, unsigned long N> int arr(T (&&a)[N]) { return a[0](); }
template <class T> int lst(std::initializer_list<T> a) { return (*a.begin())(); }
struct Fun {
    std::function<int()> f;
    int k;
};
int fun(Fun t) { return t.f() + t.k; }
static void lists() {
    int i = 7;
    auto l = { [&] { return i; } };
    std::array a { [&] { return i + 1; } };
    const int c = [&] { return i; }();
    constexpr int d = [k = 3] { return k; }();
    printf("%d %d %d %d %d %d\n", arr({ [&] { return i; } }), lst({ [&] { return i; } }),
        (*l.begin())(), a[0](), fun({ [&] { return i; }, 3 }), c + d);
}
int main() {
    lists();

    int i = 7;
    {
        std::tuple t { 1, [&i] { return ++i; }, [i] { return i; } };
        printf("%d %d\n", std::get<1>(t)(), std::get<2>(t)());
    }
    {
        std::pair p { [&] { return i; }, i };
        ++i;
        printf("%d %d\n", p.first(), p.second);
    }
    {
        Over o { [&](int k) { return i + k; }, [&](const char* s) { return i + s[0]; },
            [i](auto x, int) { return i + int(x); } };
        printf("%d %d %d\n", o(1), o("a"), o(2.5, 0));
    }
    {
        Fn e { [t = T(5)] { return t.v; } };
        printf("= %d %d\n", e.f(), live);
    }
    {
        Fn e { [t = T(5), p = std::make_unique<int>(3)] { return t.v + *p; } };
        auto g = std::move(e);
        printf("= %d %d\n", g.f(), live);
    }
    {
        T t(6);
        Exit e { [t = std::move(t), &i] { printf("exit%d ", t.v + i); } };
        printf("= %d %d\n", t.v, live);
    }
    {
        T t(6);
        auto* p = new Fn { [t] { return t.v; } };
        printf("= %d %d ", p->f(), live);
        delete p;
        printf("%d\n", live);
    }
    {
        Box b([&] { return i; });
        Box c = [&, k = i * 2] { return i + k; };
        printf("= %d %d\n", (*b.f)(), (*c.f)());
    }
    {
        std::optional o { [&] { return i; } };
        printf("= %d\n", (*o)());
        std::optional q = Fn { [&i] { return i + 1; } };
        printf("= %d\n", q->f());
    }
    {
        auto l = [&](int k) {
            Fn e { [&] { return i + k; } };
            Exit x { [&] { i += k; } };
            return e.f();
        };
        printf("= %d ", l(1));
        printf("%d\n", l(2));
    }
    {
        auto l = [&](auto k) {
            Fn e { [&] { return i + k; } };
            return e.f();
        };
        printf("= %d %d\n", l(1), l(2L) == 12 + 0L);
    }
    for (int k = 0; k < 2; k++) {
        Two t { [&, a = T(k)](int z) { return a.v + z + i; }, T(k + 20) };
        printf("= %d ", t.a(1));
    }
    printf("%d\n", live);
    printf("= %d\n", S().go(3));
    printf("= %d\n", packs(1, 2L, char(3)));
    printf("= %d %ld\n", inst(4), inst(5L));
    printf("= %d\n", inst(6));
    printf("= %d %d\n", plain(), nested(5));
}

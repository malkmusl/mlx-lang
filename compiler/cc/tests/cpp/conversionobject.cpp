// Among conversion operators the object decides: const, & and && are
// ranked as for any member function ([over.match.funcs]). The one declared
// last was called whatever the object was, so an lvalue could be emptied
// by the && one.
#include <cstdio>
#include <utility>
#include <type_traits>
struct P {
    int v;
};
struct Q : P { };
struct C {
    operator int() && { return 1; }
    operator int() const& { return 2; }
};
struct D {
    operator int() const& { return 2; }
    operator int() && { return 1; }
};
struct E {
    operator int() { return 1; }
    operator int() const { return 2; }
};
struct F {
    operator int() & { return 3; }
    operator int() && { return 1; }
    operator int() const& { return 2; }
};
struct G {
    P p { 4 };
    operator P&() {
        p.v = 1;
        return p;
    }
    operator const P&() const { return p; }
};
struct H {
    P p { 4 };
    operator P() && { return { 1 }; }
    operator P() const& { return { 2 }; }
};
struct I {
    int a = 5;
    operator int*() {
        a = 1;
        return &a;
    }
    operator const int*() const { return &a; }
};
struct J {
    operator bool() const& { return false; }
    operator bool() && { return true; }
};
struct K {
    explicit operator bool() & { return false; }
    explicit operator bool() const&& { return true; }
};
struct L {
    template <class T> operator T() & { return T(3); }
    template <class T> operator T() && { return T(1); }
    template <class T> operator T() const& { return T(2); }
};
struct M {
    template <class T> operator T*() { return nullptr; }
    template <class T> operator const T*() const {
        static T t = T(7);
        return &t;
    }
};
struct N : E { };
struct O : C { };
struct R {
    operator Q() && {
        Q q;
        q.v = 1;
        return q;
    }
    operator Q() const& {
        Q q;
        q.v = 2;
        return q;
    }
};
struct U {
    operator short() const& { return 2; }
    operator short() && { return 1; }
};
int take(int i) { return i; }
int takeP(const P& p) { return p.v; }
int takeV(P p) { return p.v; }
template <class T> T val() { return T(); }
struct W {
    mutable E e;
    const E ce;
    E pe;
    int run() const { return int(e) * 100 + int(ce) * 10 + int(pe); }
};
int main() {
    {
        C c;
        const C cc {};
        D d;
        E e;
        const E ce {};
        F f;
        const F cf {};
        int a = c, b = std::move(c), g = cc, h = C(), i = val<C>(), j = std::move(cc);
        printf("%d%d%d%d%d%d\n", a, b, g, h, i, j);
        int k = d, l = std::move(d), m = val<D>();
        printf("%d%d%d\n", k, l, m);
        int n = e, o = ce, p = E(), q = std::move(ce);
        printf("%d%d%d%d\n", n, o, p, q);
        int r = f, s = cf, t = F(), u = std::move(f), v = std::move(cf);
        printf("%d%d%d%d%d\n", r, s, t, u, v);
        printf("%d%d%d%d\n", take(c), take(std::move(c)), take(e), take(ce));
        printf("%d%d%d%d\n", c + 0, C() + 0, e + 0, ce + 0);
        printf("%d%d\n", static_cast<int>(f), (int)F());
    }
    {
        G g;
        const G cg;
        printf("%d", takeP(cg));
        printf("%d", takeP(g));
        const G h;
        const P& p = h;
        printf("%d", p.v);
        G i;
        P& q = i;
        printf("%d\n", q.v);
    }
    {
        H h;
        const H ch;
        P a = h, b = std::move(h), c = ch, d = H();
        printf("%d%d%d%d", a.v, b.v, c.v, d.v);
        printf("%d%d%d\n", takeP(h), takeP(H()), takeV(std::move(h)));
    }
    {
        const I ci;
        const int* p = ci;
        printf("%d", *p);
        I i;
        int* q = i;
        printf("%d", *q);
        const I di;
        printf("%d%d\n", di[0], *di);
    }
    {
        J j;
        K k;
        printf("%d%d%d%d", (bool)j, (bool)std::move(j), !j, !J());
        printf("%d%d%d", k ? 1 : 0, std::move(k) ? 1 : 0, K() ? 1 : 0);
        if (J()) printf("t");
        if (j) printf("f");
        printf("%d%d\n", j && true, J() && true);
    }
    {
        L l;
        const L cl {};
        int a = l, b = L(), c = cl;
        printf("%d%d%d\n", a, b, c);
    }
    {
        M m;
        const M cm {};
        int* p = m;
        const int* q = cm;
        printf("%d%d\n", !p, *q);
    }
    {
        N n;
        const N cn {};
        O o;
        int a = n, b = cn, c = o, d = O();
        printf("%d%d%d%d\n", a, b, c, d);
    }
    {
        R r;
        printf("%d%d%d\n", takeP(r), takeP(R()), takeP(std::move(r)));
    }
    {
        U u;
        long a = u, b = U();
        double c = std::move(u);
        printf("%ld%ld%g\n", a, b, c);
        switch (U()) {
        case 1: printf("one\n"); break;
        default: printf("other\n");
        }
    }
    {
        W w {};
        printf("%d\n", w.run());
    }
    {
        constexpr D d {};
        int a = d;
        printf("%d\n", a);
    }
}

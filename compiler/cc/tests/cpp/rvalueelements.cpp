// An element of an rvalue's array member is an rvalue ([expr.sub]/2): moved
// from, not copied; an lvalue's, and one through a pointer, are not.
#include <cstdio>
#include <utility>
#include <memory>
struct V {
    int n;
    V(int n = 0) : n(n) { }
    V(const V& o) : n(o.n) { printf("copy "); }
    V(V&& o) : n(o.n) {
        printf("move ");
        o.n = -1;
    }
    V& operator=(const V& o) {
        n = o.n;
        printf("assign ");
        return *this;
    }
    V& operator=(V&& o) {
        n = o.n;
        o.n = -2;
        printf("massign ");
        return *this;
    }
    ~V() { }
};
struct T {
    V a[2];
    V m;
    V two[2][2];
    V* p = nullptr;
    int i[2] = { 1, 2 };
    T() { }
    T(int x) {
        a[1].n = x;
        m.n = x;
        two[1][0].n = x;
    }
};
T make(int x) { return T(x); }
T&& pass(T& t) { return static_cast<T&&>(t); }
V (&&arr(T& t))[2] { return static_cast<V(&&)[2]>(t.a); }
int which(const int&) { return 1; }
int which(int&&) { return 2; }
int which(int&, int) { return 0; }
struct Holder {
    V v[2];
    V take() && { return std::move(v[0]); }
    V take2() && { return static_cast<Holder&&>(*this).v[1]; }
    V get() const { return v[0]; }
};
int main() {
    {
        V z = T().a[1];
        V y = make(4).a[1];
        V x = make(5).two[1][0];
        printf("%d %d %d\n", z.n, y.n, x.n);
    }
    {
        T t(6);
        V z = std::move(t).a[1];
        V y = std::move(t.a)[0];
        V x = std::move(t.a[1]);
        V w = pass(t).two[1][0];
        V u = arr(t)[1];
        printf("%d %d %d %d %d\n", z.n, y.n, x.n, w.n, u.n);
    }
    {
        T t(7);
        V z = t.a[1];
        V& r = t.a[1];
        V y = r;
        V x = *std::move(t.a);
        T&& rr = std::move(t);
        V w = rr.a[1];
        T* p = &t;
        V v = p->a[1];
        t.p = t.a;
        V u = std::move(t).p[1];
        printf("%d %d %d %d %d %d\n", z.n, y.n, x.n, w.n, v.n, u.n);
    }
    {
        const T t(8);
        V z = std::move(t).a[1];
        printf("%d\n", z.n);
    }
    {
        V s[2] = { 1, 2 };
        V d;
        d = T(9).a[1];
        d = std::move(s)[1];
        d = s[0];
        printf("%d %d %d\n", d.n, s[0].n, s[1].n);
    }
    {
        T t;
        printf("%d %d %d\n", which(t.i[0]), which(T().i[1]), which(std::move(t).i[1]));
    }
    {
        Holder h;
        V a = std::move(h).take();
        V b = std::move(h).take2();
        V c = h.get();
        printf("\n");
    }
    {
        V a(1), b(2);
        bool c = a.n == 1;
        V x = c ? std::move(a) : std::move(b);
        V y = c ? static_cast<V&&>(b) : V(3);
        V z = c ? a : b;
        V w = c ? a : V(4);
        V v = (0, std::move(z));
        printf("%d %d %d %d %d\n", x.n, y.n, z.n, w.n, v.n);
    }
    {
        V T::*pm = &T::m;
        T t(3);
        V q = std::move(t).*pm;
        V p = t.*pm;
        printf("%d %d\n", q.n, p.n);
    }
    {
        V a[2] = { 1, 2 };
        auto&& [x, y] = a;
        V p = x;
        auto [u, w] = std::pair<V, V>(3, 4);
        V q = u;
        auto&& [g, h] = std::pair<V, V>(5, 6);
        V r = g;
        V s = std::move(h);
        printf("%d %d %d %d\n", p.n, q.n, r.n, s.n);
    }
}

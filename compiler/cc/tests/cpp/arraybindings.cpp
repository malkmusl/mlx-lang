// `auto [x, y] = array;` copies the array: its elements are constructed, and
// destroyed at the scope's end. They were assigned to raw memory and never
// destroyed. `static auto [x, y] = f();` and `thread_local auto [x, y]` are
// made once, not at each call.
#include <cstdio>
#include <cstdlib>
#include <tuple>
#include <memory>
#include <utility>
struct T {
    int v;
    int name() { return 1; }
    int name() const { return 2; }
    T(int v = 0) : v(v) { printf("T%d ", v); }
    T(const T& o) : v(o.v) { printf("C%d ", v); }
    T(T&& o) : v(o.v) {
        o.v = -1;
        printf("M%d ", v);
    }
    T& operator=(const T& o) {
        v = o.v;
        printf("=%d ", v);
        return *this;
    }
    ~T() { printf("~T%d ", v); }
};
struct H {
    T a[2];
    int n[2][2];
};
struct R {
    int a, b;
};
struct TT {
    T a;
    T b;
};
R make() {
    printf("make ");
    return R { 1, 2 };
}
TT maket() {
    printf("maket ");
    return TT { 11, 12 };
}
std::pair<int, T> makep() { return { 3, T(33) }; }
std::tuple<T, int> maketu() { return { T(44), 4 }; }
int next() {
    static auto [m, n] = make();
    return m += n;
}
template <class X> int nextT(X x) {
    static auto [a, bb] = maket();
    static auto [p, q] = makep();
    static auto [r, s] = maketu();
    a.v++;
    p++;
    r.v += 10;
    return a.v + bb.v + p + q.v + r.v + s;
}
int nextR(int i) {
    static const auto& [a, b] = maket();
    static auto&& [c, d] = maket();
    static int arr[2] = { 5, 6 };
    static auto& [e, f] = arr;
    c.v++;
    e++;
    return a.v + b.v + c.v + d.v + arr[0] + f + i;
}
inline int inl() {
    thread_local auto [u, v] = make();
    return ++u;
}
template <class F> void part(const char* name, F f) {
    printf("%s: ", name);
    f();
    printf("\n");
}
int main() {
    part("lvalue", [] {
        T a[2] = { 1, 2 };
        auto [x, y] = a;
        x.v = 7;
        printf("| %d %d %d | ", a[0].v, x.v, y.v);
    });
    part("const", [] {
        T a[2] = { 1, 2 };
        const auto [x, y] = a;
        printf("| %d %d %d | ", x.name(), y.v, std::is_const_v<decltype(x)>);
    });
    part("scalars", [] {
        int a[2] = { 1, 2 };
        const auto [x, y] = a;
        auto [z, w] = a;
        z = 9;
        printf("| %d %d %d %d %d ", x, y, z, w, a[0]);
    });
    part("arrays", [] {
        int a[2][2] = { { 1, 2 }, { 3, 4 } };
        auto [x, y] = a;
        x[1] = 7;
        printf("| %d %d %d %d ", x[0], x[1], y[1], a[0][1]);
    });
    part("objects", [] {
        T a[2][2] = { { 1, 2 }, { 3, 4 } };
        auto [x, y] = a;
        x[1].v = 7;
        printf("| %d %d %d %d ", x[0].v, x[1].v, y[1].v, a[0][1].v);
    });
    part("member", [] {
        H h;
        auto [x, y] = h.a;
        auto [z, w] = H().a;
        printf("| ");
    });
    part("moved", [] {
        H h { { 1, 2 }, {} };
        auto [x, y] = std::move(h).a;
        printf("| %d ", h.a[0].v);
    });
    part("unique", [] {
        struct U {
            std::unique_ptr<int> p[2];
        } u { { std::make_unique<int>(1), std::make_unique<int>(2) } };
        auto [x, y] = std::move(u.p);
        printf("| %d %d %d ", *x, *y, u.p[0] == nullptr);
    });
    part("early", [] {
        for (int i = 0; i < 2; i++) {
            T a[1] = { i };
            auto [x] = a;
            if (i == 0) continue;
            printf("| ");
            return;
        }
    });
    part("range", [] {
        T a[2][1] = { { 1 }, { 2 } };
        for (auto [x] : a) {
            x.v += 5;
            printf("| %d ", x.v);
        }
    });
    part("static", [] {
        for (int i = 0; i < 3; ++i) printf("%d ", next());
    });
    part("templates", [] {
        for (int i = 0; i < 3; ++i) printf("%d ", nextT(i));
    });
    part("references", [] {
        for (int i = 0; i < 3; ++i) printf("%d ", nextR(i));
    });
    part("thread", [] {
        for (int i = 0; i < 3; ++i) printf("%d ", inl());
    });
    fflush(stdout);
    _Exit(0);
}

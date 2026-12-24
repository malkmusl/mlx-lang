// Arrays of arrays of a class: as a local, a static local, a global, a
// member and from new, each element is constructed and destroyed, in all
// the forms of its initializer (braces for each row, elided braces, an
// element given as an object). They were left as raw memory, never made
// and never destroyed. A string literal fills an array of char inside a
// class whose braces are elided.
#include <cstdio>
#include <string>
#include <memory>
#include <utility>
#include <cstdlib>
struct T {
    int v;
    static int live;
    T() : v(0) { live++; }
    T(int v) : v(v) { live++; }
    T(const T& o) : v(o.v) {
        live++;
        printf("copy %d\n", v);
    }
    T(T&& o) : v(o.v) {
        live++;
        o.v = -1;
        printf("move %d\n", v);
    }
    ~T() {
        live--;
        printf("~%d ", v);
    }
};
int T::live = 0;
struct P {
    T a, b;
};
struct Q {
    P p;
    T t[2];
    int n = 9;
};
T ga[2][2] = { { 1, 2 }, { 3, 4 } };
T gb[2][2] = { 1, 2, 3 };
T gc[][2] = { 1, 2, 3 };
template <typename E, int N, int M> int sum(E (&a)[N][M]) {
    int s = 0;
    for (auto& r : a)
        for (auto& e : r) s = s * 10 + e.v;
    return s;
}
int main() {
    printf("%d %d %d %zu\n", sum(ga), sum(gb), sum(gc), sizeof gc / sizeof(T));
    {
        T a[2][2] = { 1, 2, 3 };
        printf("%d live %d\n", sum(a), T::live);
    }
    {
        T a[][2] = { { 1 }, 2, 3, { 4, 5 } };
        printf("%d %zu\n", sum(a), sizeof a / sizeof(T));
    }
    {
        T a[2][2] = { { T(1), T(2) } };
        printf("%d\n", sum(a));
    }
    {
        T a[2][2] = { T(1), T(2), T(3), T(4) };
        printf("%d\n", sum(a));
    }
    {
        T a[2][2] {};
        printf("%d\n", sum(a));
    }
    {
        T a[2][1][2] = { 1, 2, 3, 4 };
        printf("%d %d\n", a[0][0][1].v, a[1][0][0].v);
    }
    {
        P p[2] = { T(1), T(2), T(3), T(4) };
        printf("%d %d %d %d\n", p[0].a.v, p[0].b.v, p[1].a.v, p[1].b.v);
    }
    {
        P p[] = { 1, 2, 3, 4 };
        printf("%zu %d\n", sizeof p / sizeof(P), p[1].b.v);
    }
    {
        P p[] = { P { 1, 2 }, 3, 4, { 5 } };
        printf("%zu %d %d\n", sizeof p / sizeof(P), p[1].b.v, p[2].a.v);
    }
    {
        Q q[2] = { 1, 2, 3, 4, 5, { { 6, 7 }, { 8 }, 1 } };
        printf("%d %d %d %d\n", q[0].p.b.v, q[0].t[1].v, q[0].n, q[1].t[0].v);
    }
    {
        std::string s[2][2] = { "ab", "cd", "ef" };
        printf("%s %s %s %zu\n", s[0][0].c_str(), s[0][1].c_str(), s[1][0].c_str(), s[1][1].size());
    }
    {
        static T a[2][2] = { 1, 2, 3 };
        printf("%d\n", sum(a));
    }
    {
        struct C {
            std::string s;
            char t[2][4];
        } c { "x", { "ab", "cde" } };
        printf("%s %s %s\n", c.s.c_str(), c.t[0], c.t[1]);
    }
    {
        struct C {
            std::string s;
            char t[2][4];
            int k;
        } c { "x", "ab", "cde", 7 };
        printf("%s %s %s %d\n", c.s.c_str(), c.t[0], c.t[1], c.k);
    }
    {
        auto* a = new T[2][2] { { 1, 2 }, { 3, 4 } };
        printf("new %d %d\n", a[1][0].v, T::live);
        delete[] a;
        printf("deleted %d\n", T::live);
    }

    {
        struct C {
            std::string s;
            char t[4];
            int k;
        } c { "x", "ab", 7 };
        printf("%s %s %d\n", c.s.c_str(), c.t, c.k);
    }
    {
        struct S {
            std::unique_ptr<int> p[1][2];
        } a, b;
        a.p[0][1].reset(new int(5));
        b = std::move(a);
        printf("%d %d\n", a.p[0][1] == nullptr, *b.p[0][1]);
        S c = std::move(b);
        printf("%d %d\n", b.p[0][1] == nullptr, *c.p[0][1]);
    }
    {
        struct C {
            int v;
            C(int v = 0) : v(v) { }
            C& operator=(const C& o) {
                v = o.v + 1;
                return *this;
            }
        };
        struct S {
            C t[2][2];
        } a { { 1, 2, 3, 4 } }, b;
        b = a;
        printf("%d\n", sum(b.t));
    }
    {
        struct V {
            virtual int f() { return 3; }
            virtual ~V() { printf("~V "); }
        };
        V v[2][2];
        V* p = &v[1][1];
        printf("%d\n", p->f());
    }
    printf("live %d\n", T::live);
    fflush(stdout);
    _Exit(0);
}

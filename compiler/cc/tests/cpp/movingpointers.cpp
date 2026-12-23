// A pointer that starts as a local's address and is given another one later:
// changes, class copies and bindings through it go where it points then,
// whichever branch or turn of a loop gave it the address. They always went
// to that first local.
#include <array>
#include <cstdio>
#include <initializer_list>
#include <span>
#include <tuple>
#include <utility>
#include <vector>
namespace entries {
struct Held {
    int v;
    Held(int x) : v(x) { }
    Held(const Held& o) : v(o.v) { }
};
struct Entry {
    Held a;
    Entry* next;
};
void run() {
    Entry list[3] = { { 1, nullptr }, { 2, nullptr }, { 3, nullptr } };
    for (auto x : list) printf("%d ", x.a.v);
    printf("range-for\n");
    Entry c { 3, nullptr }, b { 2, &c }, a { 1, &b };
    for (Entry* p = &a; p; p = p->next) {
        Entry x = *p;
        printf("%d ", x.a.v);
    }
    printf("list, for\n");
    Entry* q = &a;
    do {
        Entry x = *q;
        printf("%d ", x.a.v);
        q = q->next;
    } while (q);
    printf("list, do\n");
    Entry* r = &a;
    r = r->next;
    Entry y = *r;
    printf("%d straight\n", y.a.v);
    Entry* s = &a;
    if (list[0].a.v == 1) s = &c;
    Entry z = *s;
    printf("%d chosen\n", z.a.v);
}
}
namespace scalars {
struct N {
    int v;
    N* next;
    N& operator++() {
        ++v;
        return *this;
    }
};
__attribute__((noinline)) void show(const char* s, int a, int b) { printf("%s %d %d\n", s, a, b); }
static inline void bump(int* p, int* q) {
    *p += 1;
    p = q;
    *p += 10;
}
static inline int walk(N* n) {
    int s = 0;
    for (; n; n = n->next) {
        n->v += 1;
        N* m = n;
        m = m->next;
        s += n->v;
    }
    return s;
}
void run() {
    {
        int x = 1, y = 2;
        int* p = &x;
        p = &y;
        *p += 5;
        show("second", x, y);
    }
    {
        int x = 1, y = 2;
        int* p = &x;
        for (int i = 0; i < 2; ++i) {
            *p += 5;
            p = &y;
        }
        show("loop", x, y);
    }
    {
        int x[2] = { 1, 2 };
        int* p = &x[0];
        for (int i = 0; i < 2; ++i) {
            *p += 5;
            ++p;
        }
        show("array", x[0], x[1]);
    }
    {
        int x[2] = { 1, 2 };
        int* p = (int*)&x;
        for (int i = 0; i < 2; ++i) {
            (*p)++;
            p++;
        }
        show("array cast", x[0], x[1]);
    }
    {
        N b { 2, nullptr }, a { 1, &b };
        N* p = &a;
        do {
            ++*p;
            p = p->next;
        } while (p);
        show("list", a.v, b.v);
    }
    {
        N b { 2, nullptr }, a { 1, &b };
        N* p = &a;
        do {
            p->v += 3;
            p = p->next;
        } while (p);
        show("list member", a.v, b.v);
    }
    {
        int x = 1, y = 2;
        bump(&x, &y);
        show("inline", x, y);
    }
    {
        N b { 2, nullptr }, a { 1, &b };
        int s = walk(&a);
        show("walk", a.v, s);
    }
    {
        int x = 1, y = 2;
        int* p = &x;
        int* q = p;
        p = &y;
        *q += 1;
        *p += 2;
        show("copy", x, y);
    }
    {
        int x = 1, y = 2;
        int* p = &x;
        int** pp = &p;
        *pp = &y;
        *p += 3;
        show("through", x, y);
    }
    {
        int x = 1, y = 2;
        int* p = &x;
        int* q = &*p;
        q = &y;
        *q += 3;
        *p += 1;
        show("deref", x, y);
    }
}
}
namespace arrays {
__attribute__((noinline)) void show(const char* s, const int* x) {
    printf("%s %d %d %d\n", s, x[0], x[1], x[2]);
}
struct S {
    int v;
    int w;
};
struct K {
    int v;
    K() : v(1) { }
    K(const K& o) : v(o.v) { }
    K& operator=(const K& o) {
        v = o.v;
        return *this;
    }
    K& operator+=(int x) {
        v += x;
        return *this;
    }
};
void run() {
    {
        int x[3] = { 1, 2, 3 };
        int* p = x;
        for (int i = 0; i < 3; ++i) {
            *p += 5;
            ++p;
        }
        show("decay +=", x);
    }
    {
        int x[3] = { 1, 2, 3 };
        int* p = x;
        for (int i = 0; i < 3; ++i) *p++ += 5;
        show("decay ++ +=", x);
    }
    {
        int x[3] = { 1, 2, 3 };
        for (int* p = x; p != x + 3; ++p) (*p)++;
        show("decay ++", x);
    }
    {
        int x[3] = { 1, 2, 3 };
        for (int* p = x; p != x + 3; ++p) *p = *p * 2;
        show("decay =", x);
    }
    {
        S x[3] = { { 1, 1 }, { 2, 1 }, { 3, 1 } };
        for (S* p = x; p != x + 3; ++p) p->v += 4;
        int y[3] = { x[0].v, x[1].v, x[2].v };
        show("member +=", y);
    }
    {
        S x[3] = { { 1, 1 }, { 2, 1 }, { 3, 1 } };
        int s[3] = { 0, 0, 0 };
        int i = 0;
        for (S* p = x; p != x + 3; ++p) {
            S c = *p;
            s[i++] = c.v;
        }
        show("copy", s);
    }
    {
        K x[3];
        for (K* p = x; p != x + 3; ++p) *p += 4;
        int y[3] = { x[0].v, x[1].v, x[2].v };
        show("operator+=", y);
    }
    {
        K x[3];
        x[1] += 1;
        x[2] += 2;
        int s[3];
        int i = 0;
        for (K* p = x; p != x + 3; ++p) {
            K c = *p;
            s[i++] = c.v;
        }
        show("copy ctor", s);
    }
    {
        K x[3];
        x[1] += 1;
        x[2] += 2;
        int s[3];
        int i = 0;
        for (K* p = x; p != x + 3; ++p) {
            K c;
            c = *p;
            s[i++] = c.v;
        }
        show("copy assign", s);
    }
    {
        int x[3] = { 1, 2, 3 };
        for (int& r : x) r += 5;
        show("range &", x);
    }
    {
        S x[3] = { { 1, 1 }, { 2, 1 }, { 3, 1 } };
        for (S& r : x) r.v += 5;
        int y[3] = { x[0].v, x[1].v, x[2].v };
        show("range & member", y);
    }
    {
        S x[3] = { { 1, 1 }, { 2, 1 }, { 3, 1 } };
        for (auto& [v, w] : x) v += 5;
        int y[3] = { x[0].v, x[1].v, x[2].v };
        show("range binding", y);
    }
    {
        unsigned v = 0x01020304;
        unsigned char* p = (unsigned char*)&v;
        for (int i = 0; i < 4; ++i) {
            *p ^= 0x10;
            ++p;
        }
        printf("%x\n", v);
    }
    {
        unsigned v = 0x01020304;
        unsigned char* p = (unsigned char*)&v;
        unsigned char s = 0;
        for (int i = 0; i < 4; ++i) s += *p++;
        printf("%x\n", s);
    }
    {
        unsigned v = 0x01020304;
        unsigned char* p = (unsigned char*)&v;
        for (int i = 0; i < 4; ++i) p[i] ^= 0x10;
        printf("%x\n", v);
    }
    {
        double d[3] = { 1, 2, 3 };
        double* p = d;
        for (int i = 0; i < 3; ++i, ++p) *p *= 2;
        int y[3] = { (int)d[0], (int)d[1], (int)d[2] };
        show("double", y);
    }
    {
        int a = 1, b = 2, c = 3;
        int* small = &a;
        if (b > c)
            small = &b;
        else
            small = &c;
        ++*small;
        int y[3] = { a, b, c };
        show("chosen", y);
    }
    {
        int a = 1, b = 2, c = 3;
        int* small = &a;
        if (b < c) small = &b;
        *small -= 1;
        int y[3] = { a, b, c };
        show("chosen 2", y);
    }
}
}
namespace chosen {
struct H {
    int v;
    H(int x) : v(x) { }
    H(const H& o) : v(o.v) { }
    H& operator=(const H& o) {
        v = o.v;
        return *this;
    }
};
struct Path {
    H h;
    int k;
};
struct Builder {
    H h;
    Builder(int x) : h(x) { }
    Builder& operator=(const Path& p) {
        h = p.h;
        return *this;
    }
};
__attribute__((noinline)) void apply(const Path& orig, bool effect, Path* out) {
    const Path* source = &orig;
    Path storage { 2, 2 };
    if (effect) source = &storage;
    *out = *source;
}
__attribute__((noinline)) void build(const Path& orig, bool effect, Builder* out) {
    const Path* source = &orig;
    Path storage { 2, 2 };
    if (effect) source = &storage;
    *out = *source;
}
__attribute__((noinline)) Path get(const Path& orig, bool effect) {
    const Path* source = &orig;
    Path storage { 2, 2 };
    if (effect) source = &storage;
    Path r = *source;
    return r;
}
__attribute__((noinline)) Path ret(const Path& orig, bool effect) {
    const Path* source = &orig;
    Path storage { 2, 2 };
    if (effect) source = &storage;
    return *source;
}
__attribute__((noinline)) int add(int* sum, bool local) {
    int own = 100;
    int* at = sum;
    if (local) at = &own;
    *at += 5;
    return own;
}
void run() {
    Path one { 1, 1 }, out { 0, 0 };
    Builder b(0);
    int sum = 0;
    apply(one, false, &out);
    printf("%d (1)\n", out.h.v);
    build(one, false, &b);
    printf("%d (1)\n", b.h.v);
    printf("%d (1)\n", get(one, false).h.v);
    printf("%d (1)\n", ret(one, false).h.v);
    int own = add(&sum, false);
    printf("%d %d (100 5)\n", own, sum);
}
}
namespace selected {
struct H {
    int v;
    H(int x = 0) : v(x) { }
    H(const H& o) : v(o.v) { }
    H& operator=(const H& o) {
        v = o.v;
        return *this;
    }
};
struct Path {
    H h;
    int k;
    int len() const { return k; }
};
struct Plain {
    int a, b, c;
};
template <typename T> __attribute__((noinline)) void sel(const T& orig, T* out, bool b, T other) {
    const T* p = &orig;
    T store = other;
    if (b) {
        store = other;
        p = &store;
    }
    *out = *p;
}
template <typename T> __attribute__((noinline)) T sel2(T orig, bool b) {
    T* p = &orig;
    T store = orig;
    if (b) p = &store;
    T r = *p;
    return r;
}
template <typename T> __attribute__((noinline)) void sel3(T orig, T other, bool b, T* out) {
    T* p = &orig;
    if (b) p = &other;
    *out = *p;
}
template <typename T> __attribute__((noinline)) void sel4(T orig, T other, bool b, T* out) {
    T& r = b ? other : orig;
    *out = r;
    T* p = b ? &other : &orig;
    *out = *p;
}
__attribute__((noinline)) int sel5(int a, int b, bool c) {
    int* p = &a;
    if (c) p = &b;
    *p += 100;
    int* q = &a;
    (*q)++;
    if (c) q = &b;
    int& r = *q;
    r *= 2;
    return a * 1000 + b;
}
__attribute__((noinline)) int sel6(int a, int b, bool c) {
    int* p = &a;
    if (c) p = &b;
    ++*p;
    --p[0];
    p[0] += 3;
    return a * 1000 + b;
}
struct In {
    int x;
    int y;
};
struct Out {
    In i;
    int z;
};
__attribute__((noinline)) int sel7(bool c) {
    Out a { { 1, 2 }, 3 }, b { { 4, 5 }, 6 };
    Out* p = &a;
    if (c) p = &b;
    p->i.x += 10;
    In* q = &a.i;
    if (c) q = &b.i;
    q->y -= 1;
    q->x++;
    In cc = *q;
    return a.i.x * 1000 + b.i.x + cc.y * 100000;
}
__attribute__((noinline)) int sel8(bool c) {
    Path a { H(1), 2 }, b { H(3), 4 };
    const Path* p = &a;
    if (c) p = &b;
    Path r = *p;
    Path s;
    s = *p;
    auto f = [p2 = *p] { return p2.h.v; };
    return r.h.v * 100 + s.h.v * 10 + f() + p->len() * 1000;
}
void run() {
    Path o;
    sel(Path { H(1), 1 }, &o, true, Path { H(2), 2 });
    printf("%d ", o.h.v);
    sel(Path { H(1), 1 }, &o, false, Path { H(2), 2 });
    printf("%d\n", o.h.v);
    sel3(Path { H(1), 1 }, Path { H(2), 2 }, true, &o);
    printf("%d ", o.h.v);
    sel3(Path { H(1), 1 }, Path { H(2), 2 }, false, &o);
    printf("%d\n", o.h.v);
    sel4(Path { H(1), 1 }, Path { H(2), 2 }, true, &o);
    printf("%d\n", o.h.v);
    Plain q;
    sel(Plain { 1, 1, 1 }, &q, true, Plain { 2, 2, 2 });
    printf("%d ", q.a);
    sel3(Plain { 1, 1, 1 }, Plain { 2, 2, 2 }, true, &q);
    printf("%d\n", q.a);
    printf("%d %d\n", sel5(1, 2, true), sel5(1, 2, false));
    printf("%d %d\n", sel6(1, 2, true), sel6(1, 2, false));
    printf("%d %d\n", sel7(true), sel7(false));
    printf("%d %d\n", sel8(true), sel8(false));
}
}
namespace loops {
enum class F { N, L };
enum class M { No, Ne, Li };
struct H {
    int v;
    H(int x = 0) : v(x) { }
    H(const H& o) : v(o.v) { }
};
struct P {
    H h;
    int k;
};
static bool supported(F filter, M mipmap) {
    const std::tuple<F, M> supported[] = { { F::N, M::No }, { F::L, M::No }, { F::L, M::Ne } };
    for (auto [f, m] : supported) {
        if (filter == f && mipmap == m) return true;
    }
    return false;
}
static const std::pair<int, int> table[] = { { 1, 2 }, { 3, 4 }, { 5, 6 } };
void run() {
    printf("%d %d %d %d (1 1 1 0)\n", supported(F::N, M::No), supported(F::L, M::No),
        supported(F::L, M::Ne), supported(F::N, M::Li));
    std::array<P, 3> a { { { H(1), 1 }, { H(2), 2 }, { H(3), 3 } } };
    for (auto x : a) printf("%d ", x.h.v);
    printf("array\n");
    for (auto [h, k] : a) printf("%d ", h.v + k);
    printf("array binding\n");
    for (auto x : { P { H(1), 1 }, P { H(2), 2 }, P { H(3), 3 } }) printf("%d ", x.h.v);
    printf("list\n");
    for (auto [x, y] : { std::pair { 1, 2 }, std::pair { 3, 4 } }) printf("%d ", x * 10 + y);
    printf("pair list\n");
    for (auto [x, y] : std::initializer_list<std::tuple<int, int>> { { 1, 2 }, { 3, 4 } })
        printf("%d ", x * 10 + y);
    printf("tuple list\n");
    for (auto [x, y] : table) printf("%d ", x * 10 + y);
    printf("static table\n");
    static const std::pair<H, int> inner[] = { { 1, 2 }, { 3, 4 }, { 5, 6 } };
    for (auto [x, y] : inner) printf("%d ", x.v * 10 + y);
    printf("static local table\n");
    std::vector<P> v(a.begin(), a.end());
    for (auto x : v) printf("%d ", x.h.v);
    printf("vector\n");
    P local[3] = { { H(1), 1 }, { H(2), 2 }, { H(3), 3 } };
    for (auto x : std::span<P>(local)) printf("%d ", x.h.v);
    printf("span\n");
    P* p = local;
    int n = 3;
    while (n--) {
        P x = *p++;
        printf("%d ", x.h.v);
    }
    printf("pointer\n");
    for (auto& x : local) {
        auto y = x;
        printf("%d ", y.h.v);
    }
    printf("reference, copy\n");
    for (const auto& x : local) {
        P y;
        y = x;
        printf("%d ", y.h.v);
    }
    printf("reference, assign\n");
    for (auto x : local) printf("%d ", x.h.v);
    printf("local array\n");
    std::pair<H, int> pairs[3] = { { 1, 2 }, { 3, 4 }, { 5, 6 } };
    for (auto x : pairs) printf("%d ", x.first.v * 10 + x.second);
    printf("local pairs\n");
    for (auto& [x, y] : pairs) { x.v += 1; }
    for (auto& x : pairs) printf("%d ", x.first.v);
    printf("binding by reference\n");
}
}
int main() {
    entries::run();
    scalars::run();
    arrays::run();
    chosen::run();
    selected::run();
    loops::run();
}

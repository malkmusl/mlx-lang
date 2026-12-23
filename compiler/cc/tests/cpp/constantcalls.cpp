// What the evaluator of constant expressions does with an address taken of
// a call's result, `c.add(1).add(2)`, `T(x, 1).me().touch()`,
// `b.me().bits = 5`, `(*p++).f()`: the call is made once. An invocation of
// a function has its own locals and by-value parameters, also inside
// another invocation of the same function. An automatic object's address
// is no constant (`static P s(&x)` is made at run time). Every value is
// computed at compile time and at run time.
#include <cstdio>
#include <initializer_list>

struct Log {
    int e[40];
    int n;
};
struct Temporary {
    Log *log;
    int v;
    constexpr Temporary(Log &o, int v) : log(&o), v(v) { o.e[o.n++] = v; }
    constexpr ~Temporary() { log->e[log->n++] = -v; }
    constexpr Temporary &me() { return *this; }
    constexpr int touch() const { return v; }
    constexpr void nop() const {}
};
constexpr void temporaries(Log &x) {
    Temporary(x, 1).me().touch();
    Temporary(x, 2).touch();
    int i = Temporary(x, 3).me().touch();
    Temporary(x, 4).me();
    Temporary(x, 5).me().nop();
    if (Temporary(x, 6).me().touch() == 6) i++;
}
constexpr Log logged() {
    Log r{};
    temporaries(r);
    return r;
}
constexpr Log log1 = logged();
constexpr Log log2[] = { logged() };
constinit Log log3 = logged();

struct Chain {
    int n = 0;
    constexpr Chain &add(int v) {
        n = n * 3 + v;
        return *this;
    }
    constexpr Chain *next(int v) {
        n = n * 3 + v;
        return this;
    }
    constexpr int get() const { return n; }
};
constexpr int chained() {
    Chain c;
    c.add(1).add(2).add(3);
    return c.n;
}
constexpr int pointed() {
    Chain c;
    c.next(1)->next(2)->next(3);
    (*c.next(1)).add(2);
    return c.n;
}
constexpr int ofTemporary() { return Chain().add(1).add(2).add(3).get(); }
constexpr int steps() {
    Chain a[3];
    Chain *p = a;
    (p++)->add(4);
    (*p++).add(5).add(1);
    p->add(7);
    return a[0].n + a[1].n * 100 + a[2].n * 10000;
}

constexpr int recursive(int n) {
    int a = n * 7;
    Chain c;
    c.add(n);
    if (n < 2) return n;
    int b = recursive(n - 1);
    int d = recursive(n - 2);
    return b + d + a + c.n;
}
constexpr int arrays(int n) {
    int a[3] = { n, n + 1, n + 2 };
    if (n == 0) return 1;
    int r = arrays(n - 1);
    return r * 2 + a[0] + a[1] * 5 + a[2];
}
constexpr int parameters(const int &n, const int &step) {
    if (n <= 0) return 0;
    int m = n - step;
    int rest = parameters(m, step);
    return n + rest + (m - n + step);
}
constexpr int closures(int n) {
    int k = n;
    auto f = [&k, n] { return k++ * 10 + n; };
    int inner = n ? closures(n - 1) : 0;
    return f() + f() + inner * 3;
}

struct Bits {
    unsigned a : 3, b : 5;
    int calls = 0;
    constexpr Bits() : a(0), b(0) {}
    constexpr Bits &me() {
        ++calls;
        return *this;
    }
};
constexpr int bits() {
    Bits b;
    b.me().a = 5;
    b.me().b = 9;
    b.me().b += 2;
    b.me().a++;
    return b.calls * 1000 + b.a * 100 + b.b;
}

constexpr int &counted(int &x, int &n) {
    ++n;
    return x;
}
constexpr int references() {
    int n = 0, x = 4;
    int *p = &counted(x, n);
    *p += 3;
    counted(x, n) += 2;
    int &r = counted(x, n);
    r++;
    const int &q = counted(x, n);
    return n * 100 + x + q;
}
constexpr int pointers() {
    int a[4] = { 1, 2, 3, 4 };
    int *p = a;
    int *q = &*p++;
    int *s = &p[1];
    *++p = 9;
    return *p * 1000 + *q * 100 + (p - a) * 10 + *s;
}
constexpr unsigned char narrow() {
    unsigned char c = 250;
    unsigned char *p = &c;
    *p += 10;
    bool b = false;
    bool *q = &b;
    *q = true;
    short s = -3;
    short &t = s;
    t -= 5;
    return c + b * 16 + (s == -8) * 32;
}
constexpr float floats() {
    float f = 1.5f;
    float *p = &f;
    *p *= 3;
    double d = f;
    double &e = d;
    e += 0.25;
    f -= (float)d;
    return f;
}
constexpr int swapped() {
    int a = 3, b = 4;
    auto swap = [](int &x, int &y) {
        int t = x;
        x = y;
        y = t;
    };
    swap(a, b);
    int *p = &a;
    int **pp = &p;
    **pp += 40;
    *pp = &b;
    **pp *= 2;
    return a * 100 + b;
}

struct Address {
    const int *p;
    constexpr Address(const int *q) : p(q) {}
    constexpr const int &get() const { return *p; }
};
int ofLocal(int k) {
    int x = k;
    static Address s(&x);
    return s.p == &x;
}
int through(int k) {
    int x = k;
    const int &r = Address(&x).get();
    return r + (Address(&x).p == &x);
}
constexpr int larger(const int &a, const int &b) { return a < b ? b : a; }
int constants() {
    constexpr int a = 4, b = 9;
    const int c = 6;
    static_assert(larger(a, b) == 9);
    constexpr int m = larger(larger(a, c), 5);
    return m;
}

#define BOTH(X)                                             \
    {                                                       \
        constexpr int k = X;                                \
        int v = X;                                          \
        printf("%s: constant %d, run %d\n", #X, k, v);      \
    }

int main() {
    constexpr Log l = logged();
    for (const Log &r : { log1, log2[0], log3, l, logged() }) {
        for (int i = 0; i < r.n; ++i) printf(" %d", r.e[i]);
        puts("");
    }
    BOTH(chained())
    BOTH(pointed())
    BOTH(ofTemporary())
    BOTH(steps())
    BOTH(recursive(5))
    BOTH(arrays(3))
    BOTH(parameters(9, 2))
    BOTH(closures(3))
    BOTH(bits())
    BOTH(references())
    BOTH(pointers())
    BOTH(narrow())
    BOTH(int(floats() * 100))
    BOTH(swapped())
    printf("%d %d %d\n", ofLocal(7), through(3), constants());
}

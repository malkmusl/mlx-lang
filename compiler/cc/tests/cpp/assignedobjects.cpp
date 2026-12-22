// The value of an assignment, a compound one, ++x and --x is the object
// assigned, an lvalue ([expr.ass]/1, [expr.pre.incr]/1), and so is a
// conditional's of two objects of one type ([expr.cond]/4), of scalars as
// of classes: a reference binds to the object, not to a copy, and
// overloads and deduction see an lvalue.
#include <cstdio>
#include <type_traits>

struct Counter {
    int n;
    short h;
    long double wide;
    unsigned bits : 3;
    int &set(int v) { return n = v; }
    int &increased() { return ++n; }
    int &added(int v) { return n += v; }
    int &chosen(bool own, int &other) { return own ? n : other; }
};
struct Pair { int a, b; };

static int kind(int &) { return 1; }
static int kind(const int &) { return 2; }
static int kind(int &&) { return 3; }
template<class T> static const char *category(T &&) { return std::is_lvalue_reference<T>::value ? "lvalue" : "rvalue"; }
template<class T> static T &setBoth(T &a, T &b, T v) { return a = b = v; }
static void addHundred(int &r) { r += 100; }
static int calls;
static int next() { return calls++; }

constexpr int steps(int n) {
    int x = 0, a[4] = {};
    for (int i = 0; i < n; ++i) {
        (x += i) *= 2;
        ++(a[i & 3] = x);
        int &r = (a[1] -= 1);
        r += 2;
    }
    int &q = ++x;
    q = q + 1;
    int *p = &(x = x + 1);
    *p += 3;
    return x * 10 + a[0] + a[1];
}

int main(int argc, char **) {
    const bool yes = argc > 0;
    Counter c = {1, 2, 1.5L, 0};
    c.set(5) = 6;
    printf("%d ", c.n);
    c.increased() *= 2;
    printf("%d ", c.n);
    c.added(1) += 10;
    printf("%d\n", c.n);
    int x = 1, y = 2;
    const int fixed = 3;
    c.chosen(true, y) = 77;
    c.chosen(false, y) = 78;
    printf("%d %d\n", c.n, y);
    int &a = (x = 5);
    a++;
    int &b = ++x;
    b *= 2;
    int &d = x -= 3;
    --d;
    printf("%d\n", x);
    addHundred(x = 1);
    addHundred(--y);
    addHundred(yes ? x : y);
    printf("%d %d\n", x, y);
    printf("%d%d%d%d %d%d%d%d\n", kind(x = 1), kind(++x), kind(x++), kind(x + 1), kind(yes ? x : y), kind(yes ? fixed : x), kind(yes ? x : 1), kind(yes ? 1 : 2));
    printf("%s %s %s\n", category(x = 2), category(yes ? x : y), category(yes ? x : 2));
    static_assert(std::is_same<decltype(x = 1), int &>::value && std::is_same<decltype(++x), int &>::value && std::is_same<decltype(x++), int>::value, "");
    static_assert(std::is_same<decltype(yes ? x : y), int &>::value && std::is_same<decltype(yes ? fixed : x), const int &>::value, "");
    int *p = &(x = 3);
    *p += 4;
    (yes ? x : y)++;
    (x += 2) -= 1;
    ++(yes ? (x += 1) : y);
    printf("%d\n", x);
    // The place assigned is computed once.
    int list[4] = {};
    ++(list[next()] = 5);
    int &second = list[next()] += 7;
    second++;
    printf("%d %d %d\n", list[0], list[1], calls);
    // Other types, and a bit-field, whose reference is a temporary's.
    long double &w = c.wide *= 2;
    w += 1;
    double e = 0, f = 0;
    setBoth(e, f, 2.5) += 1;
    char ch = 'a';
    char &letter = ++ch;
    letter++;
    volatile int v = 1;
    volatile int &rv = v = 5;
    rv = 6;
    const int &bits = (c.bits = 9);
    printf("%g %g %g %c %d %d %d\n", (double)c.wide, e, f, ch, (int)v, bits, (int)c.bits);
    // A class assigned by its bytes.
    Pair m = {1, 2}, n = {3, 4};
    Pair &r = (m = n);
    r.a = 10;
    (n = m).b = 20;
    printf("%d %d %d %d\n", m.a, m.b, n.a, n.b);
    static_assert(steps(5) != 0, "");
    constexpr int made = steps(6);
    printf("%d %d\n", made, steps(argc ? 6 : 5) == made);
    return 0;
}

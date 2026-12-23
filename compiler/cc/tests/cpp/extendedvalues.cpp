// A long double value nothing takes leaves the x87 register stack: a
// member's initializer after another's in a constructor (or in an
// aggregate's braces), the arm of a conditional whose other one is void.
// Each left one there, and after seven of them every load of a long
// double was the "indefinite" NaN.
#include <cstdio>
struct Constructed {
    int a = 1;
    long double m = 2.5;
    Constructed() {}
};
struct Listed {
    int a;
    long double m;
    Listed(int v) : a(v), m(v + 0.5L) {}
};
struct Two : Listed {
    long double last = 7.25L;
    Two() : Listed(3) {}
};
struct Aggregate { int a = 1; long double m = 2.5; };
struct Moved {
    long double x, y;
    Moved(long double v) : x(v), y(v * 2) {}
    Moved(const Moved &o) : x(o.x), y(o.y) {}
    Moved &operator=(const Moved &o) { x = o.x, y = o.y; return *this; }
};
static long double stored;
static void nothing() {}
static void either(bool c, long double v) { c ? void(stored = v) : nothing(); }
int main() {
    for (int i = 0; i < 20; i++) {
        Constructed c;
        Listed l(i);
        Two t;
        Aggregate a, b = { i }, d{};
        Moved m(i), n = m;
        n = m;
        either(i % 2, i);
        volatile long double v = 3.5;
        long sum = (long)(c.m * 2) + (long)(l.m * 2) + (long)(t.m + t.last * 4) + (long)((a.m + b.m + d.m) * 2) + (long)(n.x + n.y) + (long)stored + (long)(v * 2);
        if (i % 5 == 4) std::printf("%d: %ld\n", i, sum);
    }
    return 0;
}

// Classes through `...` (compiler/cc/tests/varargstructs.c's cases in
// C++): va_arg takes a trivially copyable class where its class has it
// passed, in general-purpose and SSE registers by its eightbytes or in
// memory; a class with a base, one holding classes, one of a scoped enum
// and a double; read into a reference (each argument has a place of its
// own while the others are read), through a member function, in a
// function template's instance, in a member function with `this` and a
// result in memory before the list, in a lambda. va_arg read every class
// from the overflow area. g++'s output.
#include <cstdarg>
#include <cstdio>

struct II { int a; int b; };
struct ID { int a; double d; };
struct DD { double a; double b; };
struct B24 { long a; long b; long c; };
struct Base { double x; };
struct Derived : Base { int i; };
struct Point { float x, y; float length2() const { return x * x + y * y; } };
struct Holder { Point p; II i; };
enum class Kind : long { one = 1, two = 2 };
struct Tagged { Kind k; double v; };

// (the list by value: its caller reads a copy and leaves it, C11 7.16)
template <class T> __attribute__((noinline)) T next(va_list ap) { return va_arg(ap, T); }

static void show(const II& v) { printf(" II %d %d", v.a, v.b); }
static void show(const ID& v) { printf(" ID %d %g", v.a, v.d); }
static void show(const DD& v) { printf(" DD %g %g", v.a, v.b); }
static void show(const B24& v) { printf(" B24 %ld %ld %ld", v.a, v.b, v.c); }
static void show(const Derived& v) { printf(" Derived %g %d", v.x, v.i); }
static void show(const Point& v) { printf(" Point %g %g (%g)", v.x, v.y, v.length2()); }
static void show(const Holder& v) { printf(" Holder %g %g %d %d", v.p.x, v.p.y, v.i.a, v.i.b); }
static void show(const Tagged& v) { printf(" Tagged %ld %g", (long)v.k, v.v); }
// two arguments alive at once, each in its own place
__attribute__((noinline)) static void both(const DD& a, const ID& b, const DD& c) { show(a); show(b); show(c); }

__attribute__((noinline)) void vtake(const char* kinds, va_list ap)
{
    for (const char* k = kinds; *k; k++) {
        switch (*k) {
        case 'c': show(va_arg(ap, II)); break;
        case 'e': show(va_arg(ap, ID)); break;
        case 'g': show(va_arg(ap, DD)); break;
        case 'l': show(va_arg(ap, B24)); break;
        case 'r': show(va_arg(ap, Derived)); break;
        case 'p': show(va_arg(ap, Point)); break;
        case 'h': show(va_arg(ap, Holder)); break;
        case 't': show(va_arg(ap, Tagged)); break;
        case 'm': printf(" length2 %g", va_arg(ap, Point).length2()); break;
        case '3': { const DD& a = va_arg(ap, DD); const ID& b = va_arg(ap, ID); const DD& c = va_arg(ap, DD); both(a, b, c); break; }
        case 'I': printf(" int %d", va_arg(ap, int)); break;
        case 'D': printf(" double %g", va_arg(ap, double)); break;
        }
    }
    printf("\n");
}
__attribute__((noinline)) void take(const char* kinds, ...)
{
    va_list ap;
    va_start(ap, kinds);
    vtake(kinds, ap);
    va_end(ap);
}
// through a template: the type is the instance's
__attribute__((noinline)) void templated(int n, ...)
{
    va_list ap;
    va_start(ap, n);
    for (int i = 0; i < n; i++) {
        va_list copy;
        va_copy(copy, ap);
        show(next<DD>(copy));
        va_end(copy);
        DD d = va_arg(ap, DD);
        va_copy(copy, ap);
        show(next<Derived>(copy));
        va_end(copy);
        Derived e = va_arg(ap, Derived);
        show(va_arg(ap, II));
        printf(" %g\n", d.a + d.b + e.x + e.i);
    }
    va_end(ap);
}
// a member function: `this` takes rdi; and a result in memory, its address before it
struct Sink {
    int seen;
    __attribute__((noinline)) void take(const char* kinds, ...)
    {
        va_list ap;
        va_start(ap, kinds);
        printf("%d:", seen++);
        vtake(kinds, ap);
        va_end(ap);
    }
    __attribute__((noinline)) B24 sum(DD first, int n, ...)
    {
        B24 r = { 0, 0, seen };
        va_list ap;
        va_start(ap, n);
        for (int i = 0; i < n; i++) {
            ID v = va_arg(ap, ID);
            r.a += v.a;
            r.b += (long)(v.d + first.a + first.b);
        }
        va_end(ap);
        return r;
    }
};

int main()
{
    II ii = { 11, 12 };
    ID id = { 31, 32.5 };
    DD dd = { 51.5, 52.5 };
    B24 b24 = { 101, 102, 103 };
    Derived derived; derived.x = 61.5; derived.i = 62;
    Point point = { 3, 4 };
    Holder holder = { { 1.5f, 2.5f }, { 71, 72 } };
    Tagged tagged = { Kind::two, 81.5 };

    take("ceglrpht", ii, id, dd, b24, derived, point, holder, tagged);
    take("mIm", point, 5, point);
    take("3", dd, id, dd);
    take("DDDDDD3", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, dd, id, dd);
    take("IIII3I", 1, 2, 3, 4, dd, id, dd, 5);
    take("rrrrrrrrr", derived, derived, derived, derived, derived, derived, derived, derived, derived);
    take("tttttttt", tagged, tagged, tagged, tagged, tagged, tagged, tagged, tagged);
    take("hhhhhhh", holder, holder, holder, holder, holder, holder, holder);
    templated(2, dd, derived, ii, dd, derived, ii);
    Sink sink = { 7 };
    sink.take("cegl", ii, id, dd, b24);
    sink.take("gggggIIIIIce", dd, dd, dd, dd, dd, 1, 2, 3, 4, 5, ii, id);
    B24 r = sink.sum(dd, 3, id, id, id);
    printf("sum %ld %ld %ld\n", r.a, r.b, r.c);
    r = sink.sum(dd, 5, id, id, id, id, id);
    printf("sum %ld %ld %ld\n", r.a, r.b, r.c);
    auto lambda = [&](const char* kinds, ...) {
        va_list ap;
        va_start(ap, kinds);
        printf("lambda %d:", sink.seen);
        vtake(kinds, ap);
        va_end(ap);
    };
    lambda("gce", dd, ii, id);
    return 0;
}

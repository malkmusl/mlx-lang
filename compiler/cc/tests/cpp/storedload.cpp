// A load of what a store just before it wrote: the value, extended as
// the load extends (narrow, signed or not), floats as floats.
#include <stdio.h>
#include <optional>
#include <string.h>

struct Box { signed char s; unsigned char u; short h; int i; long l; float f; double d; };

__attribute__((noinline)) long narrow(long v)
{
    Box b;
    b.s = (signed char)v;
    long r1 = b.s;
    b.u = (unsigned char)v;
    long r2 = b.u;
    b.h = (short)v;
    long r3 = b.h;
    b.i = (int)v;
    long r4 = b.i;
    return r1 * 1000000 + r2 * 10000 + r3 * 100 + r4;
}

__attribute__((noinline)) double floats(float x, double y)
{
    Box b;
    b.f = x;
    float f = b.f;
    b.d = y;
    double d = b.d;
    return f + d;
}

__attribute__((noinline)) int punned(float x)
{
    union { float f; int i; } u;
    u.f = x;
    return u.i;
}

__attribute__((noinline)) int written(int* p, int v)
{
    *p = v;
    return *p + 1;
}

struct Named { int* count; Named() : count(nullptr) {} ~Named() { if (count) --*count; } };
struct Id { unsigned char kind; Named name; };

__attribute__((noinline)) int lookup(const Id& id) { return id.kind; }

static int styleOf(const std::optional<Id>& id)
{
    if (id)
        return lookup(*id);
    return -1;
}

__attribute__((noinline)) int empty() { return styleOf({ }); }

__attribute__((noinline)) int full()
{
    Id id;
    id.kind = 7;
    return styleOf(id);
}

int main()
{
    printf("%ld %ld\n", narrow(255), narrow(-2));
    printf("%.2f\n", floats(1.5f, 2.25));
    printf("%d\n", punned(1.0f));
    int x = 4;
    int w = written(&x, 9);
    printf("%d %d\n", w, x);
    printf("%d %d\n", empty(), full());
    return 0;
}

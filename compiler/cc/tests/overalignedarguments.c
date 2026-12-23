// Structures aligned beyond 16 passed by value: in memory, at a multiple
// of their alignment from the start of the argument area, which the
// caller aligns to the largest of them (System V 3.2.3). First, between
// others, several of them, through ... and a pointer, in the arguments
// of a call that is itself an argument, and as results.
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>

struct Wide { int value; } __attribute__((aligned(32)));
struct Wider { long a, b; } __attribute__((aligned(64)));
struct Even { _Alignas(16) long a; long b, c; };
typedef int aligned_int __attribute__((aligned(32)));
#define NOINLINE __attribute__((noinline))
static int at(const void *p, unsigned alignment) { return (uintptr_t)p % alignment == 0; }

NOINLINE static int take(struct Wide w) { return w.value * 10 + at(&w, 32); }
NOINLINE static struct Wide make(int v) { struct Wide w; w.value = v; return w; }
NOINLINE static struct Wider pair(long a, long b) { struct Wider w; w.a = a; w.b = b; return w; }
NOINLINE static long between(long first, struct Wider w, long last) { return first * 10000 + w.a * 1000 + w.b * 100 + last * 10 + at(&w, 64); }
NOINLINE static long several(int a, int b, int c, int d, int e, int f, int g, struct Wide w, char h, struct Wider x, struct Even y, double z, struct Wide v) {
    printf("%d %d %d %d %d %d %d | %d %d | %ld %ld | %ld %ld %ld | %g | %d\n", a, b, c, d, e, f, g, w.value, h, x.a, x.b, y.a, y.b, y.c, z, v.value);
    return at(&w, 32) + at(&x, 64) + at(&y, 16) + at(&v, 32);
}
NOINLINE static long listed(int count, ...) {
    va_list list;
    long sum = 0;
    va_start(list, count);
    for (int i = 0; i < count; i++) {
        sum = sum * 10 + va_arg(list, int);
        sum = sum * 10 + va_arg(list, struct Wide).value;
        struct Wider w = va_arg(list, struct Wider);
        sum = (sum * 10 + w.a) * 10 + w.b;
        sum = sum * 10 + (long)va_arg(list, double);
    }
    va_end(list);
    return sum;
}
NOINLINE static int scalars(int a, int b, int c, int d, int e, int f, aligned_int g, int h) { return a + b + c + d + e + f + g * 10 + h * 100; }

// Reached with the stack at every multiple of 16.
NOINLINE static long deep(int n, struct Wider w) {
    char pad[17];
    pad[n] = (char)n;
    if (n == 0) return w.a * 10 + w.b;
    return deep(n - 1, pair(w.a + 1, w.b)) + at(&w, 64) + pad[n] - n;
}

int main(void) {
    struct Wide w = { 42 };
    printf("%d %d\n", take(w), take(make(7)));
    struct Wider x = pair(3, 4);
    printf("%ld %ld %ld\n", x.a, x.b, between(1, x, 9));
    struct Even y = { 5, 6, 7 };
    printf("%ld\n", several(1, 2, 3, 4, 5, 6, 7, w, 'a', x, y, 2.5, make(8)));
    long (*through)(long, struct Wider, long) = between;
    printf("%ld\n", through(2, pair(take(make(1)), (long)between(0, pair(0, 1), 2)), 3) + take(w));
    printf("%ld\n", listed(2, 1, make(2), pair(3, 4), 5.0, 6, make(7), pair(8, 9), 1.0));
    printf("%d\n", scalars(1, 2, 3, 4, 5, 6, 7, 8));
    printf("%ld\n", deep(6, x));
    return 0;
}

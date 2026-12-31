// Locals with __attribute__((cleanup(f))) and several returns: whichever
// return is taken ends what is in scope there, the innermost first, after
// its value is made (the fast back end lets the returns share their ends).
#include <stdio.h>

struct lock { int *count; int name; };
static int order;
static void release(struct lock *l) {
    if (l->count) { --*l->count; order = order * 10 + l->name; }
}
__attribute__((noinline)) static struct lock take(int *count, int name) {
    ++*count;
    return (struct lock){count, name};
}
#define HOLD(v, c, n) struct lock v __attribute__((cleanup(release))) = take(c, n)

__attribute__((noinline)) static int several(int *count, int n) {
    HOLD(a, count, 1);
    if (n == 0) return *count;
    HOLD(b, count, 2);
    if (n == 1) return *count * 10;
    for (int i = 0; i < n; i++) {
        HOLD(c, count, 3);
        if (i == 2) return *count * 100;
        if (n == 2) continue;
        if (n == 5) break;
    }
    if (n == 3) { HOLD(d, count, 4); return -*count; }
    return n;
}
__attribute__((noinline)) static void nothing(int *count, int n) {
    HOLD(a, count, 1);
    if (n == 0) return;
    HOLD(b, count, 2);
    if (n == 1) return;
    *count += 100;
}
struct wide { long a, b, c; };
__attribute__((noinline)) static struct wide in_memory(int *count, int n) {
    HOLD(a, count, 1);
    struct wide w = {n, n + 1, n + 2};
    if (n == 0) return w;
    HOLD(b, count, 2);
    if (n == 1) return (struct wide){*count, 7, 8};
    w.c = *count;
    return w;
}
__attribute__((noinline)) static double single(int *count, int n) {
    HOLD(a, count, 5);
    double sum = 0;
    for (int i = 0; i < n; i++) sum += i * 0.5 * *count;
    return sum;
}

int main(void) {
    int count = 0;
    for (int n = 0; n < 7; n++) {
        order = 0;
        int r = several(&count, n);
        printf("several %d: %d, left %d, order %d\n", n, r, count, order);
    }
    for (int n = 0; n < 3; n++) {
        order = 0;
        nothing(&count, n);
        printf("nothing %d: left %d, order %d\n", n, count, order);
    }
    count = 0;
    for (int n = 0; n < 3; n++) {
        order = 0;
        struct wide w = in_memory(&count, n);
        printf("in memory %d: %ld %ld %ld, left %d, order %d\n", n, w.a, w.b, w.c, count, order);
    }
    order = 0;
    double d = single(&count, 4);
    printf("single %g, left %d, order %d\n", d, count, order);
    return 0;
}

// A structure passed by value in memory, a field of it narrower than a
// word changed, then the whole returned, copied out or passed on: the
// fields beside the changed one, in the same word, are the caller's,
// though the function never writes them.
#include <stdio.h>
#include <string.h>

struct Bytes { char c[3]; char rest[40]; };
struct Shorts { short h[3]; char rest[40]; };
struct Mixed { int a; float b; _Bool flag; char tag; long l[3]; };
struct Pair { unsigned low, high; long l[3]; };
#define NOINLINE __attribute__((noinline))

NOINLINE static struct Bytes first(struct Bytes b, int k) { b.c[0] += k; return b; }
NOINLINE static struct Bytes last(struct Bytes b) { b.c[2] = 9; return b; }
NOINLINE static struct Shorts middle(struct Shorts s, int k) { s.h[1] += k; return s; }
NOINLINE static struct Mixed number(struct Mixed m, int k) { m.a += k; return m; }
NOINLINE static struct Mixed flagged(struct Mixed m) { m.flag = !m.flag; return m; }
NOINLINE static void put(struct Bytes b, struct Bytes *out) { b.c[1] = 7; *out = b; }
NOINLINE static long sum(struct Mixed m) { return m.a + (long)m.b * 10 + m.flag * 100 + m.tag * 1000 + m.l[2] * 100000; }
NOINLINE static long passed(struct Mixed m, int tag) { m.tag = (char)tag; return sum(m); }
NOINLINE static struct Pair half(struct Pair p, unsigned v) { if (v > 3) p.high = v; else p.low = v; return p; }
NOINLINE static unsigned long word(struct Pair p) { unsigned long w; p.low = 5; memcpy(&w, &p, 8); return w; }

int main(void) {
    struct Bytes b = { { 1, 2, 3 }, { 4, 5, 6, 7, 8 } };
    struct Shorts s = { { 1, 2, 3 }, { 4 } };
    struct Mixed m = { 1, 2.5f, 1, 'x', { 4, 5, 6 } };
    struct Pair p = { 1, 2, { 3, 4, 5 } };
    b = first(b, 5);
    printf("%d %d %d %d %d\n", b.c[0], b.c[1], b.c[2], b.rest[0], b.rest[4]);
    b = last(b);
    printf("%d %d %d %d\n", b.c[0], b.c[1], b.c[2], b.rest[1]);
    put(b, &b);
    printf("%d %d %d %d\n", b.c[0], b.c[1], b.c[2], b.rest[1]);
    s = middle(s, 5);
    printf("%d %d %d %d\n", s.h[0], s.h[1], s.h[2], s.rest[0]);
    m = flagged(number(m, 5));
    printf("%d %g %d %c %ld\n", m.a, m.b, m.flag, m.tag, m.l[2]);
    printf("%ld\n", passed(m, 3));
    p = half(half(p, 9), 3);
    printf("%u %u %ld %lx\n", p.low, p.high, p.l[2], word(p));
    return 0;
}

#include <stdio.h>
// A two-int struct copied member by member and passed as one word: one
// 8-byte load of the source, unless something writes in between.
struct LU { int v; };
struct P { LU x, y; };
__attribute__((noinline)) long take(P p) { return (long)p.x.v * 1000 + p.y.v; }
__attribute__((noinline)) long copied(const P *s) { P q { s->x, s->y }; return take(q); }
__attribute__((noinline)) long swapped(const P *s) { P q { s->y, s->x }; return take(q); }
__attribute__((noinline)) long reversed(const P *s) { P q; q.y = s->y; q.x = s->x; return take(q); }
__attribute__((noinline)) long written(P *s) { P q { s->x, s->y }; s->x.v = 5; return take(q) + s->x.v; }
__attribute__((noinline)) long self(int a, int b) {
    P pair[2] = { { { a } , { b } }, { { 0 }, { 0 } } };
    pair[1] = P { pair[0].x, pair[0].y };
    pair[0].x.v = 9;
    return take(pair[1]) * 10 + pair[0].x.v;
}
__attribute__((noinline)) long misaligned(const int *s) { P q { { s[1] }, { s[2] } }; return take(q); }
__attribute__((noinline)) long halfAfter(const P *s) { P q { s->x, s->y }; q.y.v = 11; return take(q); }
__attribute__((noinline)) long twoSources(const P *s, const P *t) { P q { s->x, t->y }; return take(q); }
__attribute__((noinline)) long intoSource(P *s) { P q; q.x = s->x; s->y.v = 77; q.y = s->y; return take(q); }
__attribute__((noinline)) long chained(const P *s) { P a { s->x, s->y }; P b { a.x, a.y }; P c { b.y, b.x }; return take(b) * 100000 + take(c); }
int main() {
    P p { { 3 }, { -4 } };
    int arr[4] = { 1, 2, 3, 4 };
    printf("%ld %ld %ld\n", copied(&p), swapped(&p), reversed(&p));
    printf("%ld %d\n", written(&p), p.x.v);
    printf("%ld %ld\n", self(7, 8), misaligned(arr));
    P r { { 6 }, { 2 } };
    printf("%ld %ld %ld %ld\n", halfAfter(&r), twoSources(&r, &p), intoSource(&r), chained(&r));
}

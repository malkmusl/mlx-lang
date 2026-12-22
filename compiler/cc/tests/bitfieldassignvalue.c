/* The value of an assignment to a bit-field is the value the field holds
   after it (C11 6.5.16p3): the value cut to the field's width and
   sign-extended, for =, the compound assignments and ++ and --. */
#include <stdio.h>
#include <stdbool.h>
struct S {
    unsigned u : 4;
    int s : 4;
    unsigned one : 1;
    bool b : 1;
    unsigned long long wide : 40;
    long long sixty : 60;
    unsigned char tail : 3;
};
struct Counter { unsigned head : 3, rest : 29; } counter = { 6, 0 };
static int ring[8] = { 10, 11, 12, 13, 14, 15, 16, 17 };
__attribute__((noinline)) static int push(struct Counter *c) { return ring[++c->head]; }
__attribute__((noinline)) static unsigned flip(struct S *s) { return s->one = ~s->one; }
int main(void) {
    volatile int big = 0x1f, seven = 7;
    struct S t = { 0 };
    int a = t.u = big, b = t.s = big, c = (t.u = 0x35) + 1, d;
    printf("%d %d %d %d %d\n", a, b, c, t.u, t.s);
    a = t.u = t.s = 0x1a;
    printf("%d %d %d\n", a, t.u, t.s);
    a = t.u += 9;
    b = t.s -= 5;
    c = t.u <<= 1;
    d = t.u |= 0xf0;
    printf("%d %d %d %d\n", a, b, c, d);
    t.u = 15; t.s = 7;
    a = ++t.u; b = ++t.s; c = --t.u; d = --t.s;
    printf("%d %d %d %d\n", a, b, c, d);
    t.u = 15; t.s = -8;
    a = t.u++; b = t.s--;
    printf("%d %d %d %d\n", a, b, t.u, t.s);
    a = push(&counter); b = push(&counter);
    printf("%d %d %d\n", a, b, counter.head);
    a = flip(&t); b = flip(&t);
    printf("%d %d %d\n", a, b, (t.b = seven) + 1);
    long long w = t.wide = -1, x = t.sixty = (1LL << 59) | seven;
    printf("%lld %lld %d\n", w, x, (t.tail = seven + 2) * 2);
    if ((t.u = 0x10)) puts("sixteen"); else puts("zero");
    switch (t.tail = 12) { case 4: puts("four"); break; default: puts("twelve"); }
    while ((t.u += 5) != 2) a++;
    printf("%d\n", a);
    return 0;
}

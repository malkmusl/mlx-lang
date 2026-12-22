/* Structs and unions through `...` (System V x86-64 3.2.3 and 3.5.7):
   va_arg takes each where its class has it passed. One of at most 16
   bytes comes in registers, an eightbyte in a general-purpose or an SSE
   one, when all of its eightbytes still fit them, else whole in memory;
   a larger one, and one holding a long double, in memory, at 16 when it
   is aligned so. va_start counts the registers the named parameters took,
   structs among them. gcc's output.
   (va_arg read every struct from the overflow area, and va_start counted
   one general register for every named parameter that is not floating.
   A struct that needs only SSE registers went to memory once more than
   six integers were passed, and one that needs only general ones after
   more than eight doubles: `seven ints, two doubles in a struct`.) */
#include <stdarg.h>
#include <stdio.h>

struct I8 { long a; };
struct I4 { int a; };
struct II { int a; int b; };
struct LL { long a; long b; };
struct ID { int a; double d; };
struct DI { double d; int a; };
struct DD { double a; double b; };
struct D1 { double a; };
struct F2 { float a; float b; };
struct F4 { float a, b, c, d; };
struct FI { float a; int b; };
struct C3 { char a, b, c; };
struct C12 { int a, b, c; };
struct CD { char c; double d; };
struct B24 { long a; long b; long c; };
struct D24 { double a; double b; double c; };
struct LD { long double x; };
struct W { __int128 w; };
struct A16 { long a; } __attribute__((aligned(16)));
union U { double d; long l; };
union UF { float f[4]; double d; };
struct N { struct { float x; float y; } p; struct { int i; char c; } q; };
struct AR { double v[2]; };
struct AC { char c[16]; };

/* The list handed on: each letter of `kinds` is the next argument's type. */
__attribute__((noinline)) static void vtake(const char *kinds, va_list ap) {
    for (const char *k = kinds; *k; k++) {
        switch (*k) {
        case 'a': { struct I8 v = va_arg(ap, struct I8); printf(" I8 %ld", v.a); break; }
        case 'b': { struct I4 v = va_arg(ap, struct I4); printf(" I4 %d", v.a); break; }
        case 'c': { struct II v = va_arg(ap, struct II); printf(" II %d %d", v.a, v.b); break; }
        case 'd': { struct LL v = va_arg(ap, struct LL); printf(" LL %ld %ld", v.a, v.b); break; }
        case 'e': { struct ID v = va_arg(ap, struct ID); printf(" ID %d %g", v.a, v.d); break; }
        case 'f': { struct DI v = va_arg(ap, struct DI); printf(" DI %g %d", v.d, v.a); break; }
        case 'g': { struct DD v = va_arg(ap, struct DD); printf(" DD %g %g", v.a, v.b); break; }
        case 'h': { struct D1 v = va_arg(ap, struct D1); printf(" D1 %g", v.a); break; }
        case 'i': { struct F2 v = va_arg(ap, struct F2); printf(" F2 %g %g", v.a, v.b); break; }
        case 'j': { struct F4 v = va_arg(ap, struct F4); printf(" F4 %g %g %g %g", v.a, v.b, v.c, v.d); break; }
        case 'k': { struct FI v = va_arg(ap, struct FI); printf(" FI %g %d", v.a, v.b); break; }
        case 'n': { struct C3 v = va_arg(ap, struct C3); printf(" C3 %d %d %d", v.a, v.b, v.c); break; }
        case 'o': { struct C12 v = va_arg(ap, struct C12); printf(" C12 %d %d %d", v.a, v.b, v.c); break; }
        case 'p': { struct CD v = va_arg(ap, struct CD); printf(" CD %d %g", v.c, v.d); break; }
        case 'l': { struct B24 v = va_arg(ap, struct B24); printf(" B24 %ld %ld %ld", v.a, v.b, v.c); break; }
        case 'm': { struct D24 v = va_arg(ap, struct D24); printf(" D24 %g %g %g", v.a, v.b, v.c); break; }
        case 'x': { struct LD v = va_arg(ap, struct LD); printf(" LD %Lg", v.x); break; }
        case 'w': { struct W v = va_arg(ap, struct W); printf(" W %ld %ld", (long)(v.w >> 64), (long)v.w); break; }
        case 'q': { __int128 v = va_arg(ap, __int128); printf(" i128 %ld %ld", (long)(v >> 64), (long)v); break; }
        case 't': { struct A16 v = va_arg(ap, struct A16); printf(" A16 %ld", v.a); break; }
        case 'u': { union U v = va_arg(ap, union U); printf(" U %ld", v.l); break; }
        case 'v': { union UF v = va_arg(ap, union UF); printf(" UF %g %g %g %g", v.f[0], v.f[1], v.f[2], v.f[3]); break; }
        case 'y': { struct N v = va_arg(ap, struct N); printf(" N %g %g %d %d", v.p.x, v.p.y, v.q.i, v.q.c); break; }
        case 'r': { struct AR v = va_arg(ap, struct AR); printf(" AR %g %g", v.v[0], v.v[1]); break; }
        case 's': { struct AC v = va_arg(ap, struct AC); printf(" AC %s", v.c); break; }
        /* a member of the argument, without a copy of it */
        case 'G': { double v = va_arg(ap, struct DD).b; printf(" DD.b %g", v); break; }
        case 'F': { int v = va_arg(ap, struct DI).a; printf(" DI.a %d", v); break; }
        case 'I': { int v = va_arg(ap, int); printf(" int %d", v); break; }
        case 'L': { long v = va_arg(ap, long); printf(" long %ld", v); break; }
        case 'D': { double v = va_arg(ap, double); printf(" double %g", v); break; }
        case 'E': { long double v = va_arg(ap, long double); printf(" long double %Lg", v); break; }
        }
    }
    printf("\n");
}

__attribute__((noinline)) static void take(const char *kinds, ...) {
    va_list ap;
    va_start(ap, kinds);
    vtake(kinds, ap);
    va_end(ap);
}

/* A copy of the list reads the same arguments again. */
__attribute__((noinline)) static void twice(const char *kinds, ...) {
    va_list ap, again;
    va_start(ap, kinds);
    struct DD first = va_arg(ap, struct DD);
    va_copy(again, ap);
    printf("first %g %g\n", first.a, first.b);
    vtake(kinds, ap);
    vtake(kinds, again);
    va_end(again);
    va_end(ap);
}

/* Three arguments alive at once. */
static double sum(const struct DD *a, const struct ID *b, const struct DD *c) { return a->a + a->b + b->a + b->d + c->a + c->b; }
__attribute__((noinline)) static void together(int n, ...) {
    va_list ap;
    va_start(ap, n);
    double total = 0;
    for (int i = 0; i < n; i++) {
        struct DD a = va_arg(ap, struct DD);
        struct ID b = va_arg(ap, struct ID);
        struct DD c = va_arg(ap, struct DD);
        total += sum(&a, &b, &c);
        printf("together %d: %g\n", i, total);
    }
    va_end(ap);
}

/* Named structs before the ellipsis: va_start starts after their
   registers (two general, two SSE, one of each, none). */
__attribute__((noinline)) static void named_ll(struct LL n, ...) {
    va_list ap;
    va_start(ap, n);
    printf("named_ll %ld %ld:", n.a, n.b);
    vtake("IDdI", ap);
    va_end(ap);
}
__attribute__((noinline)) static void named_dd(struct DD n, ...) {
    va_list ap;
    va_start(ap, n);
    printf("named_dd %g %g:", n.a, n.b);
    vtake("IDgD", ap);
    va_end(ap);
}
__attribute__((noinline)) static void named_id(struct ID n, ...) {
    va_list ap;
    va_start(ap, n);
    printf("named_id %d %g:", n.a, n.d);
    vtake("IDeID", ap);
    va_end(ap);
}
__attribute__((noinline)) static void named_b24(struct B24 n, ...) {
    va_list ap;
    va_start(ap, n);
    printf("named_b24 %ld %ld %ld:", n.a, n.b, n.c);
    vtake("IDlI", ap);
    va_end(ap);
}
/* A named struct that no longer fits the registers is in memory whole,
   and the register it left is the next named parameter's. */
__attribute__((noinline)) static void named_late(int a, int b, int c, int d, int e, struct LL n, int f, ...) {
    va_list ap;
    va_start(ap, f);
    printf("named_late %d %d %d %d %d %ld %ld %d:", a, b, c, d, e, n.a, n.b, f);
    vtake("IcgI", ap);
    va_end(ap);
}
/* A result in memory: its address takes rdi. */
__attribute__((noinline)) static struct B24 result(int n, ...) {
    va_list ap;
    va_start(ap, n);
    struct B24 r = { 0, 0, 0 };
    for (int i = 0; i < n; i++) {
        struct LL l = va_arg(ap, struct LL);
        r.a += l.a;
        r.b += l.b;
        r.c += 1;
    }
    va_end(ap);
    return r;
}
/* Not variadic: the same rule for a struct that needs registers of one
   kind when those of the other ran out. */
__attribute__((noinline)) static void fixed(int a, int b, int c, int d, int e, int f, int g, struct ID id, struct DD dd, int h) {
    printf("fixed %d %d %d %d %d %d %d ID %d %g DD %g %g %d\n", a, b, c, d, e, f, g, id.a, id.d, dd.a, dd.b, h);
}
__attribute__((noinline)) static void fixed_sse(double a, double b, double c, double d, double e, double f, double g, double h, double i, struct ID id, struct LL ll, double j) {
    printf("fixed_sse %g %g ID %d %g LL %ld %ld %g\n", a + b + c + d + e + f + g + h, i, id.a, id.d, ll.a, ll.b, j);
}

/* Long doubles, and what is aligned to 16 in memory. (Apart from main:
   these callers are made by the stack back end, main's by the LIR's.) */
__attribute__((noinline)) static void sixteen(void) {
    struct I8 i8 = { 801 };
    struct DD dd = { 51.5, 52.5 };
    struct LD ld = { 201.25L };
    struct W w = { ((__int128)301 << 64) | 302 };
    __int128 q = ((__int128)401 << 64) | 402;
    struct A16 a16 = { 501 };
    take("EaEg", (long double)1.25, i8, (long double)2.25, dd);
    take("xIxI", ld, 1, ld, 2);
    take("IxIIx", 1, ld, 2, 3, ld);
    take("wqwq", w, q, w, q);
    take("IwIq", 1, w, 2, q);
    take("IIIIIwIq", 1, 2, 3, 4, 5, w, 6, q);
    take("IIIIIIIwIq", 1, 2, 3, 4, 5, 6, 7, w, 8, q);
    take("tIt", a16, 1, a16);
    take("IIIIIItIt", 1, 2, 3, 4, 5, 6, a16, 7, a16);
    take("IIIIIIItIt", 1, 2, 3, 4, 5, 6, 7, a16, 8, a16);
    /* (the stack back end's calls of the cases above) */
    take("IIIIIIGaI", 1, 2, 3, 4, 5, 6, dd, i8, 7);
    take("DDDDDDDDDaGE", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5, i8, dd, (long double)3.25);
}

int main(void) {
    struct I8 i8 = { 801 };
    struct I4 i4 = { 401 };
    struct II ii = { 11, 12 };
    struct LL ll = { 21, 22 };
    struct ID id = { 31, 32.5 };
    struct DI di = { 41.5, 42 };
    struct DD dd = { 51.5, 52.5 };
    struct D1 d1 = { 61.5 };
    struct F2 f2 = { 71.5f, 72.5f };
    struct F4 f4 = { 81.5f, 82.5f, 83.5f, 84.5f };
    struct FI fi = { 91.5f, 92 };
    struct C3 c3 = { 1, 2, 3 };
    struct C12 c12 = { 121, 122, 123 };
    struct CD cd = { 7, 131.5 };
    struct B24 b24 = { 101, 102, 103 };
    struct D24 d24 = { 111.5, 112.5, 113.5 };
    union U u;
    union UF uf;
    struct N n = { { 5.5f, 6.5f }, { 7, 8 } };
    struct AR ar = { { 9.5, 10.5 } };
    struct AC ac = { "fifteen letters" };
    u.l = 601;
    uf.f[0] = 1.5f; uf.f[1] = 2.5f; uf.f[2] = 3.5f; uf.f[3] = 4.5f;

    /* each alone, in registers or in memory by its class */
    take("a", i8);
    take("b", i4);
    take("c", ii);
    take("d", ll);
    take("e", id);
    take("f", di);
    take("g", dd);
    take("h", d1);
    take("i", f2);
    take("j", f4);
    take("k", fi);
    take("n", c3);
    take("o", c12);
    take("p", cd);
    take("l", b24);
    take("m", d24);
    take("uvyrs", u, uf, n, ar, ac);
    /* all in a row: the registers run out part-way */
    take("abcdefghijknoplm", i8, i4, ii, ll, id, di, dd, d1, f2, f4, fi, c3, c12, cd, b24, d24);
    take("vvvvvyrv", uf, uf, uf, uf, uf, n, ar, uf);
    take("sssss", ac, ac, ac, ac, ac);
    /* among scalars */
    take("IeDfLgIdI", 1, id, 2.5, di, 3L, dd, 4, ll, 5);
    take("lIlDmc", b24, 1, b24, 2.5, d24, ii);
    /* one general register left: two words go to memory whole, the next int takes the register */
    take("IIIIdIe", 1, 2, 3, 4, ll, 5, id);
    take("IIIIIeIf", 1, 2, 3, 4, 5, id, 6, di);
    /* one SSE register left */
    take("DDDDDDDgDh", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, dd, 8.5, d1);
    take("DDDDDDDDeIfg", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, id, 9, di, dd);
    /* the general registers ran out (an int in memory already): two doubles still come in SSE ones */
    take("IIIIIIegI", 1, 2, 3, 4, 5, 6, id, dd, 7);
    take("IIIIIIIIjhc", 1, 2, 3, 4, 5, 6, 7, 8, f4, d1, ii);
    /* and the SSE registers: two longs still come in general ones */
    take("DDDDDDDDDDedaG", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5, 10.5, id, ll, i8, dd);
    fixed(1, 2, 3, 4, 5, 6, 7, id, dd, 8);
    fixed_sse(1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, 8.5, 9.5, id, ll, 10.5);
    sixteen();
    /* members */
    take("GFGF", dd, di, dd, di);
    take("DDDDDDDGDGF", 1.5, 2.5, 3.5, 4.5, 5.5, 6.5, 7.5, dd, 8.5, dd, di);

    twice("gegI", dd, dd, id, dd, 9);
    together(3, dd, id, dd, dd, id, dd, dd, id, dd);
    named_ll(ll, 1, 2.5, ll, 3);
    named_dd(dd, 1, 2.5, dd, 3.5);
    named_id(id, 1, 2.5, id, 3, 4.5);
    named_b24(b24, 1, 2.5, b24, 3);
    named_late(1, 2, 3, 4, 5, ll, 6, 7, ii, dd, 8);
    struct B24 r = result(3, ll, ll, ll);
    printf("result %ld %ld %ld\n", r.a, r.b, r.c);
    r = result(4, ll, ll, ll, ll);
    printf("result %ld %ld %ld\n", r.a, r.b, r.c);
    return 0;
}

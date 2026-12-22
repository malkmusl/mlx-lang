// A structure's or union's value where C converts as if by assignment
// (C11 6.5.16.1; an argument 6.5.2.2, a returned value 6.8.6.4, an
// initializer 6.7.9): only a compatible structure or union gives it.
// mlx-cc checked none of it (`f(1)` for `void f(struct S)` compiled, the
// int where the callee reads a struct; compiler/cc/tests/diagnostics
// holds what is refused now). Here is what must go on compiling:
//
// - the same structure under another spelling: const, volatile, a
//   typedef (with an alignment of its own), typeof, a structure declared
//   before the prototype and defined after it, one named by its typedef
//   only, a call's result, a conditional, a comma, a statement
//   expression, a compound literal, va_arg;
// - GCC's transparent union (glibc's __SOCKADDR_ARG): a parameter of it
//   takes an argument of any member's type, the attribute after the
//   typedef's name, after the union's `}` or before its tag;
// - an initializer list with braces left out (6.7.9p20) whose
//   expression is a structure: it is the value of the member (or the
//   member's first member, and so on) that has its type. mlx-cc took
//   any structure for the whole member at hand: `struct Out o = { t, 7,
//   9 }`, t the first member of o's first member, copied t over o.in
//   (reading past t when o.in is larger) and put 7 and 9 one member
//   late.
#include <stdarg.h>
#include <stdio.h>

struct Later;
int takesLater(struct Later l);
struct Later { int a; long b; };
int takesLater(struct Later l) { return l.a + (int)l.b; }

typedef struct { int x; } Anon;
typedef const struct Later ConstLater;
typedef struct Later Aligned __attribute__((aligned(32)));
int anon(Anon a) { return a.x; }
struct Later make(int a) { struct Later l = { a, a * 2 }; return l; }
struct Later pick(int first, struct Later a, ConstLater b) { return first ? a : b; }
Anon same(Anon a) { return a; }

int sum(int n, ...)
{
    va_list ap;
    va_start(ap, n);
    struct Later l = va_arg(ap, struct Later);
    Anon a;
    a = va_arg(ap, Anon);
    va_end(ap);
    return l.a + a.x + n;
}

typedef union { int *ip; const char *cp; void *vp; } Arg __attribute__((__transparent_union__));
union Tagged { long *lp; char *cp; } __attribute__((transparent_union));
union __attribute__((transparent_union)) Leading { short *sp; Anon *ap; };
int viaTransparent(Arg a) { return a.vp != 0; }
int viaTagged(union Tagged t) { return *t.lp == 7; }
int viaLeading(union Leading l) { return l.ap->x; }

struct T { int a; };
struct Wide { long p, q, r; };
struct In { struct T t; int z; };
struct Out { struct In in; int y; };
struct Deep { struct Out out; struct Wide w; int tail; };
union U { struct T s; int i; };
union V { union U u; long l; };
struct HasUnion { union U u; int after; };
struct O { struct T s; int b; };
struct O go = { 1, 2 };
struct Out gout = { 3, 4, 5 };
union U gu = { { 6 } };

int main(void)
{
    struct Later l = { 1, 2 };
    const struct Later cl = { 3, 4 };
    ConstLater cl2 = l;
    Aligned al = l;
    volatile struct Later vl = l;
    struct Later copy = cl;
    copy = cl2;
    copy = al;
    copy = vl;
    Anon a = { 5 }, b;
    b = a;
    b = same(b);
    int x = 1;
    long seven = 7;
    struct Later arr[2] = { l, cl };
    struct Later chosen = x ? l : cl;
    struct Later viaComma = (x++, l);
    struct Later stmt = ({ struct Later t = l; t.a += 10; t; });
    struct Later lit = (struct Later){ 8, 9 };
    __typeof__(l) typed = l;
    struct Later picked;
    picked = pick(0, l, cl);
    printf("%d %d %d %d %d\n", takesLater(l), takesLater(cl), takesLater(cl2), takesLater(al), takesLater(vl));
    printf("%d %d %d %d\n", takesLater(make(4)), takesLater(arr[1]), takesLater(chosen), takesLater(viaComma));
    printf("%d %d %d %d %d\n", takesLater(stmt), takesLater(lit), takesLater(typed), takesLater(picked), takesLater(copy));
    printf("%d %d %d\n", anon(a), anon(b), sum(1, l, a));

    Arg whole = { .ip = &x };
    union Tagged tagged = { &seven };
    printf("%d %d %d %d %d\n", viaTransparent(&x), viaTransparent("s"), viaTransparent(0), viaTransparent((void *)0), viaTransparent(whole));
    printf("%d %d %d\n", viaTagged(&seven), viaTagged(tagged), viaLeading(&a));

    struct T tv = { 5 };
    struct In iv = { { 11 }, 12 };
    struct Wide wv = { 100, 200, 300 };
    union U uv = { tv };
    struct Out o = { tv, 7, 9 };
    struct Out o2 = { iv, 13 };
    struct Out o3 = { { tv, 14 }, 15 };
    struct Deep d = { tv, 1, 2, wv, 3 };
    struct Deep d2 = { iv, 2, wv, 4 };
    struct Deep d3 = { o, wv, 5 };
    struct Out outs[2] = { tv, 1, 2, iv, 3 };
    union V v = { uv };
    union V v2 = { tv };
    struct HasUnion h = { tv, 8 };
    struct HasUnion h2 = { uv, 9 };
    struct Out compound = (struct Out){ tv, 21, 22 };
    static struct Out fixed = { 31, 32, 33 };
    printf("%d %d %d\n", o.in.t.a, o.in.z, o.y);
    printf("%d %d %d\n", o2.in.t.a, o2.in.z, o2.y);
    printf("%d %d %d\n", o3.in.t.a, o3.in.z, o3.y);
    printf("%d %d %d %ld %ld %ld %d\n", d.out.in.t.a, d.out.in.z, d.out.y, d.w.p, d.w.q, d.w.r, d.tail);
    printf("%d %d %d %ld %ld %ld %d\n", d2.out.in.t.a, d2.out.in.z, d2.out.y, d2.w.p, d2.w.q, d2.w.r, d2.tail);
    printf("%d %d %d %ld %ld %ld %d\n", d3.out.in.t.a, d3.out.in.z, d3.out.y, d3.w.p, d3.w.q, d3.w.r, d3.tail);
    printf("%d %d %d %d %d %d\n", outs[0].in.t.a, outs[0].in.z, outs[0].y, outs[1].in.t.a, outs[1].in.z, outs[1].y);
    printf("%d %d %d %d %d %d\n", v.u.s.a, v2.u.s.a, h.u.s.a, h.after, h2.u.s.a, h2.after);
    printf("%d %d %d %d %d %d\n", compound.in.t.a, compound.in.z, compound.y, fixed.in.t.a, fixed.in.z, fixed.y);
    printf("%d %d %d %d %d\n", go.s.a, go.b, gout.in.t.a, gout.y, gu.s.a);
    return 0;
}

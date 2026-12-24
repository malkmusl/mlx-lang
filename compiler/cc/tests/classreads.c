/* The same bytes read twice with no store or call between, once as a
   floating value and once as a word of a struct or as an integer member
   of a union: two values, each in the registers of its own class. Load
   forwarding (compiler/selfhost/ir/optimize.mlx forwardLoads) made one
   value of them when width and signedness agreed, as a double's and an
   unsigned word's do: a struct passed by value after one of its doubles
   was read went out with that word in an xmm register, and a double read
   after the struct was copied in a general one, so the callee saw a
   shifted struct or a register nobody had set. */
#include <stdio.h>
#include <string.h>

struct Matrix { double a, b, c; };                                       /* MEMORY */
struct Number { union { double d; unsigned long bits; } u; long tag; };  /* INTEGER, INTEGER */
struct Point { double x, y; };                                           /* SSE, SSE */
struct Mixed { double seconds; int count; };                             /* SSE, INTEGER */
struct Pixel { float r, g; };                                            /* SSE: two floats in one eightbyte */
struct Single { float f; };                                              /* SSE */
union Word { double d; unsigned long u; };
union Half { float f; unsigned int u; };

#define NOINLINE __attribute__((noinline))
NOINLINE void fillMatrix(struct Matrix *m) { m->a = 1.5; m->b = 2.5; m->c = 3.5; }
NOINLINE void fillNumber(struct Number *n) { n->u.d = 4.5; n->tag = 7; }
NOINLINE void fillPoint(struct Point *p) { p->x = 5.5; p->y = 6.5; }
NOINLINE void fillMixed(struct Mixed *m) { m->seconds = 8.5; m->count = 9; }
NOINLINE void fillPixel(struct Pixel *p) { p->r = 0.25f; p->g = 0.75f; }
NOINLINE void fillSingle(struct Single *s) { s->f = 10.5f; }

NOINLINE void takeMatrix(struct Matrix m) { printf("matrix %g %g %g\n", m.a, m.b, m.c); }
NOINLINE void takeMatrixAnd(struct Matrix m, double first) { printf("matrix %g %g %g and %g\n", m.a, m.b, m.c, first); }
NOINLINE void takeNumber(struct Number n, double d) { printf("number %g tag %ld and %g\n", n.u.d, n.tag, d); }
NOINLINE void takePoint(struct Point p, double x) { printf("point %g %g and %g\n", p.x, p.y, x); }
NOINLINE void takeLatePoint(double a, double b, double c, double d, double e, double f, double g, struct Point p, double x) {
    printf("late point %g %g and %g (after %g %g %g %g %g %g %g)\n", p.x, p.y, x, a, b, c, d, e, f, g);
}
NOINLINE void takeMixed(struct Mixed m, double seconds, int count) { printf("mixed %g %d and %g %d\n", m.seconds, m.count, seconds, count); }
NOINLINE void takePixel(struct Pixel p, float r, float g) { printf("pixel %g %g and %g %g\n", p.r, p.g, r, g); }
NOINLINE void takeSingle(struct Single s, float f) { printf("single %g and %g\n", s.f, f); }
NOINLINE void takeDouble(const char *what, double d) { printf("%s %g\n", what, d); }
NOINLINE void takeBoth(const char *what, unsigned long u, double d) { printf("%s %lx %g\n", what, u, d); }
NOINLINE void takeHalves(const char *what, unsigned int u, float f) { printf("%s %x %g\n", what, u, f); }
NOINLINE void keep(const void *p) { (void)p; }

/* A member read, then the struct passed by value. */
NOINLINE void memberThenStruct(void) {
    struct Matrix m; struct Number n; struct Point p; struct Mixed x; struct Pixel c; struct Single s; double first;
    fillMatrix(&m); first = m.a; takeMatrix(m); takeDouble("double", first);
    fillMatrix(&m); takeMatrixAnd(m, m.a);
    fillNumber(&n); takeNumber(n, n.u.d);
    fillPoint(&p); takePoint(p, p.x);
    fillPoint(&p); takeLatePoint(1, 2, 3, 4, 5, 6, 7, p, p.x);
    fillMixed(&x); takeMixed(x, x.seconds, x.count);
    fillPixel(&c); takePixel(c, c.r, c.g);
    fillSingle(&s); takeSingle(s, s.f);
}

/* The struct copied, then a member of the source read. */
NOINLINE void copyThenMember(void) {
    struct Matrix big, copy; struct Point p, q; struct Single s, t;
    fillMatrix(&big); copy = big; takeDouble("big.b is", big.b); keep(&copy);
    fillMatrix(&big); copy = big; printf("big.a %g copy.c %g\n", big.a, copy.c);
    fillPoint(&p); q = p; takeDouble("p.y is", p.y); keep(&q);
    fillSingle(&s); t = s; takeDouble("s.f is", s.f); keep(&t);
}

/* Through a pointer, as an inlined member function reads its object. */
NOINLINE void throughPointer(const struct Matrix *t, const struct Number *n, const struct Mixed *m) {
    if (t->b > 1) takeMatrixAnd(*t, t->c);
    if (n->u.d > 1) takeNumber(*n, n->u.d);
    if (m->seconds > 1 && m->count > 1) takeMixed(*m, m->seconds, m->count);
}

/* An element at an index known only when it runs: an address that is
   no place of the frame and no constant step from one. */
NOINLINE void element(const struct Matrix *all, const union Word *words, const union Half *halves, long i) {
    const union Word *w = words + i;
    const union Half *h = halves + i;
    double b = all[i].b;
    takeMatrixAnd(all[i], b);
    unsigned long u = w->u;
    takeBoth("word", u, w->d);
    double d = w[1].d;
    takeBoth("next word", w[1].u, d);
    unsigned int half = h->u;
    takeHalves("half", half, h->f);
    float f = h[1].f;
    takeHalves("next half", h[1].u, f);
}

/* A union's members one after the other, in arithmetic, a comparison
   and a return. */
NOINLINE double wordSum(const union Word *w) { unsigned long u = w->u; double d = w->d; return d * 2 + (double)(u >> 62); }
NOINLINE unsigned long wordBits(const union Word *w) { double d = w->d; unsigned long u = w->u; return d < 0 ? u >> 52 : ~u; }
NOINLINE float halfSum(const union Half *h) { unsigned int u = h->u; float f = h->f; return f * 2 + (float)(u >> 30); }
NOINLINE unsigned int halfBits(const union Half *h) { float f = h->f; unsigned int u = h->u; return f < 0 ? u >> 23 : ~u; }
NOINLINE double member(const union Word *w) { if (w->u != 0) return w->d; return 0; }
NOINLINE unsigned long bits(const union Word *w) { if (w->d != 0) return w->u; return 0; }
NOINLINE struct Matrix returned(const struct Matrix *m) { if (m->b > 2) return *m; return (struct Matrix){ 0, 0, 0 }; }

/* The bytes copied out (bit_cast's shape) beside the value itself. */
NOINLINE void copiedBits(const double *d, const float *f) {
    unsigned long word; unsigned int half;
    memcpy(&word, d, sizeof word);
    takeBoth("bits", word, *d);
    memcpy(&half, f, sizeof half);
    takeHalves("half bits", half, *f);
}

/* In the blocks after the read: what a block knows of the one before. */
NOINLINE void afterTest(const struct Matrix *m, const union Word *w, int on) {
    double a = m->a;
    unsigned long u = w->u;
    if (on) { takeMatrixAnd(*m, a); takeBoth("on", u, w->d); }
    else { takeDouble("off", a); takeBoth("off", w->u, w->d); }
}

int main(void) {
    struct Matrix m; struct Number n; struct Mixed x; union Word w; union Half h;
    struct Matrix all[2] = { { 1, 2, 3 }, { 4, 5, 6 } };
    union Word words[3]; union Half halves[3]; double d = -2.0; float f = -1.0f;
    words[0].d = 1.0; words[1].d = -2.0; words[2].d = 4.0;
    halves[0].f = 1.0f; halves[1].f = -1.0f; halves[2].f = 4.0f;
    memberThenStruct();
    copyThenMember();
    fillMatrix(&m); fillNumber(&n); fillMixed(&x);
    throughPointer(&m, &n, &x);
    element(all, words, halves, 1);
    w.d = -2.0; h.f = -1.0f;
    printf("word %g %lx %g %lx\n", wordSum(&w), wordBits(&w), member(&w), bits(&w));
    printf("half %g %x\n", halfSum(&h), halfBits(&h));
    struct Matrix r = returned(&m);
    printf("returned %g %g %g\n", r.a, r.b, r.c);
    copiedBits(&d, &f);
    afterTest(&m, &w, 1); afterTest(&m, &w, 0);
    return 0;
}

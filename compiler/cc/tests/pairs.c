// Structs of two floats, two integers or two doubles, given and returned
// in registers and changed in place: the fast back end keeps both halves
// in one register (rows of eight bytes), merges the stores of fields and
// divides by powers of two with their reciprocals.
#include <stdio.h>
#include <string.h>

typedef struct { float x, y; } P;
typedef struct { float x, y, w, h; } R;
typedef struct { int x, y; } I;
typedef struct { double x, y; } D;
typedef struct { short a, b, c, d; } S;
typedef struct { unsigned char r, g, b, a; } C;
typedef struct { int kind; unsigned char on, off; short left; } M;

#define N __attribute__((noinline))

N P add(P a, P b) { P r = { a.x + b.x, a.y + b.y }; return r; }
N P less(P a, P b) { P r = { a.x - b.y, a.y - b.x }; return r; }
N P halves(P a) { P r = { a.x / 2, a.y / 2 }; return r; }
N P thirds(P a) { P r = { a.x / 3, a.y / 3 }; return r; }
N P mixed(P a, P b) { P r = { a.x + b.x, a.y - b.y }; return r; }
N float dot(P a, P b) { return a.x * b.x + a.y * b.y; }
N int same(P a, P b) { return a.x == b.x && a.y == b.y; }
N P center(const R* r) { P c = { r->x + r->w / 2, r->y + r->h / 2 }; return c; }
N R moved(const R* r, P by) { R m = { r->x + by.x, r->y + by.y, r->w, r->h }; return m; }
N void move(R* r, P by) { r->x += by.x; r->y += by.y; }
N void grow(R* r, float by) { r->x -= by; r->y -= by; r->w += 2 * by; r->h += 2 * by; }
N void scale(R* r, float sx, float sy) { r->x *= sx; r->y *= sy; r->w *= sx; r->h *= sy; }
// Each reads what the one before it wrote.
N void chained(float* p, float by) { p[0] = p[1] + by; p[1] = p[0] + by; }
// The two may be the same memory, a field apart.
N void copied(float* to, const float* from) { to[0] = from[0]; to[1] = from[1]; }
N void added(float* to, const float* from) { to[0] += from[0]; to[1] += from[1]; }
N I addI(I a, I b) { I r = { a.x + b.x, a.y + b.y }; return r; }
N I subI(I a, I b) { I r = { a.x - b.x, a.y - b.y }; return r; }
N I mulI(I a, I b) { I r = { a.x * b.x, a.y * b.y }; return r; }
N I both(I a, int by) { I r = { a.x + by, a.y + by }; return r; }
N void moveI(I* a, I by) { a->x += by.x; a->y += by.y; }
N P toFloat(I a) { P r = { a.x, a.y }; return r; }
N I toInt(P a) { I r = { (int)a.x, (int)a.y }; return r; }
N P unsignedToFloat(unsigned a, unsigned b) { P r = { a, b }; return r; }
N P longToFloat(long a, long b) { P r = { a, b }; return r; }
N D wide(P a) { D r = { a.x, a.y }; return r; }
N P narrow(D a) { P r = { a.x, a.y }; return r; }
N D wideI(I a) { D r = { a.x, a.y }; return r; }
N P quotient(P a, P b) { P r = { a.x / b.x, a.y / b.y }; return r; }
N S addS(S a, S b) { S r = { a.a + b.a, a.b + b.b, a.c + b.c, a.d + b.d }; return r; }
N C fade(C c, unsigned char by) { C r = { c.r - by, c.g - by, c.b - by, c.a }; return r; }
N void cleared(M* m) { m->kind = 0; m->on = 1; m->off = 0; m->left = -2; }
N void small(C* c) { c->r = 1; c->g = 2; c->b = 3; c->a = 255; }
N void word(unsigned char* p, unsigned v) { p[0] = v; p[1] = v >> 8; p[2] = v >> 16; p[3] = v >> 24; }
N void swapped(unsigned char* p, unsigned v) { p[3] = v; p[2] = v >> 8; p[1] = v >> 16; p[0] = v >> 24; }
N void fields(S* to, const S* from) { to->a = from->a; to->b = from->b; to->c = from->c; to->d = from->d; }
N float total(const R* r, int count, P by) {
    float sum = 0;
    P at = { 0, 0 };
    for (int i = 0; i < count; i++) {
        at.x += r[i].x * by.x;
        at.y += r[i].y * by.y;
        sum += at.x - at.y;
    }
    return sum + at.x;
}

static void p(const char* name, P v) { printf("%s %a %a\n", name, v.x, v.y); }
static void r(const char* name, R v) { printf("%s %g %g %g %g\n", name, v.x, v.y, v.w, v.h); }
static void i(const char* name, I v) { printf("%s %d %d\n", name, v.x, v.y); }

int main(void) {
    P a = { 1.5f, -2.25f }, b = { 0.1f, 1e30f };
    p("add", add(a, b)); p("less", less(a, b)); p("halves", halves(a)); p("halves", halves(b)); p("thirds", thirds(a));
    P tiny = { 1e-45f, 3e-45f };
    p("halves", halves(tiny)); p("mixed", mixed(a, b)); p("quotient", quotient(a, b));
    printf("dot %a same %d %d\n", dot(a, a), same(a, a), same(a, b));
    P nan = { 0.0f / (a.x - a.x), 1 }, zero = { 0.0f, 1 }, minus = { -0.0f, 1 };
    printf("same %d %d\n", same(nan, nan), same(zero, minus));
    R box = { 1, 2, 30, 41 };
    p("center", center(&box)); r("moved", moved(&box, a));
    move(&box, a); r("move", box); grow(&box, 0.5f); r("grow", box); scale(&box, 2, -3); r("scale", box);
    float list[5] = { 1, 2, 3, 4, 5 };
    chained(list, 10); printf("chained %g %g %g\n", list[0], list[1], list[2]);
    copied(list + 1, list); printf("copied %g %g %g\n", list[0], list[1], list[2]);
    copied(list, list + 1); printf("copied %g %g %g\n", list[0], list[1], list[2]);
    added(list + 1, list); printf("added %g %g %g\n", list[0], list[1], list[2]);
    added(list, list + 1); printf("added %g %g %g\n", list[0], list[1], list[2]);
    I c = { 2147483647, -5 }, d = { 7, -9 };
    I e = { 2147483000, 100 };
    i("addI", addI(e, d)); i("subI", subI(c, d)); i("mulI", mulI(d, d)); i("both", both(d, 3));
    moveI(&d, e); i("moveI", d);
    p("toFloat", toFloat(c)); i("toInt", toInt(a)); p("unsigned", unsignedToFloat(4000000000u, 1)); p("long", longToFloat(1L << 40, -(1L << 33)));
    D f = wide(b); printf("wide %a %a\n", f.x, f.y); p("narrow", narrow(f));
    f = wideI(c); printf("wideI %a %a\n", f.x, f.y);
    S s = { 1, -2, 32767, 4 }, t = { 5, 6, 0, -8 };
    s = addS(s, t); printf("addS %d %d %d %d\n", s.a, s.b, s.c, s.d);
    fields(&t, &s); printf("fields %d %d %d %d\n", t.a, t.b, t.c, t.d);
    C g = { 10, 20, 30, 40 };
    g = fade(g, 15); printf("fade %d %d %d %d\n", g.r, g.g, g.b, g.a);
    small(&g); printf("small %d %d %d %d\n", g.r, g.g, g.b, g.a);
    M m; memset(&m, 0x55, sizeof m); cleared(&m); printf("cleared %d %d %d %d\n", m.kind, m.on, m.off, m.left);
    unsigned char bytes[4];
    word(bytes, 0x01020384); printf("word %x %x %x %x\n", bytes[0], bytes[1], bytes[2], bytes[3]);
    swapped(bytes, 0x01020384); printf("swapped %x %x %x %x\n", bytes[0], bytes[1], bytes[2], bytes[3]);
    R rs[3] = { { 1, 2, 3, 4 }, { 5, 6, 7, 8 }, { 9, 10, 11, 12 } };
    printf("total %a\n", total(rs, 3, a));
    return 0;
}

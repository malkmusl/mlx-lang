// Two floats that travel as one word: made, taken apart, returned, passed
// on and stored; and words that only look like it.
#include <stdio.h>
#include <string.h>
#define APART __attribute__((noinline))
typedef unsigned int u32;
typedef unsigned long u64;
struct P { float x, y; };
struct R { float x, y, w, h; };
struct D { double a; struct P p; };

static u32 bits(float f) { u32 u; memcpy(&u, &f, 4); return u; }
static float real(u32 u) { float f; memcpy(&f, &u, 4); return f; }
static u64 word(struct P p) { u64 u; memcpy(&u, &p, 8); return u; }
static struct P point(u64 u) { struct P p; memcpy(&p, &u, 8); return p; }

APART struct P make(float a, float b) { struct P p = {a, b}; return p; }
APART struct P exchanged(float a, float b) { struct P p = {b, a}; return p; }
APART struct P twice(float a) { struct P p = {a, a}; return p; }
APART struct P sum(struct P a, struct P b) { struct P r = {a.x + b.x, a.y + b.y}; return r; }
APART struct P crossed(struct P a, struct P b) { struct P r = {a.y - b.x, a.x * b.y}; return r; }
APART struct P turned(struct P a) { struct P r = {a.y, a.x}; return r; }
APART float below(struct P p) { return p.x; }
APART float above(struct P p) { return p.y; }
APART float area(struct P p) { return p.x * p.y; }
APART struct R moved(struct R r, struct P by) { r.x += by.x; r.y += by.y; return r; }
APART struct R joined(struct R a, struct R b) {
    struct R r = {a.x < b.x ? a.x : b.x, a.y < b.y ? a.y : b.y, a.w > b.w ? a.w : b.w, a.h > b.h ? a.h : b.h};
    return r;
}
// The low one is wanted again behind the pair.
APART float kept(struct P *out, float a, float b) { struct P p = {a * b, b}; *out = p; return p.x + a; }
APART u64 stored(u64 *out, float a, float b, long i) { struct P p = {a, b}; out[i] = word(p); return i; }
// The word itself is read as well.
APART u64 both(struct P *out, float a, float b) { struct P p = {a, b}; *out = p; return word(p) + 1; }
// The bits of the halves as numbers.
APART u32 bitsAbove(struct P p) { return bits(p.y); }
APART u32 bitsBelow(struct P p) { return bits(p.x); }
APART void put(u32 *out, struct P p) { out[0] = bits(p.y); out[1] = bits(p.x); }
// A word whose lower half has more than the float in it.
APART struct P mixed(u64 low, float b) { return point(low | ((u64)bits(b) << 32)); }
APART struct P overlaid(double low, float b) { u64 u; memcpy(&u, &low, 8); return point(u | ((u64)bits(b) << 32)); }
APART struct P added(double low, float b) { u64 u; memcpy(&u, &low, 8); return point(u + ((u64)bits(b) << 32)); }
// Shifts that are not by the half.
APART float shifted(double d) { u64 u; memcpy(&u, &d, 8); return real((u32)(u >> 31)); }
APART float signedHalf(double d) { long u; memcpy(&u, &d, 8); return real((u32)(u >> 32)); }
APART struct P further(float a, float b) { return point((u64)bits(a) | ((u64)bits(b) << 33)); }
APART float ofNumber(u64 u) { return real((u32)(u >> 32)); }
// Through a call and a loop.
APART struct P called(float a, float b) { struct P p = make(b, a); struct P q = sum(p, p); return exchanged(q.x, p.y); }
APART struct P walk(const struct P *p, int n) {
    struct P s = {0, 0};
    for (int i = 0; i < n; i++) s = sum(s, p[i]);
    return s;
}
APART void copied(struct P *out, const struct P *p, int n) {
    for (int i = 0; i < n; i++) { struct P q = {p[i].y + 1, p[i].x}; out[i] = q; }
}
APART struct D wide(double a, struct P p) { struct D d = {a + p.y, {p.y, a}}; return d; }

static void show(const char *name, struct P p) { printf("%s %08x %08x\n", name, bits(p.x), bits(p.y)); }

int main(void) {
    struct P a = {1.5f, -2.25f}, b = {-0.0f, 1e20f};
    float quiet = real(0x7fc12345), small = real(0x80000001);
    show("make", make(quiet, small));
    show("exchanged", exchanged(quiet, small));
    show("twice", twice(small));
    show("sum", sum(a, b));
    show("crossed", crossed(a, b));
    show("turned", turned(b));
    printf("%g %g %g\n", below(a), above(a), area(a));
    struct R r = {1, 2, 3, 4}, q = {0.5f, 7, 9, -1};
    r = moved(r, a);
    show("moved", (struct P){r.x, r.y}); show("moved", (struct P){r.w, r.h});
    r = joined(r, q);
    show("joined", (struct P){r.x, r.y}); show("joined", (struct P){r.w, r.h});
    struct P out[3];
    printf("%g ", kept(&out[0], 3, 5)); show("kept", out[0]);
    u64 words[3] = {1, 2, 3};
    printf("%lu %lx %lx %lx\n", stored(words, 2, small, 1), words[0], words[1], words[2]);
    printf("%lx ", both(&out[1], 2, 3)); show("both", out[1]);
    printf("%x %x ", bitsAbove(b), bitsBelow(b));
    u32 two[2]; put(two, a); printf("%x %x\n", two[0], two[1]);
    show("mixed", mixed(0x1234567812345678ul, 1)); show("mixed", mixed(7, 1));
    show("overlaid", overlaid(3.1, 1)); show("added", added(3.1, 1));
    printf("%x %x ", bits(shifted(3.1)), bits(signedHalf(-3.1)));
    show("further", further(1, 2)); printf("%x\n", bits(ofNumber(0xc0400000ffffffff)));
    show("called", called(1, 2));
    struct P many[5] = {{1, 2}, {3, 4}, {5, 6}, {7, 8}, {-9, 0.5f}};
    show("walk", walk(many, 5));
    copied(out, many, 3); show("copied", out[0]); show("copied", out[1]); show("copied", out[2]);
    struct D d = wide(2.5, a); printf("%g ", d.a); show("wide", d.p);
    return 0;
}

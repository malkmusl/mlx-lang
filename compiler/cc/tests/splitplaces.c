// Small structures kept in slots, one per member, instead of in the frame (split.mlx), in C: zeroed and partly written objects, compound literals, structures passed and returned in registers of both classes, unions read as another member, a place kept across setjmp, and what stays in memory (an address handed out, a volatile object).
#include <stdio.h>
#include <string.h>
#include <stdint.h>
#include <setjmp.h>
#define NOINLINE __attribute__((noinline))

NOINLINE void dirty(unsigned char fill) { volatile unsigned char b[2048]; for (int i = 0; i < 2048; i++) b[i] = (unsigned char)(fill + i * 13); }

typedef struct { int x, y; } Point;
typedef struct { Point origin; Point size; } Rect;
typedef struct { double re, im; } Complex;
typedef struct { float u, v; long tag; } Tagged;
typedef struct { char name[6]; unsigned short id; unsigned flags; } Record;

static inline Point add(Point a, Point b) { Point r = { a.x + b.x, a.y + b.y }; return r; }
static inline Rect grow(Rect r, int by) { r.origin.x -= by; r.origin.y -= by; r.size.x += 2 * by; r.size.y += 2 * by; return r; }
NOINLINE Rect far_grow(Rect r, int by) { return grow(r, by); }
// must act: points and rectangles through inlined calls, in a loop.
NOINLINE long k_points(int n) { long total = 0; Rect bounds = { { 0, 0 }, { 1, 1 } }; for (int i = 0; i < n; i++) { Point p = add((Point){ i, -i }, (Point){ 3, i * 2 }); Rect r = grow((Rect){ p, { i, i + 1 } }, i & 3); if (r.origin.x < bounds.origin.x) bounds.origin = r.origin; if (r.size.y > bounds.size.y) bounds.size = r.size; total += r.origin.x + r.origin.y * 3 + r.size.x * 5 + r.size.y * 7; } return total + bounds.origin.x + bounds.origin.y + bounds.size.x + bounds.size.y; }

// both classes of register, there and back.
NOINLINE Complex mul(Complex a, Complex b) { Complex r = { a.re * b.re - a.im * b.im, a.re * b.im + a.im * b.re }; return r; }
NOINLINE Tagged retag(Tagged t) { Tagged r = t; r.tag = t.tag * 2 + 1; r.u = t.v; r.v = t.u; return r; }

// zeroed, then partly written; the rest reads 0.
NOINLINE long zeroed(int x) { Record r = { 0 }; r.id = (unsigned short)x; r.name[1] = 'a'; Record s = r; Rect q = { .size = { x, 2 } }; Rect z = q; return s.id + s.name[0] + s.name[1] + s.name[5] + s.flags + z.origin.x + z.origin.y + z.size.x + z.size.y; }

// a union's bytes read as another member.
typedef union { float f; uint32_t u; unsigned char b[4]; struct { unsigned short lo, hi; } h; } Word;
NOINLINE uint32_t word_puns(uint32_t x) { Word w; w.u = x; Word v = w; v.b[1] ^= 0xff; v.h.hi += 1; Word t = v; float f = t.f; uint32_t back; memcpy(&back, &f, 4); return back ^ t.h.lo; }

// kept across setjmp (the function is the stack machine's).
static jmp_buf env;
NOINLINE void leave(int x) { if (x & 1) longjmp(env, 1); }
NOINLINE long across_setjmp(int x) { Rect r = { { x, x + 1 }, { x + 2, x + 3 } }; Rect copy = r; if (setjmp(env) == 0) { leave(x); return copy.origin.x + 1000; } return copy.origin.x + copy.origin.y + copy.size.x + copy.size.y; }

// must NOT act: the address is handed to another function.
NOINLINE void fill(Point *p, int v) { p->x = v; p->y = v * 2; }
NOINLINE int handed_out(int x) { Point p = { 1, 2 }; fill(&p, x); Point q = p; fill(&p, x + 1); return q.x + q.y + p.x + p.y; }

// must NOT act: a volatile object.
NOINLINE int volatile_object(int x) { volatile Point p = { x, 0 }; p.y = p.x + 1; p.x = p.y + p.y; return p.x + p.y; }

int main(void) {
    dirty(0xa5); printf("points %ld\n", k_points(40));
    Complex c = mul((Complex){ 1.5, -2.0 }, (Complex){ 0.25, 4.0 }); printf("complex %.4f %.4f\n", c.re, c.im);
    Tagged t = retag((Tagged){ 1.25f, -0.0f, 20 }); printf("tagged %.2f %.2f %ld\n", (double)t.u, (double)t.v, t.tag);
    Rect g = far_grow((Rect){ { 5, 6 }, { 7, 8 } }, 2); printf("grow %d %d %d %d\n", g.origin.x, g.origin.y, g.size.x, g.size.y);
    dirty(0xff); printf("zeroed %ld\n", zeroed(77));
    printf("word %08x %08x\n", word_puns(0x3f800000u), word_puns(0xdeadbeefu));
    printf("setjmp %ld %ld\n", across_setjmp(4), across_setjmp(5));
    printf("handed %d\n", handed_out(9));
    printf("volatile %d\n", volatile_object(3));
    return 0;
}

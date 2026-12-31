// A struct of four fields filled in one of several arms and stored
// afterwards: one value of 128 bits with fx, whatever each arm does.
#include <stdio.h>
#include <string.h>

struct Rect { float l, t, r, b; };
struct Box { int l, t, r, b; };
#define NOINLINE __attribute__((noinline))

NOINLINE void clip(Rect *to, const Rect &a, const Rect &b, int how) {
    Rect r;
    if (how == 0) r = { a.l + b.l, a.t + b.t, a.r + b.r, a.b + b.b };
    else if (how == 1) r = b;
    else if (how == 2) r = { a.b, a.l * b.t, b.r - a.t, 0 };
    else r = { 0, 0, 1, 1 };
    *to = r;
}
NOINLINE float clipRead(Rect *to, const Rect &a, const Rect &b, bool sum) {
    // One field is read again: it is not the store's alone.
    Rect r = sum ? Rect { a.l + b.l, a.t + b.t, a.r + b.r, a.b + b.b } : a;
    *to = r;
    return r.r;
}
NOINLINE void over(Rect *to, const Rect *a, bool swap) {
    // The target may be the source.
    Rect r = *a;
    if (swap) r = { a->r, a->b, a->l, a->t };
    to->l = r.l;
    to->t = r.t;
    to->r = r.r;
    to->b = r.b;
}
NOINLINE void boxes(Box *to, const Box &a, const Box &b, int how) {
    Box r = a;
    if (how & 1) r = { a.l - b.l, a.t - b.t, a.r - b.r, a.b - b.b };
    else if (how & 2) r = { a.b, 7, b.l, a.l * b.r };
    *to = r;
}
NOINLINE void turns(Rect *to, const Rect &a, int count) {
    Rect r = { 1, 2, 3, 4 };
    for (int i = 0; i < count; i++) {
        *to = r;
        if (i & 1) r = a;
        else { r.l = r.t; r.t = r.l + a.l; r.b = r.r - 1; }
    }
}
struct Matrix {
    float m[9];
    int kind;
    NOINLINE Matrix &concat(const Matrix &a, const Matrix &b) {
        Matrix t;
        if ((a.kind | b.kind) & 8) {
            for (int y = 0; y < 3; y++) for (int x = 0; x < 3; x++) t.m[y * 3 + x] = a.m[y * 3] * b.m[x] + a.m[y * 3 + 1] * b.m[3 + x] + a.m[y * 3 + 2] * b.m[6 + x];
            t.kind = 128;
        } else {
            t.m[0] = (float)((double)a.m[0] * b.m[0] + (double)a.m[1] * b.m[3]);
            t.m[1] = (float)((double)a.m[0] * b.m[1] + (double)a.m[1] * b.m[4]);
            t.m[2] = (float)((double)a.m[0] * b.m[2] + (double)a.m[1] * b.m[5]) + a.m[2];
            t.m[3] = (float)((double)a.m[3] * b.m[0] + (double)a.m[4] * b.m[3]);
            t.m[4] = (float)((double)a.m[3] * b.m[1] + (double)a.m[4] * b.m[4]);
            t.m[5] = (float)((double)a.m[3] * b.m[2] + (double)a.m[4] * b.m[5]) + a.m[5];
            t.m[6] = t.m[7] = 0;
            t.m[8] = 1;
            t.kind = 192;
        }
        *this = t;
        return *this;
    }
};
static void show(const char *name, const Rect &r) { printf("%s %g %g %g %g\n", name, r.l, r.t, r.r, r.b); }
int main() {
    Rect a = { 1, 2, 30, 40 }, b = { 0.5f, -3, 25, 50 }, r = {};
    for (int how = 0; how < 4; how++) { clip(&r, a, b, how); show("clip", r); }
    clip(&a, a, b, 2);
    show("clip into itself", a);
    float read = clipRead(&r, a, b, true);
    printf("%g ", read);
    show("read", r);
    read = clipRead(&r, a, b, false);
    printf("%g ", read);
    show("read", r);
    over(&a, &a, true);
    show("over", a);
    Rect two[2] = { { 1, 2, 3, 4 }, { 5, 6, 7, 8 } };
    over((Rect *)((char *)two + 4), two, true);
    show("over", two[0]);
    show("over", two[1]);
    Box c = { 10, 20, 300, 400 }, d = { 1, 2, 3, 4 }, e;
    for (int how = 0; how < 3; how++) { boxes(&e, c, d, how); printf("box %d %d %d %d\n", e.l, e.t, e.r, e.b); }
    for (int count = 1; count < 6; count++) { turns(&r, b, count); show("turns", r); }
    Matrix m = { { 2, 0, 5, 0, 3, 7, 0, 0, 1 }, 3 }, n = { { 0.5f, 1, -5, 1.5f, 3, 9, 0, 0, 1 }, 7 }, o = { { 1, 2, 3, 4, 5, 6, 7, 8, 9 }, 8 }, p;
    p.concat(m, n);
    for (float x : p.m) printf("%g ", x);
    printf("%d\n", p.kind);
    m.concat(m, o);
    for (float x : m.m) printf("%g ", x);
    printf("%d\n", m.kind);
    return 0;
}

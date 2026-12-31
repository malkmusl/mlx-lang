// Classes copied and assigned as their bytes: with constructors, nested,
// with holes, bit fields, const and volatile members, references, bases,
// arrays, unions, members with an operator of their own; into themselves,
// over a part of themselves, from 4 to 800 bytes.
#include <cstdio>
#include <cstring>

#define NOINLINE __attribute__((noinline))

struct Point { float x, y; Point() : x(0), y(0) {} Point(float a, float b) : x(a), y(b) {} };
struct Size { float w, h; Size() : w(1), h(1) {} Size(float a, float b) : w(a), h(b) {} };
struct Rect {
    Point p; Size s;
    Rect() {}
    Rect(Point a, Size b) : p(a), s(b) {}
    Rect(float x, float y, float w, float h) : p(x, y), s(w, h) {}
};
struct Hole { int v; bool has; Hole() : v(0), has(false) {} Hole(int a) : v(a), has(true) {} };
struct Matrix { float m[9]; int type; Matrix() : type(3) { for (int i = 0; i < 9; i++) m[i] = i * 0.5f; } };
struct Boxes { Rect a, b; Hole o; };
struct Derived : Rect { int tag; Derived() : Rect(1, 2, 3, 4), tag(5) {} };
struct Empty {};
struct WithEmpty : Empty { int a, b; WithEmpty() : a(1), b(2) {} };
struct Tail { long a; char b; Tail() : a(7), b('t') {} };
struct AfterTail : Tail { char c; AfterTail() : c('c') {} };
struct Bits { unsigned a : 5, b : 11, c : 16; Bits() : a(3), b(100), c(40000) {} };
struct Const { const int a; int b; Const(int x) : a(x), b(x + 1) {} };
struct Volatile { volatile int a; int b; Volatile(int x) : a(x), b(x + 1) {} };
struct Counted {
    int v;
    static int copies;
    Counted(int a) : v(a) {}
    Counted(const Counted& o) : v(o.v) { copies++; }
    Counted& operator=(const Counted& o) { v = o.v; copies += 10; return *this; }
};
int Counted::copies = 0;
struct HasCounted { int before; Counted c; int after; HasCounted(int a) : before(a), c(a + 1), after(a + 2) {} };
union Either { int i; float f; char bytes[4]; };
struct HasUnion { Either e; int which; HasUnion() : which(1) { e.f = 1.5f; } };
struct Small { short a, b; Small(short x) : a(x), b(x + 1) {} };
struct Bytes { unsigned char c[24]; Bytes() { for (int i = 0; i < 24; i++) c[i] = i * 3; } };
struct Big { int a[25]; Big() { for (int i = 0; i < 25; i++) a[i] = i * i; } };
struct Huge { long a[100]; Huge() { for (int i = 0; i < 100; i++) a[i] = i * 7; } };

NOINLINE void assign(Rect& a, const Rect& b) { a = b; }
NOINLINE Rect copy(const Rect& b) { return b; }
NOINLINE void setPoint(Rect& a, Point p) { a.p = p; }
NOINLINE Rect offset(const Rect& b, float dx, float dy) { Rect r = b; r.p.x += dx; r.p.y += dy; return r; }
NOINLINE void both(Boxes& x, const Boxes& y) { x = y; }
NOINLINE void setHole(Boxes& x, int v) { x.o = Hole(v); }
NOINLINE void swap(Rect& a, Rect& b) { Rect t = a; a = b; b = t; }
NOINLINE Rect pick(bool c, const Rect& a, const Rect& b) { Rect r; if (c) r = a; else r = b; r.s.w += 1; return r; }
NOINLINE int value(const Hole& a) { Hole b; b = a; return b.has ? b.v : 3; }
NOINLINE void matrix(Matrix& a, const Matrix& b) { a = b; }
NOINLINE void setTail(Tail& a, const Tail& b) { a = b; }
NOINLINE void readTwice(Volatile& a, const Volatile& b) { a = b; a = b; }
template <class T> NOINLINE void put(T* to, const T* from) { *to = *from; }
template <class T> NOINLINE T made(const T* from) { T t(*from); return t; }

void show(const char* name, const Rect& r) { printf("%s %g %g %g %g\n", name, r.p.x, r.p.y, r.s.w, r.s.h); }

int main() {
    Rect a(1, 2, 3, 4), b(5, 6, 7, 8);
    assign(a, b); show("assign", a);
    show("copy", copy(Rect(9, 8, 7, 6)));
    setPoint(a, Point(-1, -2)); show("point", a);
    show("offset", offset(a, 10, 20));
    swap(a, b); show("swap a", a); show("swap b", b);
    swap(a, a); show("swap with itself", a);
    assign(a, a); show("itself", a);
    show("pick", pick(true, a, b)); show("pick", pick(false, a, b));

    Rect row[3] = { Rect(1, 1, 1, 1), Rect(2, 2, 2, 2), Rect(3, 3, 3, 3) };
    for (int i = 0; i < 2; i++) row[i] = row[i + 1];
    show("row", row[0]); show("row", row[1]); show("row", row[2]);

    Boxes x, y; y.a = a; y.b = b; y.o = Hole(12);
    both(x, y); show("boxes", x.b); printf("%d %d\n", x.o.v, x.o.has);
    setHole(x, 40); printf("%d %d\n", value(x.o), value(Hole()));

    Matrix m, n; n.m[4] = 77; n.type = 9;
    matrix(m, n); printf("matrix %g %g %d\n", m.m[4], m.m[8], m.type);

    // The tail of a base is the derived class's: an assignment to the base
    // leaves it alone.
    AfterTail t; t.c = 'z'; Tail u; u.a = 1; u.b = 'u';
    setTail(t, u); printf("tail %ld %c %c\n", t.a, t.b, t.c);
    Derived d, e; e.tag = 6; e.p.x = 11; put(&d, &e); printf("derived %d %g\n", d.tag, d.p.x);
    static_cast<Rect&>(d) = Rect(4, 3, 2, 1); printf("base only %d %g\n", d.tag, d.p.x);
    WithEmpty v, w; w.a = 8; put(&v, &w); printf("empty base %d %d\n", v.a, v.b);

    Bits f, g; g.a = 31; g.b = 2047; g.c = 1; put(&f, &g); printf("bits %u %u %u\n", f.a, f.b, f.c);
    Const c(4); Const k(made(&c)); printf("const %d %d\n", k.a, k.b);
    Volatile p(1), q(2); readTwice(p, q); printf("volatile %d %d\n", p.a, p.b);
    HasCounted h(1), i(5); put(&h, &i); HasCounted j(made(&h));
    printf("counted %d %d %d copies %d\n", j.before, j.c.v, j.after, Counted::copies);
    HasUnion r, s; s.e.i = 99; s.which = 0; put(&r, &s); printf("union %d %d\n", r.e.i, r.which);
    Small l(3), o(9); put(&l, &o); printf("small %d %d\n", l.a, l.b);
    Bytes z, aa; aa.c[23] = 200; aa.c[0] = 1; put(&z, &aa); printf("bytes %d %d %d\n", z.c[0], z.c[11], z.c[23]);
    Big bb, cc; cc.a[24] = -1; put(&bb, &cc); printf("big %d %d %d\n", bb.a[0], bb.a[23], bb.a[24]);
    Huge dd, ee; ee.a[99] = -5; put(&dd, &ee); printf("huge %ld %ld %ld\n", dd.a[0], dd.a[98], dd.a[99]);
    return 0;
}

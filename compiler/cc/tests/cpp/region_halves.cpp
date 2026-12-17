// A word read from a region two 4-byte stores wrote (a point of two
// ints made field by field, then copied, passed or returned as one
// word): composed from the halves in registers, low | high << 32, a
// value or a constant each, negative halves kept apart (no sign bits of
// the low half in the high one), bytes nothing writes (an int's padding
// in a pair returned in two registers and passed on) read as zero.
#include <stdio.h>
struct Unit { int raw; };
static inline Unit add(Unit a, Unit b) { Unit u; u.raw = a.raw + b.raw; return u; }
struct Point { Unit x, y; };
struct Size { Unit w, h; };
struct Rect { Point at; Size size; };
static inline Point operator+(Point p, Size s) { return Point { add(p.x, s.w), add(p.y, s.h) }; }
__attribute__((noinline)) void move(Rect& r, Size s) { r.at = r.at + s; }
__attribute__((noinline)) Point lowOnly(int v) { Point p; p.x.raw = v * 3; p.y.raw = -9; return p; }
__attribute__((noinline)) Point highOnly(int v) { Point p; p.x.raw = 0; p.y.raw = v - 100; return p; }
__attribute__((noinline)) long take(Point p) { return (long)p.x.raw * 100003 + p.y.raw; }
__attribute__((noinline)) long both(int a, int b) {
    Point p; p.x.raw = a; p.y.raw = b;
    if (a > b) p.x.raw = a - b;
    return take(p);
}
struct Added { long* at; unsigned isNew; };
__attribute__((noinline)) Added addTo(long* table, long key) { long* at = table + (key & 7); bool fresh = *at == 0; *at = key; return Added { at, fresh }; }
__attribute__((noinline)) long report(Added added) { return (long)(added.at - (long*)0) % 1000 + added.isNew * 7; }
__attribute__((noinline)) long addTwice(long* table, long key) {
    long sum = 0;
    for (int i = 0; i < 2; ++i) { Added added = addTo(table, key + i * 8); sum += report(added) * 0 + added.isNew * 10 + (added.at == table + (key & 7)); }
    return sum;
}
int main() {
    Rect r { { { -5 }, { 7 } }, { { 1 }, { 2 } } };
    move(r, Size { { -20 }, { 2147483 } });
    Point a = lowOnly(-4), b = highOnly(41);
    printf("%d %d %d %d\n", r.at.x.raw, r.at.y.raw, r.size.w.raw, r.size.h.raw);
    printf("%d %d %d %d\n", a.x.raw, a.y.raw, b.x.raw, b.y.raw);
    printf("%ld %ld %ld\n", take(a), both(-3, 9), both(12, -6));
    long table[8] = { 0, 0, 0, 0, 0, 0, 0, 0 };
    long first = addTwice(table, 3);
    long second = addTwice(table, 3);
    printf("%ld %ld\n", first, second);
    return 0;
}

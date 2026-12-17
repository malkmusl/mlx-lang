// Epoch 109's register work: a two-word struct result taken from rax and
// rdx into registers (its elements read right after the call), a mask
// inside a mask, a sum with a constant from a register that lives on
// (lea), a scaled index left in rax, r11 holding a value read in other
// blocks next to the address of a frame place, and a loop counter's
// value sharing the counter's register.
#include <stdio.h>
struct Point { int x, y; };
struct Pair { long a, b; };
struct Rect { Point at, size; };
struct Flags { unsigned head; unsigned bits : 23; unsigned rest : 9; };
__attribute__((noinline)) Point point(int v) { return Point { v * 3, v - 7 }; }
__attribute__((noinline)) Pair pair(long v) { return Pair { v << 2, ~v }; }
__attribute__((noinline)) Rect rect(int v) { return Rect { { v, v + 1 }, { v * 2, v * 5 } }; }
__attribute__((noinline)) long take(Point p, Point q) { return (long)p.x * 1000003 + p.y * 7919 + q.x * 31 + q.y; }
__attribute__((noinline)) long takePair(long a, long b) { return a * 131 - b; }
__attribute__((noinline)) int flagged(const Flags* f) { return (f->bits & 0x4000) ? 1 : (f->bits & 0x1000) ? 2 : 0; }
__attribute__((noinline)) void mark(long* at) { *at += 5; }
__attribute__((noinline)) long walk(long* base, long n) {
    long sum = 0;
    for (long i = n; i > 0; --i) {
        if (base[i - 1] % 3 == 1) mark(&base[i - 1]);
        sum += base[i - 1] + i;
    }
    return sum;
}
__attribute__((noinline)) long spread(long a, long b, long c) {
    Point local[4];
    long x = a * 3 + b, y = b ^ c, z = c - a, w = a + b + c;
    for (int i = 0; i < 4; ++i) { local[i].x = (int)(x + i); local[i].y = (int)(y - i); }
    long t = 0;
    if (x & 1) t += y; else t -= z;
    if (y & 2) t ^= w; else t += x;
    for (int i = 0; i < 4; ++i) t += local[i].x * (i + 1) - local[i].y;
    return t + x + y + z + w + (long)(&local[3] - &local[0]);
}
int main() {
    long total = 0;
    for (int i = 0; i < 9; ++i) {
        Point p = point(i);
        Point q = point(i + 11);
        total = total * 7 + take(p, q);
        Pair r = pair(i * 13);
        total ^= takePair(r.a, r.b);
        Rect s = rect(i);
        total += take(s.size, s.at);
        Flags f { 1, (unsigned)(i << 11) & 0x7fffff, 3 };
        total += flagged(&f);
        total += spread(i, i * 5 + 1, 77 - i);
    }
    long values[12];
    for (int i = 0; i < 12; ++i) values[i] = i * i + 1;
    total += walk(values, 12);
    for (int i = 0; i < 12; ++i) total += values[i];
    printf("%ld\n", total);
    return 0;
}

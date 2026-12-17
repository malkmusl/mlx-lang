#include <stdio.h>
#include <string.h>
// A word stored as its two 4-byte halves and read back whole: the word.
// Not when the halves are not one 64-bit word's (a 32-bit value, the
// halves swapped, a shift other than 32).
struct P { int x, y; };
struct U { unsigned x, y; };
__attribute__((noinline)) struct P make(long k) { struct P p = { (int)k, (int)(k >> 32) }; return p; }
__attribute__((noinline)) void put(struct P p, struct P *out) { struct P q = { p.x, p.y }; *out = q; }
__attribute__((noinline)) void swapped(struct P p, struct P *out) { struct P q = { p.y, p.x }; *out = q; }
__attribute__((noinline)) unsigned long whole(unsigned long w) {
    struct U u = { (unsigned)w, (unsigned)(w >> 32) };
    unsigned long r; memcpy(&r, &u, 8); return r;
}
__attribute__((noinline)) unsigned long narrow(unsigned w) {
    struct U u = { w, (unsigned)((unsigned long)w >> 32) };
    unsigned long r; memcpy(&r, &u, 8); return r;
}
__attribute__((noinline)) unsigned long shifted(unsigned long w) {
    struct U u = { (unsigned)w, (unsigned)(w >> 31) };
    unsigned long r; memcpy(&r, &u, 8); return r;
}
int main(void) {
    struct P a, b;
    put(make(0x80000001fffffffeL), &a);
    swapped(make(0x0000000700000009L), &b);
    printf("%d %d %d %d\n", a.x, a.y, b.x, b.y);
    printf("%lx %lx %lx\n", whole(0xdeadbeef12345678UL), narrow(0x89abcdefU), shifted(0xf0000000f0000001UL));
    return 0;
}

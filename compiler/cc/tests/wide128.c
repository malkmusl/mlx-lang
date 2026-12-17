/* 128-bit integers lowered word by word (ir.mlx): arithmetic with carries
   and borrows, the low 128 bits of products, shifts by constants, the
   comparisons (signed and unsigned), conversions, negation, calls passing
   and returning them, locals, globals and struct members; what the
   lowering leaves to the stack machine (division, a shift by a count not
   known) alongside. */
#include <stdio.h>
#include <stdint.h>

typedef unsigned __int128 u128;
typedef __int128 i128;

static void show(const char *name, u128 v) {
    printf("%s %016llx%016llx\n", name, (unsigned long long)(v >> 64), (unsigned long long)v);
}

__attribute__((noinline)) unsigned hash(uint64_t key) {
    u128 product = (u128)(key ^ 0x2d358dccaa6c78a5ULL) * (u128)(key ^ 0x8bb84b93962eacc9ULL);
    uint64_t folded = (uint64_t)product ^ (uint64_t)(product >> 64);
    return (unsigned)folded;
}

static inline unsigned hashInline(uint64_t key) {
    u128 product = (u128)(key ^ 0x2d358dccaa6c78a5ULL) * (u128)(key ^ 0x8bb84b93962eacc9ULL);
    return (unsigned)((uint64_t)product ^ (uint64_t)(product >> 64));
}

__attribute__((noinline)) u128 add(u128 a, u128 b) { return a + b; }
__attribute__((noinline)) u128 sub(u128 a, u128 b) { return a - b; }
__attribute__((noinline)) i128 mul(i128 a, i128 b) { return a * b; }
__attribute__((noinline)) u128 umul(u128 a, u128 b) { return a * b; }
__attribute__((noinline)) i128 neg(i128 a) { return -a; }
__attribute__((noinline)) u128 inv(u128 a) { return ~a; }
__attribute__((noinline)) int lt(i128 a, i128 b) { return a < b; }
__attribute__((noinline)) int ult(u128 a, u128 b) { return a < b; }
__attribute__((noinline)) int le(i128 a, i128 b) { return a <= b; }
__attribute__((noinline)) int ge(u128 a, u128 b) { return a >= b; }
__attribute__((noinline)) int eq(u128 a, u128 b) { return a == b; }
__attribute__((noinline)) int truth(u128 a) { if (a) return 1; return 0; }
__attribute__((noinline)) int not(i128 a) { return !a; }
__attribute__((noinline)) i128 widen(long v) { return v; }
__attribute__((noinline)) u128 uwiden(unsigned v) { return v; }
__attribute__((noinline)) int narrow(i128 v) { return (int)v; }
__attribute__((noinline)) u128 shl(u128 v, int which) {
    switch (which) { case 0: return v << 0; case 1: return v << 1; case 2: return v << 63; case 3: return v << 64; case 4: return v << 65; default: return v << 127; }
}
__attribute__((noinline)) i128 sar(i128 v, int which) {
    switch (which) { case 0: return v >> 3; case 1: return v >> 64; case 2: return v >> 100; default: return v >> 127; }
}
__attribute__((noinline)) u128 shr(u128 v, int which) {
    switch (which) { case 0: return v >> 3; case 1: return v >> 64; case 2: return v >> 100; default: return v >> 127; }
}
__attribute__((noinline)) u128 varshift(u128 v, int count) { return v << count; }
__attribute__((noinline)) u128 divide(u128 a, u128 b) { return a / b + a % b; }
__attribute__((noinline)) u128 bits(u128 a, u128 b) { return (a & b) ^ (a | ~b); }

struct holder { int tag; u128 value; };
u128 global = ((u128)0x0123456789abcdefULL << 64) | 0xfedcba9876543210ULL;

__attribute__((noinline)) u128 accumulate(struct holder *h, int n) {
    u128 sum = 0;
    for (int i = 0; i < n; i++) { sum += h->value; sum = sum * 3 + (u128)i; h->value ^= sum; }
    return sum;
}

int main(void) {
    u128 big = ~(u128)0;
    u128 a = ((u128)0xffffffffffffffffULL << 64) | 0x8000000000000001ULL;
    u128 b = ((u128)0x1ULL << 64) | 0xffffffffffffffffULL;
    printf("hash %u %u %u\n", hash(0), hash(12345), hash(0xffffffffffffffffULL));
    unsigned s = 0;
    for (uint64_t i = 0; i < 1000; i++) s += hashInline(i * 7919);
    printf("hashes %u\n", s);
    show("add", add(a, b)); show("add1", add(big, 1)); show("sub", sub(0, 1)); show("sub2", sub(b, a));
    show("mul", (u128)mul(-3, (i128)a)); show("umul", umul(a, b)); show("umul2", umul(big, big));
    show("neg", (u128)neg(1)); show("neg0", (u128)neg(0)); show("neg2", (u128)neg((i128)b)); show("inv", inv(a));
    printf("cmp %d%d%d%d %d%d%d%d %d%d%d %d%d %d%d\n", lt(-1, 0), lt(0, -1), lt((i128)a, (i128)b), lt(5, 5),
           ult(a, b), ult(b, a), ult(1, 2), ult(2, 2), le(5, 5), le(-5, 5), le(6, 5), ge(a, b), ge(b, a), eq(a, a), eq(a, b));
    printf("truth %d%d%d %d%d\n", truth(0), truth(1), truth((u128)1 << 100), not(0), not((i128)1 << 70));
    show("widen", (u128)widen(-2)); show("uwiden", uwiden(0xffffffffu));
    printf("narrow %d %d\n", narrow(widen(-7)), narrow((i128)a));
    for (int i = 0; i < 6; i++) show("shl", shl(a, i));
    for (int i = 0; i < 4; i++) { show("sar", (u128)sar((i128)a, i)); show("shr", shr(a, i)); }
    show("varshift", varshift(b, 70)); show("divide", divide(a, b)); show("bits", bits(a, b));
    struct holder h = { 7, global };
    show("acc", accumulate(&h, 20)); show("held", h.value);
    u128 x = global, y = x;
    y += 5; x *= y; x -= global; x <<= 3; x |= 1;
    show("compound", x);
    u128 table[3] = { 1, 2, 3 };
    table[1] = table[0] - table[2];
    show("table", table[1]);
    i128 c = -1;
    printf("cond %d %llx\n", c < 0 ? 1 : 2, (unsigned long long)(c > 0 ? c : -c));
    return 0;
}

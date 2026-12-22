#include <stdio.h>
enum Kind { K0, K1, K2, K3, K4, K5, K6, K7, K8, K9, K10, K11, K12, K13, K14, K15, K16, K17, K18 };
struct Box { unsigned char pad[3]; unsigned kind : 5; unsigned other : 3; enum Kind k; signed char sc; long l; };
__attribute__((noinline)) int blockish(const struct Box *b) { return b->kind == 0 || b->kind == 1 || b->kind == 16 || b->kind == 9 || b->kind == 18 || b->kind == 17; }
__attribute__((noinline)) int ranged(const struct Box *b) { if (b->k == K8 || b->k == K9 || b->k == K10 || b->k == K11) return 7; return 3; }
__attribute__((noinline)) int notAny(int x) { return x != 3 && x != 5 && x != 7 && x != 40; }
__attribute__((noinline)) int negatives(signed char c) { return c == -1 || c == -3 || c == 2 || c == 0; }
__attribute__((noinline)) int wide(long v) { return v == 100 || v == 163 || v == 101 || v == 140; }
__attribute__((noinline)) int farApart(int x) { return x == 1 || x == 70 || x == 3; }
__attribute__((noinline)) int twoRun(unsigned x) { if (x == 9 || x == 10) return 1; return 0; }
__attribute__((noinline)) int mixedOps(int x, int y) { return x == 1 || y == 2 || x == 3; }
__attribute__((noinline)) int top(unsigned long v) { return v == 0xffffffffffffffffUL || v == 0xfffffffffffffffeUL || v == 0xffffffffffffffc0UL; }
__attribute__((noinline)) int chars(unsigned char c) { return c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f'; }
int main(void) {
    unsigned long sum = 0;
    for (int i = -300; i < 300; i++) {
        struct Box b = {{0}, (unsigned)i & 31, 0, (enum Kind)((unsigned)i % 19), (signed char)i, i};
        int r = blockish(&b) | ranged(&b) << 1 | notAny(i) << 4 | negatives((signed char)i) << 5 | wide(i) << 6 | farApart(i) << 7 |
                twoRun((unsigned)i) << 8 | mixedOps(i, i / 7) << 9 | top((unsigned long)(long)(i / 4 - 60)) << 10 | chars((unsigned char)i) << 11;
        sum = sum * 31 + (unsigned)r;
        if (i % 50 == 0) printf("%d:%x ", i, r);
    }
    printf("\n%lu\n", sum);
    return 0;
}

// The places of inlined bodies share the frame (x86/frame.mlx, Pack):
// each body writes its arrays, calls something that writes much below,
// and reads them again, so a place shared with one that still lives
// shows. The bodies are called one after the other, one in the other, in
// loops, out of which some leave early, and with small locals at the end
// of their frames.
#include <stdio.h>

__attribute__((noinline)) static unsigned fill(void *p, int n, unsigned seed) {
    unsigned char *b = p;
    unsigned sum = 0;
    for (int i = 0; i < n; i++) { b[i] = (unsigned char)(seed * 31 + i); sum += b[i]; }
    return sum;
}
__attribute__((noinline)) static unsigned total(const void *p, int n) {
    const unsigned char *b = p;
    unsigned sum = 0;
    for (int i = 0; i < n; i++) sum += b[i];
    return sum;
}

static int bad;
#define SAME(p, n, want) (bad += total(p, n) != (want))

__attribute__((always_inline)) static inline unsigned leaf(unsigned seed) {
    char small;
    short pair[1];
    unsigned char many[200];
    unsigned a = fill(&small, 1, seed), b = fill(pair, 2, seed + 1), c = fill(many, 200, seed + 2);
    SAME(&small, 1, a);
    SAME(pair, 2, b);
    SAME(many, 200, c);
    return a + b + c;
}
__attribute__((always_inline)) static inline unsigned middle(unsigned seed) {
    short tail;
    unsigned char mine[120];
    unsigned a = fill(mine, 120, seed), b = fill(&tail, 2, seed), sum = leaf(seed + 3);
    SAME(mine, 120, a);
    sum += leaf(seed + 4);
    SAME(&tail, 2, b);
    SAME(mine, 120, a);
    return sum + a;
}
__attribute__((always_inline)) static inline unsigned leaves(unsigned seed, int turns) {
    unsigned char once[64];
    unsigned a = fill(once, 64, seed), sum = 0;
    for (int i = 0; i < turns; i++) {
        unsigned char *p = once;
        if (i & 1) { sum += leaf(seed + i); p = once + 1; }
        if (sum % 7 == 3) return sum;
        sum += middle(seed + i) + p[0];
        SAME(once, 64, a);
    }
    return sum;
}

// Kept in memory across the bodies: the caller's own.
__attribute__((noinline)) static unsigned walk(unsigned seed, int depth) {
    unsigned long long own[4];
    unsigned a = fill(own, 32, seed), sum = 0;
    sum += middle(seed);
    sum += middle(seed + 1);
    if (seed & 1) sum += leaves(seed, 5); else sum += leaf(seed) + middle(seed + 9);
    for (int i = 0; i < 3; i++) {
        sum += leaf(sum);
        if (sum & 4) continue;
        sum += middle(sum) + leaf(sum);
    }
    sum += leaves(sum, 3);
    SAME(own, 32, a);
    if (depth) sum += walk(sum, depth - 1);
    SAME(own, 32, a);
    return sum;
}

// The same where the caller's place nearest rbp is smaller than the 8
// bytes the front end gives a place at least: it ends at rbp, not above
// it (one that did kept the whole frame as it was).
static unsigned turn, left = 2000, mixed, kept;
__attribute__((noinline)) static void flagged(void) {
    mixed = mixed * 3 + middle(turn) + middle(turn + 1) + middle(turn + 2);
    if (turn & 1) mixed = mixed + leaves(turn, 5); else mixed = mixed + leaf(turn) + middle(turn + 9);
    turn = turn + 1;
    left = left - 1;
    // (Declared last, and no expression after it needs a place.)
    _Bool flag;
    kept = fill(&flag, 1, 6);
    if (left != 0) flagged();
    bad = bad + (total(&flag, 1) != kept);
}

int main(void) {
    unsigned sum = 0;
    for (unsigned k = 0; k < 40; k++) sum = sum * 3 + walk(k, 2);
    // (Two thousand frames of some 600 bytes. Were every body's places
    // its own, a frame would have ten times that.)
    sum += walk(7, 2000);
    flagged();
    sum += mixed;
    printf("%u bad %d\n", sum, bad);
    return bad != 0;
}

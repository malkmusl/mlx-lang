/* Constant folding of wrapping arithmetic and shifts, and blocks that a
   constant condition leaves unreachable (their loads must not be kept). */
#include <stdio.h>
#include <string.h>

typedef struct { unsigned long page; unsigned char table[1024]; int kind; } config;

static inline config make(int kind) {
    config c;
    memset(&c, 0, sizeof c);
    c.page = kind ? 4096 : 16384;
    c.kind = kind;
    c.table[kind] = 7;
    return c;
}

static inline unsigned long pages(config c, unsigned long size) {
    if (c.kind == 2)
        return c.table[3] + size;   /* unreachable for kind 1 */
    return (size + c.page - 1) / c.page;
}

__attribute__((noinline)) unsigned long allocate(unsigned long size) {
    return pages(make(1), size);
}

__attribute__((noinline)) long folds(void) {
    long a = 0x7fffffffffffffffL;
    long b = a + 1;                       /* wraps */
    unsigned long u = 0;
    unsigned long v = u - 1;              /* wraps */
    int m = 65536 * 65536;                /* wraps in int: 0 */
    long s = -256L >> 4;                  /* arithmetic: -16 */
    unsigned long l = 0xff00000000000000UL >> 60; /* logical: 15 */
    unsigned int w = 0x80000000u >> 31;   /* 1 */
    int t = (int)0x80000000 >> 31;        /* -1 */
    printf("b %ld v %lu m %d s %ld l %lu w %u t %d\n", b, v, m, s, l, w, t);
    return b == (long)0x8000000000000000UL && v == ~0UL && m == 0 && s == -16 && l == 15 && w == 1 && t == -1;
}

__attribute__((noinline)) int dead(int x) {
    int r = 0;
    if (0) {
        r = x * 3;
        goto out;
    }
    r = x + 1;
    while (0) { r = 99; }
out:
    return sizeof(int) == 4 ? r : -r;
}

int main(void) {
    printf("allocate %lu %lu %lu\n", allocate(1), allocate(4096), allocate(4097));
    printf("folds %ld\n", folds());
    printf("dead %d %d\n", dead(1), dead(41));
    return 0;
}

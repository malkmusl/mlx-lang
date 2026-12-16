/* memcpy of a constant size made a copy of its own, and memset with 0 a
   zeroing: every size from 0 past the word-by-word limit, into the frame
   and out of it, through an inline function, with the result read (which
   stays a call). */
#include <stdio.h>
#include <string.h>

static unsigned char source[160], destination[160];

static unsigned long sum(const unsigned char *p, unsigned long n) {
    unsigned long s = 0;
    for (unsigned long i = 0; i < n; i++) s = s * 31 + p[i];
    return s;
}

#define SIZE(n) \
    memset(destination, 0xEE, sizeof destination); \
    memcpy(destination + 1, source + 3, n); \
    total = total * 7 + sum(destination, sizeof destination);

static inline void copyAt(unsigned char *d, const unsigned char *s, unsigned long n) { memcpy(d, s, n); }

struct pair { long a; int b; short c; char d; };

static inline double asDouble(unsigned long bits) { double d; memcpy(&d, &bits, sizeof d); return d; }

int main(void) {
    for (int i = 0; i < 160; i++) source[i] = (unsigned char)(i * 13 + 1);
    unsigned long total = 0;
    SIZE(0) SIZE(1) SIZE(2) SIZE(3) SIZE(4) SIZE(5) SIZE(6) SIZE(7) SIZE(8) SIZE(9)
    SIZE(11) SIZE(15) SIZE(16) SIZE(17) SIZE(23) SIZE(31) SIZE(32) SIZE(33) SIZE(63)
    SIZE(64) SIZE(65) SIZE(100) SIZE(127) SIZE(128) SIZE(129) SIZE(150)
    printf("sizes %lu\n", total);

#define ZERO(n) \
    memset(destination, 0xEE, sizeof destination); \
    memset(destination + 2, 0, n); \
    total = total * 7 + sum(destination, sizeof destination);
    total = 0;
    ZERO(1) ZERO(2) ZERO(3) ZERO(5) ZERO(8) ZERO(13) ZERO(16) ZERO(31) ZERO(64)
    ZERO(127) ZERO(128) ZERO(129) ZERO(150)
    printf("zeros %lu\n", total);
    struct pair z;
    memset(&z, 0, sizeof z);
    z.c = 9;
    printf("zeroed %ld %d %d %d\n", z.a, z.b, z.c, z.d);

    struct pair p = { 1, 2, 3, 4 }, q;
    memcpy(&q, &p, sizeof q);
    q.b += 10;
    printf("pair %ld %d %d %d (%d)\n", q.a, q.b, q.c, q.d, p.b);

    unsigned char local[24];
    copyAt(local, source + 5, 24);
    printf("inline %lu\n", sum(local, 24));

    printf("double %g\n", asDouble(0x4009000000000000UL));

    unsigned char *r = memcpy(destination, source, 8);
    printf("result %d %lu\n", r == destination, sum(destination, 8));
    return 0;
}

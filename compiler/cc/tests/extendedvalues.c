// GNU C: a conditional of a long double and a void, whose value leaves
// the x87 register stack (cpp/extendedvalues.cpp).
#include <stdio.h>
static long double stored;
static void nothing(void) {}
static long double kept(long double v) { return stored = v; }
static void either(int c, long double v) { c ? kept(v) : nothing(); c ? nothing() : (void)kept(v + 1); }
int main(void) {
    for (int i = 0; i < 20; i++) {
        either(i % 2, i);
        volatile long double v = 3.5;
        if (i % 5 == 4) printf("%d: %ld %ld\n", i, (long)stored, (long)(v * 2));
    }
    return 0;
}

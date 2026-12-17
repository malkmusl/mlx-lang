// Conditions branched on as they decide: &&, || and ! (with side
// effects in order, each operand evaluated at most once), a conversion
// to bool, floats, and a value tested after an inlined function returns
// it; locals whose live spans do not meet sharing a register.
#include <stdio.h>
#include <stdbool.h>

static int calls;
static int trace[64];

static int mark(int id, int value) {
    trace[calls++] = id;
    return value;
}

static inline bool hasBit(unsigned flags, unsigned bit) { return flags & bit; }
static inline bool isZero(double x) { return !x; }

static int classify(int a, int b, int c) {
    int r = 0;
    if (mark(1, a) && mark(2, b)) r |= 1;
    if (mark(3, a) || mark(4, b)) r |= 2;
    if (!(mark(5, a) && mark(6, b)) || mark(7, c)) r |= 4;
    if (!mark(8, a) && !(mark(9, b) || !mark(10, c))) r |= 8;
    if ((bool)mark(11, a * 256)) r |= 16;
    while (mark(12, c) && c > 0) c--;
    do { r += 32; } while (!(mark(13, a) || mark(14, b)) && r < 96);
    return r + (a && b) * 1000 + (a || c) * 2000;
}

static long spans(int n) {
    long total = 0;
    for (int i = 0; i < n; i++) total += i * 3;
    unsigned h = 7;
    for (int j = 0; j < n; j++) h = h * 31 + (unsigned)(j ^ (h >> 7));
    long product = 1;
    for (int k = 1; k < 12; k++) {
        long inner = 0;
        for (int m = 0; m < k; m++) inner += m;
        product = product * 3 + inner;
    }
    return total + h + product;
}

int main(void) {
    for (int a = 0; a < 2; a++) {
        for (int b = 0; b < 2; b++) {
            for (int c = 0; c < 3; c++) {
                calls = 0;
                int r = classify(a, b, c);
                printf("%d%d%d %d:", a, b, c, r);
                for (int i = 0; i < calls; i++) printf(" %d", trace[i]);
                printf("\n");
            }
        }
    }
    int bits = 0;
    for (unsigned f = 0; f < 16; f++) {
        if (hasBit(f, 8) && hasBit(f, 2)) bits++;
        if (!hasBit(f, 1) || hasBit(f, 4)) bits += 10;
    }
    printf("bits %d\n", bits);
    double values[] = { 0.0, -0.0, 0.5, -2.0 };
    int zeros = 0;
    for (int i = 0; i < 4; i++) {
        if (isZero(values[i])) zeros++;
        if (values[i] && !isZero(values[i])) zeros += 10;
    }
    printf("zeros %d\n", zeros);
    printf("spans %ld %ld\n", spans(10), spans(1000));
    return 0;
}

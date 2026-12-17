// Values that live across blocks in registers of their own (value homes):
// integers in callee-saved registers, floats in xmm8..xmm15 when no call
// lies in their span. A local's register read late after the register
// went to another value; floats across loops and calls; a pointer and an
// index across a loop.
#include <stdio.h>

static unsigned inner(const unsigned *a, const unsigned *e, const unsigned *b, unsigned sum) {
    for (; a != e; ++a, ++b) sum = sum + *a * *b;
    return sum;
}

static int doubled(const unsigned *a, const unsigned *e, int sum) {
    for (; a != e; ++a) sum = sum + (int)*a * 2;
    return sum;
}

__attribute__((noinline)) static float scale(float x) { return x * 0.5f; }

__attribute__((noinline)) static float blend(const float *v, int n, float k) {
    float lo = v[0] * k, hi = v[0] * k;
    for (int i = 1; i < n; i++) {
        float x = v[i] * k;
        if (x < lo) lo = x;
        if (x > hi) hi = x;
    }
    float mid = (lo + hi) / 2;
    float total = 0;
    for (int i = 0; i < n; i++) total += v[i] > mid ? scale(v[i]) : v[i];
    return total + lo * 100 + hi;
}

__attribute__((noinline)) static double steps(double start, int n) {
    double a = start, b = start * 2;
    for (int i = 0; i < n; i++) {
        double t = a + b;
        if (i & 1) a = t / 3; else b = t / 5;
    }
    return a - b;
}

__attribute__((noinline)) static long walk(const long *p, int n, long bias) {
    const long *end = p + n;
    long seen = 0, odd = 0;
    while (p != end) {
        if (*p & 1) odd += *p + bias; else seen += *p;
        p++;
    }
    return seen * 1000 + odd;
}

int main(void) {
    unsigned v[4] = {10, 11, 12, 13};
    printf("%d %u\n", doubled(v, v + 4, 0), inner(v, v + 4, v, 0));
    float f[6] = {3, -1.5f, 8, 2.25f, 7, 0.5f};
    printf("%.3f\n", blend(f, 6, 1.5f));
    printf("%.6f\n", steps(1.25, 9));
    long w[7] = {1, 2, 3, 4, 5, 6, 7};
    printf("%ld\n", walk(w, 7, 100));
    return 0;
}

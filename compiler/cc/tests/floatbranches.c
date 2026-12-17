/* Float comparisons fused with their branches (NaN takes the false side
   of every predicate but !=), and floor, ceil and trunc rounded in place. */
#include <stdio.h>
#include <math.h>

__attribute__((noinline)) int lt(double a, double b) { if (a < b) return 1; return 0; }
__attribute__((noinline)) int le(double a, double b) { if (a <= b) return 1; return 0; }
__attribute__((noinline)) int gt(double a, double b) { if (a > b) return 1; return 0; }
__attribute__((noinline)) int ge(double a, double b) { if (a >= b) return 1; return 0; }
__attribute__((noinline)) int eq(double a, double b) { if (a == b) return 1; return 0; }
__attribute__((noinline)) int ne(double a, double b) { if (a != b) return 1; return 0; }
__attribute__((noinline)) int ltf(float a, float b) { if (a < b) return 1; return 0; }
__attribute__((noinline)) int gef(float a, float b) { if (a >= b) return 1; return 0; }
__attribute__((noinline)) int eqf(float a, float b) { if (a == b) return 1; return 0; }
__attribute__((noinline)) int nef(float a, float b) { if (a != b) return 1; return 0; }
__attribute__((noinline)) int notlt(double a, double b) { if (!(a < b)) return 1; return 0; }

__attribute__((noinline)) int count_below(const float *values, int n, float limit) {
    int count = 0;
    for (int i = 0; i < n; i++)
        if (values[i] < limit) count++;
    return count;
}

int main(void) {
    double nan = 0.0 / 0.0;
    double pairs[][2] = { { 1, 2 }, { 2, 1 }, { 2, 2 }, { -0.0, 0.0 }, { 1, 0 } };
    pairs[4][1] = nan;
    for (int i = 0; i < 5; i++) {
        double a = pairs[i][0], b = pairs[i][1];
        printf("%d%d%d%d%d%d %d%d%d%d %d|", lt(a, b), le(a, b), gt(a, b), ge(a, b), eq(a, b), ne(a, b),
               ltf((float)a, (float)b), gef((float)a, (float)b), eqf((float)a, (float)b), nef((float)a, (float)b), notlt(a, b));
        printf("%d%d%d%d%d%d\n", lt(b, a), le(b, a), gt(b, a), ge(b, a), eq(nan, nan), ne(nan, nan));
    }
    float values[] = { 1.5f, -2.0f, 3.25f, 0.0f / 0.0f, 0.5f };
    printf("below 1: %d\n", count_below(values, 5, 1.0f));
    double rounds[] = { 2.5, -2.5, 2.0, -0.4, 1e300, -1e-300 };
    for (int i = 0; i < 6; i++) {
        double x = rounds[i];
        float f = (float)x;
        printf("%g %g %g | %g %g %g\n", floor(x), ceil(x), trunc(x), (double)floorf(f), (double)ceilf(f), (double)truncf(f));
    }
    double (*fl)(double) = floor;
    printf("pointer %g\n", fl(-1.5));
    printf("nan %d\n", isnan(floor(nan)));
    return 0;
}

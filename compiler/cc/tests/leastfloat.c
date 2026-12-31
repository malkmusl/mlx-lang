// fmin, fmax and fabs and their f forms: of a number and a NaN the
// number, wherever it stands, the NaN of two; also carried round a loop.
#include <math.h>
#include <stdio.h>
#include <string.h>
#define N __attribute__((noinline))
N float leastf(float a, float b) { return fminf(a, b); }
N float mostf(float a, float b) { return fmaxf(a, b); }
N double least(double a, double b) { return fmin(a, b); }
N double most(double a, double b) { return fmax(a, b); }
N float sizef(float a) { return fabsf(a); }
N double size(double a) { return fabs(a); }
N float bounds(const float *p, int n, float *high) {
    float l = p[0], h = p[0];
    for (int i = 0; i < n; i++) l = fminf(p[i], l), h = fmaxf(p[i], h);
    *high = h;
    return l;
}
N double spread(const double *p, int n) {
    double l = p[0], h = p[0];
    for (int i = 0; i < n; i++) l = fmin(l, p[i]), h = fmax(h, p[i]);
    return h - l;
}
N int near(float a, float b) { return fabsf(a - b) < 0.25f; }
N float clamp(float x) { return fmaxf(fminf(x, 1.0f), -1.0f); }
static void show(double x) { if (x != x) printf("nan "); else printf("%a ", x); }
int main(void) {
    const float f[] = { 1.5f, -2.25f, INFINITY, -INFINITY, NAN, 7e-30f, 3.0f };
    const double d[] = { 1.5, -2.25, INFINITY, -INFINITY, NAN, 7e-300, 3.0 };
    for (int i = 0; i < 7; i++) {
        for (int k = 0; k < 7; k++) show(leastf(f[i], f[k])), show(mostf(f[i], f[k])), show(least(d[i], d[k])), show(most(d[i], d[k])), printf("%d ", near(f[i], f[k]));
        show(sizef(f[i])), show(size(d[i])), show(clamp(f[i]));
        puts("");
    }
    float p[9] = { NAN, 3, NAN, -4, 2, 8, NAN, 1, NAN }, high;
    for (int n = 0; n < 9; n++) show(bounds(p, n, &high)), show(high);
    puts("");
    double q[5] = { 3, NAN, -4, 9, NAN };
    for (int n = 0; n < 5; n++) show(spread(q, n));
    puts("");
    show(size(-0.0)), show(sizef(-0.0f)), printf("%d\n", !!signbit(size(-0.0)));
    return 0;
}

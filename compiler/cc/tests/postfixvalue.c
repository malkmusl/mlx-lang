/* The value of x++ and x-- is x's value before (C11 6.5.2.4p2), whatever
   the type: a float's does not come back from x + 1 - 1, nor a _Bool's,
   which stays 1. */
#include <stdbool.h>
#include <stdio.h>
struct Values { float f; double d; long double l; bool b; double list[3]; };
static struct Values shared = { 0.1f, 0.1, 0.1L, true, { 0.3, 1e300, 1e-300 } };
static int calls;
static struct Values *once(void) { calls++; return &shared; }
__attribute__((noinline)) static double step(double *p) { return (*p)++; }
__attribute__((noinline)) static float back(float x) { float old = x--; return old; }
int main(void) {
    float f = 0.1f, big = 16777216.0f;
    double d = 0.1, small = 1e-30;
    long double l = 0.1L;
    bool yes = true, no = false;
    float f1 = f++, f2 = f--, f3 = big++;
    double d1 = d++, d2 = d--, d3 = small++;
    long double l1 = l++;
    int b1 = yes++, b2 = no++, b3 = no++;
    printf("%a %a %a\n", f1, f2, f3);
    printf("%a %a %a %a\n", d1, d2, d3, small);
    printf("%d %d %d\n", l1 == 0.1L, l1 != l, (double)l > 1.0);
    printf("%d %d %d %d %d\n", b1, b2, b3, yes, no);
    double s1 = once()->d++, s2 = once()->list[1]--, s3 = once()->list[2]++;
    float s4 = once()->f--;
    int s5 = once()->b++;
    printf("%a %a %a %a %d %d\n", s1, s2, s3, s4, s5, calls);
    printf("%a %a %a %a\n", shared.d, shared.f, shared.list[2], step(&shared.list[0]));
    printf("%a %a\n", shared.list[0], back(0.7f));
    double *at = shared.list;
    double first = *at++, second = (*at)++;
    printf("%a %a %d\n", first, second, (int)(at - shared.list));
    return 0;
}

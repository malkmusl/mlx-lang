/* A comparison's 0 or 1 compared with 0 again (!, !!, bool conversion)
   folds into the comparison or its inverse; float comparisons keep their
   NaN answers (!(a < b) is true for a NaN). */
#include <stdio.h>
#include <stdbool.h>

__attribute__((noinline)) int notnot(unsigned a, unsigned b) { return !!(a & b); }
__attribute__((noinline)) int notless(long a, long b) { return !(a < b); }
__attribute__((noinline)) int notbelow(unsigned long a, unsigned long b) { return !(a < b); }
__attribute__((noinline)) int notnotle(long a, long b) { return !!(a <= b); }
__attribute__((noinline)) bool tobool(int a, int b) { bool c = a > b; return c != 0; }
__attribute__((noinline)) int fnot(double a, double b) { return !(a < b); }
__attribute__((noinline)) int fnotnot(double a, double b) { return !!(a == b); }
__attribute__((noinline)) signed char narrow(int a) { return (signed char)!(a == 3); }
__attribute__((noinline)) int sbit(int a) { struct { signed int b : 1; } s; s.b = (a == 3); return s.b; }

int main(void) {
    double nan = 0.0 / 0.0;
    printf("%d%d %d%d %d%d %d%d %d%d\n", notnot(6, 2), notnot(6, 1), notless(1, 2), notless(-1, -2),
           notbelow(1, 2), notbelow((unsigned long)-1, 2), notnotle(2, 2), notnotle(3, 2), tobool(3, 2), tobool(2, 3));
    printf("%d%d%d %d%d%d\n", fnot(1, 2), fnot(2, 1), fnot(nan, 1), fnotnot(1, 1), fnotnot(1, 2), fnotnot(nan, nan));
    printf("%d %d %d %d\n", narrow(3), narrow(4), sbit(3), sbit(4));
    return 0;
}

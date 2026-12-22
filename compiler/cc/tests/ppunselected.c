/* The operand a decided || or &&, and a ?:, leaves out is not evaluated
   in #if (C11 6.6p3): a division by zero in it is no error. */
#include <stdio.h>
#define HAVE_N 0
#define N 0
int main(void) {
#if !HAVE_N || 100 / N > 3
    puts("no N or small N");
#endif
#if HAVE_N && 100 % N > 3
    puts("large N");
#else
    puts("no large N");
#endif
#if 1 ? 2 : (1 / 0)
    puts("two");
#endif
#if (0 ? 1 % 0 : 3) == 3 && (1 || (0 && 1 / 0) || 1 / 0)
    puts("three");
#endif
#if 0 && (1 ? 1 / 0 : 1) || (1 || 1 / 0 ? 1 : 1 / N) && 10 / 5 == 2
    puts("nested");
#endif
#if defined(N) && (N == 0 || 1 / N)
    puts("defined");
#endif
    return 0;
}

// Switches that only choose values (compiler/selfhost/backend/fx/passes/
// switches.mlx): on a line, from a table of 1, 2, 4 and 8 bytes, of
// floats and addresses, two results at once, with holes, with a default
// that does something, and with a value that is no constant.
#include <stdio.h>
#define N __attribute__((noinline))
N static int kinds(int c) { switch (c) { case '(': return 4; case ')': return 5; case '{': return 6; case '}': return 7; case '+': return 11; case '-': return 12; case '*': return 13; case '/': return 14; case ';': return 9; } return 2; }
N static int line(int c) { switch (c) { case 1: return 10; case 2: return 11; case 3: return 12; case 4: return 13; case 5: return 14; case 6: return 15; } return -1; }
N static int scaled(unsigned c) { switch (c) { case 0: return 1; case 1: return 5; case 2: return 9; case 3: return 13; case 4: return 17; case 5: return 21; } return 0; }
N static const char *name(int c) { switch (c) { case 0: return "zero"; case 1: return "one"; case 2: return "two"; case 3: return "three"; case 4: return "four"; case 5: return "five"; } return "many"; }
N static double real(int c) { switch (c) { case 0: return 1.5; case 1: return -2; case 2: return 1e30; case 3: return 0.1; case 4: return -0.0; } return 7; }
N static float small(int c) { switch (c) { case 10: return 1.5f; case 11: return -2; case 13: return 1e30f; case 14: return 0.1f; case 15: return -0.0f; } return 7; }
N static long wide(long c) { switch (c) { case -3: return 1; case -2: return -70000; case -1: return 5000000000; case 0: return 7; case 1: return -1; } return 3; }
N static int negative(signed char c) { switch (c) { case -128: return -1; case -127: return 5; case -126: return -128; case -125: return 127; case -124: return 3; } return 100; }
N static int both(int c, int *other) { int a = 0, b = 0; switch (c) { case 1: a = 3; b = 9; break; case 2: a = 4; b = 1; break; case 3: a = 1; b = 700; break; case 4: a = 9; b = 2; break; case 5: a = 2; b = 2; break; } *other = b; return a; }
N static int mixed(int c, int x) { switch (c) { case 0: return x; case 1: return 3; case 2: return 9; case 3: return x + 1; case 4: return 11; case 5: return 1; } return 0; }
N static int elsewhere(int c) { int r; switch (c) { case 0: r = 3; break; case 1: r = 1; break; case 2: r = 4; break; case 3: r = 1; break; case 4: r = 5; break; default: printf("other "); return -5; } return r * 2; }
N static int holes(int c) { int r; switch (c) { case 0: r = 3; break; case 1: r = 1; break; case 3: r = 4; break; case 4: r = 1; break; case 6: r = 5; break; default: printf("hole "); return -5; } return r * 2; }
N static unsigned long top(unsigned long c) { switch (c) { case ~0ul: return 1; case ~0ul - 1: return 9; case ~0ul - 2: return 4; case ~0ul - 3: return 7; case ~0ul - 4: return 2; } return 5; }
int main(void) {
    for (int c = -130; c < 140; c++) {
        int o = 1; int a = both(c, &o);
        printf("%d: %d %d %d %s %g %g %ld %d %d %d %d ", c, kinds(c), line(c), scaled(c), name(c), real(c), small(c), wide(c), negative(c), a, o, mixed(c, c * 3));
        if (c > -4 && c < 9) printf("%d %d ", elsewhere(c), holes(c));
        printf("%lu\n", top(c));
    }
    printf("%d %d %ld %d\n", kinds(1 << 30), line(1 << 31), wide(1l << 40), scaled(~0u));
    return 0;
}

/* __attribute__((cleanup(f))): f gets the variable's address when its scope
 * is left, by return, break, continue, goto or its end, after the value
 * of a return has been taken. It was ignored without a word. */
#include <stdio.h>
#include <stdlib.h>
struct S { int a, b; double c; };
static void endInt(int *p) { printf("~%d ", *p); *p = -1; }
static void endS(struct S *s) { printf("~S%d ", s->a); s->a = -9; }
static void endPtr(void *p) { free(*(void **)p); printf("free "); }
#define INT __attribute__((cleanup(endInt)))
#define AUTO __attribute__((__cleanup__(endPtr)))
int value(int k) { INT int a = 1; int b INT = 2, c = 3; if (k == 1) return a + b; { INT int d = 4; if (k == 2) return d; if (k == 3) goto out; } printf("on "); out: return a + b + c; }
struct S whole(int k) { __attribute__((cleanup(endS))) struct S s = { k, 2, 3.5 }; if (k) return s; s.b = 7; return s; }
int loops(int k) { int sum = 0; for (INT int i = 10; i < 14; i++) { INT int j = i * 2; if (i == 10 + k) continue; if (i == 11 + k) break; sum += j; } while (k-- > 0) { INT int w = k; if (k == 1) continue; sum += w; } do { INT int z = 5; if (k < 0) break; } while (1); return sum; }
int choose(int k) { INT int a = 8; switch (k) { case 0: { INT int b = 9; break; } case 1: { INT int c = 10; return c; } default: a = 3; } return a; }
int inner(int k) { INT int a = 1; int v = ({ INT int b = 2; if (k) return 9; b + a; }); return v + ({ INT int b = 5; b; }); }
struct S innerS(void) { struct S r = ({ __attribute__((cleanup(endS))) struct S s = { 1, 2, 3 }; s; }); return r; }
void nothing(int k) { INT int a = 1; if (k) return; AUTO char *p = malloc(3); p[0] = 1; }
int back(int n) { int k = 0; again: ; INT int a = k; if (++k < n) goto again; return k; }
int main(void)
{
    for (int k = 0; k < 4; k++) printf("= %d\n", value(k));
    for (int k = 0; k < 2; k++) { struct S s = whole(k); printf("= %d %d %g\n", s.a, s.b, s.c); }
    for (int k = 0; k < 4; k++) printf("= %d\n", loops(k));
    for (int k = 0; k < 3; k++) printf("= %d\n", choose(k));
    for (int k = 0; k < 2; k++) printf("= %d\n", inner(k));
    { struct S s = innerS(); printf("= %d %d %g\n", s.a, s.b, s.c); }
    for (int k = 0; k < 2; k++) { nothing(k); printf("\n"); }
    printf("= %d\n", back(3));
    return 0;
}

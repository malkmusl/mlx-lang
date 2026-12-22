#include <stdio.h>
#include <stdlib.h>
__attribute__((noreturn)) void die(int code);
_Noreturn void die2(void);
void die(int code) { printf("die %d\n", code); exit(code); }
struct S { int a; int *p; };
__attribute__((noinline)) int get(struct S *s, int i) {
    if (!s->p) die(3);
    if (i < 0) die2();
    return s->p[i] + s->a;
}
_Noreturn void die2(void) { exit(4); }
int main(int argc, char **argv) {
    int v[3] = {1, 2, 3};
    struct S s = {10, v};
    int t = 0;
    for (int i = 0; i < 3; i++) t += get(&s, i);
    printf("%d\n", t);
    if (argc > 5) die(9);
    struct S z = {0, 0};
    get(&z, 1);
    return 0;
}

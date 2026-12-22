/* _Generic takes the association whose type is compatible with the
   controlling expression's (C11 6.5.1.1): long long is another type than
   long, char than signed char, a function's parameters count. */
#include <stdio.h>
static int own(int x) { return x; }
struct Node { int value; };
struct Leaf { int value; };
static int asLong(long x) { return (int)x + 1; }
static int asLongLong(long long x) { return (int)x + 2; }
#define SIZE(x) _Generic((x), long: asLong, long long: asLongLong)(x)
int main(void) {
    const int fixed = 1; int list[3] = { 1, 2, 3 };
    long long ll = 10; long l = 20; char c = 0; signed char sc = 0; unsigned char uc = 0;
    int (*function)(int) = own;
    struct Node node = { 5 };
    printf("%d %d %d\n", _Generic(fixed, int: 1, default: 2), _Generic(list, char *: 2, int *: 1), _Generic(node, struct Leaf: 1, struct Node: 2));
    printf("%d %d %d %d\n", _Generic(ll, long: 1, long long: 2), _Generic(l, long long: 2, long: 1), _Generic(&ll, long *: 1, default: 2), _Generic(ll, long: 1, default: 2));
    printf("%d %d %d\n", _Generic(c, signed char: 1, unsigned char: 2, char: 3), _Generic(sc, char: 3, signed char: 1), _Generic(uc, char: 3, unsigned char: 2));
    printf("%d %d\n", _Generic(own, int (*)(long): 1, int (*)(int): 2), _Generic(function, long (*)(int): 1, int (*)(int): 2));
    printf("%d %d\n", _Generic(1ull, unsigned long: 1, unsigned long long: 2), _Generic("x", signed char *: 1, char *: 2));
    printf("%d %d\n", SIZE(ll), SIZE(l));
    return 0;
}

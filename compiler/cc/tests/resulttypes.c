/* The type of an arithmetic expression after the integer promotions and
   the usual arithmetic conversions (C11 6.3.1.8), and of a conditional
   (6.5.15): long long ranks above long, two chars give an int, a pointer
   to void wins, a null pointer constant takes the other's type. */
#include <stddef.h>
#include <stdio.h>
#define KIND(e) _Generic((e), char: "char", signed char: "schar", unsigned char: "uchar", short: "short", \
    int: "int", unsigned: "unsigned", long: "long", unsigned long: "ulong", long long: "llong", \
    unsigned long long: "ullong", float: "float", double: "double", char *: "char *", \
    int *: "int *", void *: "void *", default: "other")
struct Point { int x, y; };
int main(void) {
    volatile int yes = 1;
    long long ll = -1; unsigned long ul = 1; long l = 1; unsigned long long ull = 1; unsigned u = 1; int i = 1;
    const long long cll = 1;
    char c1 = 'a', c2 = 'b'; signed char sc = -1; unsigned char uc = 200; short s = -2; float f = 1; double d = 1;
    char *text = &c1; int *number = &i; void *any = &i;
    struct Point p = { 1, 2 }, q = { 3, 4 };
    printf("%s %s %s %s\n", KIND(ll + ul), KIND(ul * ll), KIND(l + ll), KIND(ull - l));
    printf("%s %s %s %s\n", KIND(ll + u), KIND(l + u), KIND(cll + ul), KIND(-cll));
    printf("%s %s %s %s\n", KIND(yes ? ll : ul), KIND(yes ? l : ll), KIND(yes ? l : l), KIND(yes ? u : i));
    printf("%s %s %s %s %s\n", KIND(yes ? c1 : c2), KIND(yes ? c1 : sc), KIND(yes ? uc : uc), KIND(yes ? s : s), KIND(yes ? f : f));
    printf("%d %d %d %d\n", (int)sizeof(yes ? c1 : c2), (int)sizeof(yes ? s : s), (int)sizeof(yes ? uc : sc), (int)sizeof(yes ? f : d));
    printf("%s %s %s\n", KIND(yes ? number : any), KIND(yes ? any : number), KIND(yes ? text : text));
    printf("%s %s %s %s\n", KIND(yes ? number : (void *)0), KIND(yes ? (void *)0 : number), KIND(yes ? 0 : number), KIND(yes ? NULL : text));
    printf("%d %d\n", (int)sizeof(*(yes ? (void *)((long)3 * 0L) : (int *)8)), (yes ? NULL : &p) == NULL);
    printf("%d %d %d\n", (yes ? p : q).x, (yes ? uc : sc) << 1, (yes ? c1 : c2) * 300);
    printf("%d %d\n", (ll + ul) == 0, (yes ? ll : ul) > 0);
    return 0;
}

// The initializer of an array of unknown length is read twice, once to
// count its elements: only the second reading's temporaries exist.
#include <cstdio>

static int live;
struct L {
    int n;
    L(int k) : n(k) { live++; printf("+%d ", n); }
    L(const L &o) : n(o.n + 100) { live++; printf("c%d ", n); }
    ~L() { live--; printf("-%d ", n); }
};
struct S { int a; const char *s; };

int main() {
    int arr[] = {L(1).n, L(2).n};
    printf("%d | %d\n", arr[1], live);
    S t[] = {{L(3).n, "x"}, {L(4).n, "y"}};
    printf("%d | %d\n", t[1].a, live);
    int m[][2] = {{L(1).n, 2}, {3, L(4).n}};
    printf("%d | %d\n", m[1][1], live);
    static int st[] = {L(7).n};
    printf("%d | %d\n", st[0], live);
    for (int a[] = {L(1).n}, i = 0; i < a[0]; i++) printf("it ");
    printf("| %d\n", live);
    { L l[] = {L(5), L(6)}; printf("| %d\n", live); }
    printf("| %d\n", live);
}

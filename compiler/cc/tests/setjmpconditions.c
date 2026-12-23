// setjmp in the other forms C allows it in (C11 7.13.1.1p4): a
// controlling expression, compared or negated, and a statement of its
// own. The second return finds the function's locals as they were: a
// volatile one with the value set since, one not changed since with its
// own (what was made between the two returns went into the frame's place
// of one that only the second return reads).
#include <setjmp.h>
#include <stdio.h>

static jmp_buf buf;
static int guard;
__attribute__((noinline)) static int id(int x) { return x; }
__attribute__((noinline)) static void leave(int v) { longjmp(buf, v); }

static int direct(void) {
    volatile int n = 0;
    if (setjmp(buf) == 0) {
        n = 1;
        longjmp(buf, 1);
    }
    return n;
}

static int counted(void) {
    volatile int tries = 0;
    setjmp(buf);
    tries = tries + 1;
    if (tries < 3 && ++guard < 10) longjmp(buf, 1);
    return tries;
}

// Values the first return's path has no use for, more than the registers
// a call keeps, and others made on that path.
__attribute__((noinline)) static int kept(int n) {
    int a = id(n), b = id(n + 1), c = id(n + 2), d = id(n + 3), e = id(n + 4), f = id(n + 5), g = id(n + 6), h = id(n + 7);
    if (setjmp(buf)) return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8;
    int k = id(101), l = id(102), m = id(103), o = id(104), p = id(105), q = id(106), r = id(107), s = id(108);
    int t = id(201), u = id(202), v = id(203), w = id(204), x = id(205), y = id(206);
    printf("%d\n", id(k) + id(l) + id(m) + id(o) + id(p) + id(q) + id(r) + id(s) + id(t) + id(u) + id(v) + id(w) + id(x) + id(y));
    leave(k + t);
    return 0;
}

static double keptReals(double x, double y) {
    double a = id(x) * 0.5, b = id(y) * 0.25, c = a + b, d = a - b;
    while (setjmp(buf) == 0) {
        double e = id(7) * 1.5, f = id(8) * 2.5, g = id(9) * 3.5, h = id(10) * 4.5;
        printf("%g %g\n", id(1) + e + f, id(2) + g * h);
        leave(3);
    }
    return a * 1000 + b * 100 + c * 10 + d;
}

int main(void) {
    printf("direct %d\n", direct());
    printf("counted %d\n", counted());
    printf("kept %d\n", kept(1));
    printf("kept %g\n", keptReals(4, 8));
    return 0;
}

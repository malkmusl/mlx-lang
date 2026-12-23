// setjmp's value compared with a constant other than 0, negated, chosen
// from and assigned after all that: when it returns again, the words the
// expression had pushed before the call are written over by the calls
// made since, so nothing it needs may be there.
#include <setjmp.h>
#include <stdio.h>

static jmp_buf a, b;
static void hop(int n) { longjmp(a, n); }

static int below(int k) {
    volatile int i = 0;
    int keep = k + 7;
    while (setjmp(a) < 3) {
        i++;
        if (i > 5) break;
        hop(i);
    }
    return i * 100 + keep;
}
static int equal(int k) {
    volatile int n = 0;
    int keep = k * 5;
    if (setjmp(a) == 2) return n * 1000 + keep;
    n = n + 1;
    hop(n);
    return -1;
}
static int chosen(int k) {
    volatile int c = 1;
    int keep = k;
    int r = setjmp(a) ? 1 : 0;
    if (!r) {
        c = 8;
        hop(1);
    }
    return c * 10 + keep + r;
}
static int assigned(int k) {
    volatile int c = 1;
    int keep = k * 3;
    _Bool first = setjmp(a) == 0, again;
    if (first) {
        c = 5;
        hop(4);
    }
    again = !setjmp(a);
    if (again) hop(1);
    return c * 100 + keep + first * 10 + again;
}
static int nested(int k) {
    volatile int r = 0;
    int keep = k ^ 0x55;
    if (setjmp(a) == 0) {
        if (setjmp(b) == 0) {
            r = 1;
            longjmp(b, 1);
        } else {
            r += 2;
            longjmp(a, 1);
        }
    } else r += 4;
    return r * 1000 + keep;
}
static int after(int k) {
    volatile int z = 1;
    int keep = k * 9;
    if (z = 2, setjmp(a)) return z * 100 + keep;
    z = 3;
    hop(1);
    return 0;
}
static double looped(double d) {
    double e = d * 2, f = d * 3;
    volatile int c = 0;
    for (; !setjmp(a) || c < 3;) {
        c++;
        hop(1);
    }
    return e + f + c;
}

int main(void) {
    for (int i = 1; i < 4; i++) printf("%d %d %d %d %d %d %g\n", below(i), equal(i), chosen(i), assigned(i), nested(i), after(i), looped(i));
    return 0;
}

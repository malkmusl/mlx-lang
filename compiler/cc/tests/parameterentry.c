// A parameter kept in a register lives there from the function's entry:
// the back end moves every parameter into its register before the first
// instruction, so a store that stands between the parameters (an earlier
// parameter's value into its local) may not write that register. With a
// local whose first value nothing reads (the parameter is set again
// before it is read: `limit = 100` after a loop), the register pass took
// the local for free until then, gave it the register of a later
// parameter, and the loop read the earlier parameter in the later one's
// place: a callee-saved register across a call, r10 with no call, xmm8
// for doubles.
#include <stdio.h>

typedef struct { long long q; } Word;
typedef struct { double d; } Real;
typedef struct { long long a, b; } Pair;

__attribute__((noinline)) static void nop(void) { }

// A struct's word read in a loop, the parameter before it set after the
// loop, then a call (the local lives in a callee-saved register).
__attribute__((noinline)) static long long word_then_call(long long sum, long long limit, Word step) {
    for (int i = 0; i < 2; i++) sum += step.q < 1000 ? 3 : step.q;
    limit = 100;
    nop();
    return sum + limit;
}

// The same with a plain integer.
__attribute__((noinline)) static long long scalar_then_call(long long sum, long long limit, long long step) {
    for (int i = 0; i < 2; i++) sum += step < 1000 ? 3 : step;
    limit = 100;
    nop();
    return sum + limit;
}

// No call: the parameter read most takes the first caller-saved register.
__attribute__((noinline)) static long long scalar_leaf(long long sum, long long limit, long long step, int high) {
    for (int i = 0; i < 2; i++) sum += step + (step >> 1) + (step & 7) + (step < 1000 ? 3 : step);
    if (high) limit = 100; else limit = 200;
    return sum + limit;
}

// Doubles, in the float registers kept for values.
__attribute__((noinline)) static double real_leaf(double sum, double limit, double step, int high) {
    for (int i = 0; i < 2; i++) sum += step + step * 0.5 + (step < 1000.0 ? 3.0 : step) + step * 0.25;
    if (high) limit = 100.0; else limit = 200.0;
    return sum + limit;
}

__attribute__((noinline)) static double real_member_leaf(double sum, double limit, Real step, int high) {
    for (int i = 0; i < 2; i++) sum += step.d + step.d * 0.5 + (step.d < 1000.0 ? 3.0 : step.d) + step.d * 0.25;
    if (high) limit = 100.0; else limit = 200.0;
    return sum + limit;
}

// Several parameters set again before they are read, between two loops
// that read the ones after them; the sixth integer and the structs' words
// come after.
__attribute__((noinline)) static long long many(long long a, long long b, long long c, long long d, long long e, long long f, Word g, Pair h) {
    for (int i = 0; i < 3; i++) a += (g.q < 1000 ? 3 : g.q) + (h.a < 10 ? 1 : h.b) + e + f;
    b = 100; c = 200; d = 300;
    nop();
    for (int i = 0; i < 3; i++) a += b + c + d + h.a;
    return a;
}

// The first parameter set again, the second read in the loop; a pointer
// and what it points at.
__attribute__((noinline)) static long long first_set(long long count, const long long *values, long long bias) {
    long long sum = 0;
    for (int i = 0; i < 4; i++) sum += values[i] < bias ? values[i] : bias;
    count = sum & 3;
    nop();
    for (int i = 0; i < count; i++) sum += values[i] + bias;
    return sum * 10 + count;
}

// Set on one path only: the value that came in is read on the other.
__attribute__((noinline)) static long long set_on_a_path(long long sum, long long limit, Word step) {
    for (int i = 0; i < 2; i++) sum += step.q < 1000 ? 3 : step.q;
    if (sum > 5000) limit = 100;
    nop();
    return sum + limit;
}

int main(void) {
    Word w; Real r; Pair p;
    w.q = 5000; printf("%lld\n", word_then_call(1, 20, w));
    w.q = 30;   printf("%lld\n", word_then_call(1, 20, w));
    w.q = 7000; printf("%lld\n", word_then_call(1, 2000, w));
    printf("%lld %lld\n", scalar_then_call(1, 20, 5000), scalar_then_call(1, 20, 30));
    printf("%lld %lld\n", scalar_leaf(1, 20, 5000, 1), scalar_leaf(1, 20, 30, 0));
    printf("%g %g\n", real_leaf(1.0, 20.0, 5000.0, 1), real_leaf(1.0, 20.0, 30.0, 0));
    r.d = 5000.0; printf("%g\n", real_member_leaf(1.0, 20.0, r, 1));
    r.d = 30.0;   printf("%g\n", real_member_leaf(1.0, 20.0, r, 0));
    w.q = 7000; p.a = 55; p.b = 66; printf("%lld\n", many(1, 2, 3, 4, 5, 6, w, p));
    w.q = 7; p.a = 5; p.b = 9;      printf("%lld\n", many(1, 2, 3, 4, 5, 6, w, p));
    long long values[4] = {11, 500, 42, 7};
    printf("%lld %lld\n", first_set(9, values, 100), first_set(9, values, 10));
    w.q = 5000; printf("%lld\n", set_on_a_path(1, 20, w));
    w.q = 30;   printf("%lld\n", set_on_a_path(1, 20, w));
    return 0;
}

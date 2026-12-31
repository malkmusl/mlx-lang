// Values that live over calls: on ways seldom taken they are stored and
// loaded round the call, and the function saves no register for them;
// over a call every way has they are in a register the callee keeps
// (tools/check_fx_select.sh reads the code of the functions c_...).
#include <stdio.h>

typedef struct { float m[9]; int mask; } Matrix;
int slow_calls;

__attribute__((noinline)) int slow(const void *p, long n) { slow_calls++; return (int)(n * 3 + *(const int *)p); }

// Two calls the usual way goes round, five values over them.
long c_two_cold(Matrix *to, Matrix *a, Matrix *b, long more) {
    if (__builtin_expect(a->mask & 128, 0)) a->mask = slow(&a->mask, 1) & 127;
    if (__builtin_expect(b->mask & 128, 0)) b->mask = slow(&b->mask, more) & 127;
    to->m[0] = a->m[0] * b->m[0] + a->m[1] * b->m[3];
    to->m[1] = a->m[0] * b->m[1] + a->m[1] * b->m[4];
    to->mask = a->mask | b->mask;
    return more + to->mask;
}

// The same in a loop: neither.
long c_loop_cold(const int *p, long n, long k) {
    long sum = 0;
    for (long i = 0; i < n; i++) {
        if (__builtin_expect(p[i] < 0, 0)) sum += slow(p + i, k);
        sum += p[i] * k + (sum >> 3);
    }
    return sum;
}

// A call every way has, in a loop: registers the callee keeps.
long c_loop_usual(const int *p, long n, long k) {
    long sum = 0;
    for (long i = 0; i < n; i++) sum += slow(p + i, k) + p[i] * k;
    return sum;
}

// A value given on behind a call on one way only, named on both.
long c_one_way(long a, long b, const int *p) {
    long r = a ^ b;
    if (__builtin_expect(*p == 7, 0)) { r += slow(p, a); r ^= slow(p, b); r += a; }
    return r * a + b;
}

// The value the cold call gives is one of those that live on.
long c_result(const int *p, long a, long b, long c) {
    long v = *p;
    if (__builtin_expect(v > 1000, 0)) v = slow(p, a) + slow(p, c);
    return v * a + b * c + (v & c);
}

// More values than registers a call destroys, the call in the middle.
long c_many(const long *p, const int *q) {
    long a = p[0], b = p[1], c = p[2], d = p[3], e = p[4], f = p[5], g = p[6], h = p[7], i = p[8], j = p[9], k = p[10], l = p[11];
    if (__builtin_expect(a == b, 0)) c += slow(q, d);
    long r = a * b + c * d + e * f + g * h + i * j + k * l;
    if (__builtin_expect(r == e, 0)) r -= slow(q, k);
    return r ^ (a + c + e + g + i + k) ^ (b - d) ^ (f - h) ^ (j - l);
}

// The slow way does not come back: it may keep its own registers.
long c_apart(const int *p, long a, long b) {
    if (__builtin_expect(*p == 0, 0)) {
        long s = 0;
        for (int i = 0; i < 5; i++) s += slow(p, a + i) * b;
        return s + a;
    }
    return *p + a * b;
}

int main(void) {
    Matrix a = {{1, 2, 3, 4, 5, 6, 7, 8, 9}, 5}, b = {{2, 3, 4, 5, 6, 7, 8, 9, 10}, 200}, to = {{0}, 0};
    long r = 0;
    for (int i = 0; i < 4; i++) {
        r = r * 31 + c_two_cold(&to, &a, &b, i + 9);
        if (i == 1) a.mask = 129;
        if (i == 2) { a.mask = 255; b.mask = 128; }
        printf("%ld %g %g %d %d %d\n", r, to.m[0], to.m[1], to.mask, a.mask, b.mask);
    }
    int p[12] = {3, -1, 7, 1001, 0, -90, 12, 13, 1000, 5, -6, 2000};
    long q[12] = {4, 4, 9, 1, 2, 3, 8, 11, 6, 5, 21, 17};
    printf("%ld %ld\n", c_loop_cold(p, 12, 5), c_loop_usual(p, 12, -4));
    for (int i = 0; i < 12; i++) {
        q[i % 5] += i;
        if (i == 7) q[1] = q[0];
        printf("%ld %ld %ld %ld\n", c_one_way(i, 100 - i, p + i), c_result(p + i, i, 7, 9 - i), c_many(q, p + i), c_apart(p + i, i, 3));
    }
    printf("%d\n", slow_calls);
    return 0;
}

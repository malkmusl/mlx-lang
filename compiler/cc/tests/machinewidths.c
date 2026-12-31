// Values read at two widths, for the fast back end's selection
// (docs/internals/fast-backend.md): what a 32-bit instruction made has
// zeros above, which the operand of its sum, shift or change in memory
// need not have; and a sum with a load in it that several addresses read.
int printf(const char *, ...);
__attribute__((noinline)) void u1(unsigned long *p) { *p = (unsigned)(*p + 5); }
__attribute__((noinline)) void u2(unsigned long *p) { *p = (unsigned)(*p ^ 0x55); }
__attribute__((noinline)) void u3(unsigned long *p) { *p = (unsigned)(-*p); }
__attribute__((noinline)) void u4(unsigned long *p) { *p = (unsigned)(*p << 3); }
__attribute__((noinline)) void u5(unsigned long *p, unsigned long v) { *p = (unsigned)(*p + v); }
__attribute__((noinline)) void u6(unsigned long *p) { *p = (unsigned)(*p >> 3); }
__attribute__((noinline)) unsigned long s1(unsigned long a, unsigned long b) { return (unsigned)(a << 2) + b + (a ^ b); }
__attribute__((noinline)) unsigned long s2(unsigned long a, unsigned long b) { return (unsigned)(a - 200) + b + (a ^ b); }
__attribute__((noinline)) unsigned long s3(unsigned long a, unsigned long b) { return (unsigned)(a + b) + b + (a ^ b); }
__attribute__((noinline)) unsigned char s4(unsigned char *p, unsigned long a, unsigned long *o) { *o = a; return p[(unsigned)(a - 7)]; }
__attribute__((noinline)) unsigned long s5(unsigned long *p, unsigned long a, unsigned long *o) { *o = a; return p[(unsigned)(a << 1)]; }
__attribute__((noinline)) unsigned long s6(unsigned long a, unsigned long b) { return ((unsigned long)(unsigned)(a + 3) << 2) + b + (a ^ b); }
__attribute__((noinline)) unsigned long s7(unsigned long a, unsigned long b) { return (unsigned)(a - 1) * 9ul + (a ^ b); }
__attribute__((noinline)) int c1(unsigned long a, unsigned long *o) { *o = a; return (unsigned)(a - 1) == 0xFFFFFFFFul; }
__attribute__((noinline)) int c2(unsigned long a, unsigned long *o) { *o = a; return (unsigned)(a - 1) < 5000000000ul && (unsigned long)(unsigned)(a - 9) > *o; }
// p's own sum may read *at where it is only if no address has taken p
// apart and asks for *at.
__attribute__((noinline)) unsigned shared(const unsigned char *base, const long *at, int n) {
    const unsigned char *p = base + *at;
    unsigned sum = p[0];
    for (int i = 0; i < n; i++) sum = sum * 3 + p[i & 3];
    return sum + p[5];
}
__attribute__((noinline)) unsigned later(unsigned char *base, const long *at, int n) {
    unsigned char *p = base + *at;
    unsigned sum = 0;
    for (int i = 0; i < n; i++) sum = sum * 5 + p[i & 1];
    p[2] = (unsigned char)n;
    return sum;
}
// b & 2 lives across the call, b is read again behind the test: the frame
// made there does not let the one stand in the other's register.
__attribute__((noinline)) unsigned long callee(unsigned char *p, unsigned long v) { p[1] ^= (unsigned char)v; return p[0] * 3 + (v >> 3); }
__attribute__((noinline)) unsigned long parameter(unsigned char *p, unsigned long *q, unsigned long b) {
    unsigned long kept = b & 2;
    if (*q <= 200) return 0;
    *q ^= b & 0xFFFFFFFF;
    unsigned long r = callee(p, 2);
    return r * 7 + (kept ^ r) * 7;
}
// A 64-bit constant of which half is read on one side.
__attribute__((noinline)) unsigned long half(unsigned long a, int k) { unsigned long c = k ? 0xFFFFFFFFFFFFFFF0ul : 7ul; return (unsigned)c + a + (c ^ a); }
int main(void) {
    unsigned long v[6] = {0x1122334455667788ul, 0x11223344FFFFFFFEul, 0x1ul, 0xFFFFFFFFFFFFFFF0ul, 0x80000000ul, 0};
    for (int i = 0; i < 6; i++) {
        unsigned long a = v[i], t;
        t = a; u1(&t); printf("%lx ", t); t = a; u2(&t); printf("%lx ", t); t = a; u3(&t); printf("%lx ", t); t = a; u4(&t); printf("%lx ", t); t = a; u5(&t, a); printf("%lx ", t); t = a; u6(&t); printf("%lx\n", t);
        for (int j = 0; j < 6; j++) printf("%lx %lx %lx %lx %lx\n", s1(a, v[j]), s2(a, v[j]), s3(a, v[j]), s6(a, v[j]), s7(a, v[j]));
        printf("%d %d\n", c1(a, &t), c2(a, &t));
    }
    unsigned char text[] = "0123456789"; unsigned long words[8] = {1, 2, 3, 4, 5, 6, 7, 8}, o;
    printf("%c %c %lu %lu\n", s4(text, 9, &o), s4(text, 0x500000009ul, &o), s5(words, 3, &o), s5(words, 0x180000002ul, &o));
    long at = 2;
    printf("%u %u %c\n", shared(text, &at, 5), later(text, &at, 3), text[4] + '0');
    unsigned long one = parameter(text, &words[7], 7);
    words[7] = 1000;
    unsigned long two = parameter(text, &words[7], 0x100000007ul);
    printf("%lu %lu %lu\n", one, two, words[7]);
    printf("%lx %lx\n", half(v[0], 1), half(v[1], 0));
    return 0;
}

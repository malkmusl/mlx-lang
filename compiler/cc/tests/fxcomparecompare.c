/* The result of a float comparison compared again as an integer: the
   fast back end gave the comparison its operands' type on the way back,
   and the branch then compared the integers as floats. */
int printf(const char *, ...);

__attribute__((noinline)) static unsigned long above(unsigned long a, unsigned char b, unsigned long c) {
    return (long)a > (long)((float)(int)b < (float)(int)a) ? a / 1000ul : (unsigned)c;
}
__attribute__((noinline)) static int same(double a, double b, long c) {
    if ((a < b) == c) return 1;
    return 0;
}
__attribute__((noinline)) static int both(double a, double b, double c) {
    if ((a < b) == (b < c)) return 1;
    return (a <= b) < (b != c) ? 2 : 3;
}

int main(void) {
    static const long values[] = {0, 1, 5, 0x7FFFFFFF, -1, -1000, 0x100000000l, 0x7FF8000000000000l};
    for (int i = 0; i < 8; i++) {
        for (int j = 0; j < 3; j++) printf("%lx ", above(values[i], values[j], 77));
        printf("%d %d %d\n", same(1.0, 2.0, values[i]), same(2.0, 1.0, values[i]), both(i & 1, i & 2, i & 4));
    }
    return 0;
}

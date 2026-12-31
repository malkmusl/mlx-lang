// Sums that stop at the ends of an int, as a layout unit's do: a value
// beyond them is the exception, so the fast back end asks with a branch
// (passes/limits.mlx); a clamp to narrower ends stays a choice.
#include <limits.h>
#include <stdio.h>

#define APART __attribute__((noinline))

static inline int held(long x) { return x > INT_MAX ? INT_MAX : x < INT_MIN ? INT_MIN : (int)x; }
static inline int held_below_first(long x) { return x < INT_MIN ? INT_MIN : x > INT_MAX ? INT_MAX : (int)x; }
static inline int held_in_turn(long x) { if (x >= INT_MAX) return INT_MAX; if (x <= INT_MIN) return INT_MIN; return (int)x; }

APART int l_sum(int a, int b) { return held((long)a + b); }
APART int l_sum_other(int a, int b) { return held_below_first((long)a + b); }
APART int l_sum_turn(int a, int b) { return held_in_turn((long)a + b); }
APART long l_long(long x) { return x > INT_MAX ? INT_MAX : x < INT_MIN ? INT_MIN : x; }
APART int l_run(const int *p, int n, int *highest) {
    int sum = 0, top = INT_MIN;
    for (int i = 0; i < n; i++) { sum = held((long)sum + p[i]); if (held((long)sum - 5) > top) top = held((long)sum - 5); }
    *highest = top;
    return sum;
}
typedef struct { int x, y, w, h; } Box;
APART Box l_unite(Box a, Box b) {
    const int x = a.x < b.x ? a.x : b.x, y = a.y < b.y ? a.y : b.y;
    const int right = held((long)a.x + a.w) > held((long)b.x + b.w) ? held((long)a.x + a.w) : held((long)b.x + b.w);
    const int below = held((long)a.y + a.h) > held((long)b.y + b.h) ? held((long)a.y + a.h) : held((long)b.y + b.h);
    return (Box){x, y, held((long)right - x), held((long)below - y)};
}
APART int l_counted(int a, int b, int *beyond) { const long s = (long)a * b; const int over = s > INT_MAX; *beyond += over; return over ? INT_MAX : (int)s; }
APART int l_byte(int x) { return x > 255 ? 255 : x < 0 ? 0 : x; }
APART int l_unsigned(unsigned long x) { return x > INT_MAX ? INT_MAX : (int)x; }

int main(void) {
    static const int ends[] = {0, 1, -1, 7, INT_MAX, INT_MAX - 1, INT_MIN, INT_MIN + 1, 1 << 30, -(1 << 30), 12345, -54321};
    const int count = sizeof ends / sizeof *ends;
    unsigned sums[8] = {0};
    int beyond = 0;
    for (int i = 0; i < count; i++) {
        for (int k = 0; k < count; k++) {
            const int a = ends[i], b = ends[k];
            const long far = ((long)a << 7) + b;
            const Box box = l_unite((Box){a, b, b, a}, (Box){b, 3, ends[(i + k) % count], a});
            sums[0] = sums[0] * 31 + l_sum(a, b); sums[1] = sums[1] * 31 + l_sum_other(a, b); sums[2] = sums[2] * 31 + l_sum_turn(a, b);
            sums[3] = sums[3] * 31 + (unsigned)l_long(far) + (unsigned)(l_long(far) >> 32); sums[4] = sums[4] * 31 + (box.x ^ box.y * 3 ^ box.w * 5 ^ box.h * 7);
            sums[5] = sums[5] * 31 + l_counted(a, b, &beyond); sums[6] = sums[6] * 31 + l_byte(a) + l_byte(far); sums[7] = sums[7] * 31 + l_unsigned(far) + l_unsigned((unsigned)a);
        }
    }
    for (int i = 0; i < 8; i++) printf("%x ", sums[i]);
    printf("%d\n", beyond);
    int highest;
    for (int n = 0; n <= count; n++) { const int sum = l_run(ends, n, &highest); printf("%d %d ", sum, highest); }
    printf("\n%d %d %ld %ld\n", l_sum(INT_MAX, 1), l_sum(INT_MIN, -1), l_long(LONG_MIN), l_long((long)INT_MAX + 1));
    return 0;
}

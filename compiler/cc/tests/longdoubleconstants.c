// A long double object's constant initializer, of whatever arithmetic
// type and however made, is computed as at run time and stored as the
// 80 bits of a long double.
#include <stdio.h>
#include <string.h>
static const long double third = 1.0 / 3;
static const long double exactThird = 1.0L / 3;
static const long double twoPi = 2 * 3.14159265358979323846;
static const long double scale = 1 << 20;
static const long double least = -9223372036854775807 - 1;
static const long double most = 9223372036854775807;
static const long double all = 18446744073709551615ull;
static const long double fromFloat = 0.1f, fromDouble = 0.1, own = 0.1L;
static const long double sums[] = {0.1L + 0.2L, 1.0L - 0x1p-64L, 1e4000L * 1e-4000L, 1e4932L * 10, -(1.0L / 7), 3, 0.5f + 1};
static const long double chosen = 1.0L > 1.0 + 1e-18L ? 1 : 2.5L, taken = 4.0L * 2;
static const long double smallest = 3.6e-4951L, normal = 0x1p-16382L, half = 0x1p-16382L / 2;
static const long double whole = (long double)(int)3.99L, narrow = (float)0.1L, negative = -0.0L;
static const double back = 0.1L * 3, near = 1.0L + 0x1p-53L + 0x1p-60L;
static const float single = 1.0L + 0x1p-24L + 0x1p-60L, tiny = 0.1L;
struct Part { char c; long double v; int n; };
static const struct Part parts[] = {{1, 1 / 3.0, 2}, {3, 7u, 4}};
static const int compared = (1.0L / 3 < 1.0 / 3) + 2 * (0.1L == 0.1) + 4 * (0.5L == 0.5) + 8 * (0.1L != 0.1f) + 16 * (-1 <= 0.0L);
static const int truths = (1e-4940L ? 1 : 0) + (!0.0L ? 2 : 0) + (0.1L && -0.0L ? 4 : 0);
static void show(const char *name, long double v) {
    unsigned long long u[2] = {0, 0};
    memcpy(u, &v, 10);
    printf("%s %04llx %016llx\n", name, u[1], u[0]);
}
int main(void) {
    volatile int twenty = 20;
    volatile double pi = 3.14159265358979323846, one = 1;
    volatile long double tenth = 0.1L, fifth = 0.2L, seven = 7;
    static long double local = 5.0 / 3;
    show("third", third); show("exact", exactThird); show("twoPi", twoPi); show("scale", scale);
    show("least", least); show("most", most); show("all", all);
    show("float", fromFloat); show("double", fromDouble); show("own", own);
    for (int i = 0; i < (int)(sizeof sums / sizeof *sums); i++) show("sum", sums[i]);
    show("chosen", chosen); show("taken", taken); show("smallest", smallest); show("normal", normal); show("half", half);
    show("whole", whole); show("narrow", narrow); show("negative", negative); show("local", local);
    show("part", parts[0].v); show("part", parts[1].v);
    printf("%a %a %a %a %d %d\n", back, near, single, tiny, compared, truths);
    printf("%d %d %d %d\n", (long double)(1 << twenty) == scale, (long double)(2 * pi) == twoPi, (long double)(one / 3) == third, tenth + fifth == sums[0]);
    printf("%d %d\n", -(1 / seven) == sums[4], parts[0].c + parts[0].n + parts[1].c + parts[1].n);
    return 0;
}

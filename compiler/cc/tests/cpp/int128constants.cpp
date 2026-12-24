// Integers of 128 bits in C++'s constant expressions: constexpr
// variables, functions, class members and template arguments whose value
// depends on the high word.
#include <stdio.h>
#include <stdint.h>
typedef unsigned __int128 u128;
typedef __int128 i128;
typedef unsigned long long ull;
template <int N> struct Value { static int get() { return N; } };
template <bool B> const char *which() { if constexpr (B) return "yes"; else return "no"; }
struct ExactTime {
    static constexpr ull nsPerDay = 86400000000000ULL;
    static constexpr ull maxHigh = (ull)(((u128)nsPerDay * 100000000) >> 64);
    static constexpr i128 most = (i128)nsPerDay * 100000000;
    static const bool beyond = most > (i128)INT64_MAX;
};
constexpr ull mulHigh(ull a, ull b) { return (ull)(((u128)a * b) >> 64); }
constexpr u128 power(u128 base, unsigned n) {
    u128 result = 1;
    for (; n; n--) result *= base;
    return result;
}
constexpr int digits(u128 x) { int n = 0; while (x) { x /= 10; n++; } return n; }
constexpr i128 middle(const i128 &a, const i128 &b) { return a + (b - a) / 2; }
constexpr void halve(u128 &x) { x >>= 1; }
constexpr u128 halved(u128 x) { halve(x); halve(x); return x++; }
constexpr double ratio(i128 a, i128 b) { return (double)a / (double)b; }
struct Wide {
    u128 value; int tag;
    constexpr Wide(ull high, ull low) : value((u128)high << 64 | low), tag(7) {}
    constexpr bool operator<(const Wide &o) const { return value < o.value; }
    constexpr ull high() const { return (ull)(value >> 64); }
    constexpr explicit operator bool() const { return value != 0; }
};
constexpr ull shifted = (ull)((u128)32 >> 64);
static const ull third = (ull)(((u128)1 << 64) / 3);
static const bool above = ((u128)1 << 64) > 5;
enum class Kind { Shifted = (int)((u128)32 >> 64), High = (int)mulHigh(1ull << 63, 6) };
static char bound[(int)((u128)32 >> 64) + 1];
constexpr u128 all = ~(u128)0;
constexpr Wide small(1, 2), large(3, 4);
constexpr u128 table[] = { 1, (u128)1 << 64, all };
static_assert(digits(all) == 39 && digits((u128)1 << 64) == 20);
static_assert(small < large && !(large < small) && large.high() == 3 && large.tag == 7 && small);
static_assert(table[1] >> 64 == 1 && table[2] == all && (int)(table[1] >> 63) == 2);
static_assert(ExactTime::beyond && middle(-((i128)1 << 100), (i128)1 << 101) == (i128)1 << 99);
static_assert(halved((u128)1 << 66) == (u128)1 << 64 && ratio((i128)3 << 100, (i128)1 << 101) == 1.5);
static void show(u128 x) { printf("%016llx%016llx\n", (ull)(x >> 64), (ull)x); }
int main() {
    printf("%llx %llx %llx %d %d %d %d %d\n", ExactTime::maxHigh, shifted, third, above, (int)Kind::Shifted, (int)Kind::High, Value<(int)((u128)32 >> 64)>::get(), (int)sizeof bound);
    constexpr u128 local = power(10, 30);
    const i128 other = (i128)local * -3;
    constexpr auto deduced = (u128)5 << 64;
    static constexpr u128 fixed = power(3, 70) + 1;
    char sized[(int)(deduced >> 64)];
    show(local), show((u128)other), show(deduced), show(fixed), show(power(7, 40));
    printf("%d %s %s %d\n", (int)sizeof sized, which<(deduced > 5)>(), which<(bool)(other > 0)>(), Value<digits(local)>::get());
    volatile ull day = ExactTime::nsPerDay;
    printf("%llx %d %g\n", mulHigh(day, 100000000), digits((u128)day * day), ratio(day, 2));
    return 0;
}

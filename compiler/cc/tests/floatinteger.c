// A floating constant converted to an integer keeps its integer part
// exactly (C11 6.3.1.4): 2^63 and above for an unsigned type, all 64
// bits of a long double's mantissa.
#include <stdio.h>
typedef unsigned long long ull;
static const ull tenTo19 = (ull)1e19;
static const ull nearTop = (ull)18446744073709549568.0;
static const ull twoTo63 = 9223372036854775808.0;
static const ull top = (ull)18446744073709551615.0L;
static const long long most = (long long)9223372036854775807.0L;
static const long long least = (long long)-9223372036854775808.0L;
static const long long odd = 9007199254740993.0L;
static const ull oddTop = 9223372036854775809.0L;
static const unsigned int low = 4294967295.9L;
static const int minus = -2147483648.75L, part = -1.99L, none = 0.9999999999999999999L;
static const signed char small = -127.5L;
static const ull floats = (ull)1.8e19f;
static const _Bool some = 1e-4950L, zero = -0.0L;
enum { Limit = (int)2147483647.9999999999L, Rounded = (int)(0.5L + 2.5L) };
static char room[(int)16777217.0L == 16777217 ? 3 : 5];
int main(void) {
    volatile double d = 1e19;
    volatile long double ld = 9223372036854775807.0L, o = 9007199254740993.0L;
    printf("%llx %llx %llx %llx %llx %llx\n", tenTo19, nearTop, twoTo63, top, (ull)most, (ull)least);
    printf("%lld %llu %u %d %d %d %d\n", odd, oddTop, low, minus, part, none, small);
    printf("%llu %d %d %d %d %d\n", floats, some, zero, Limit, Rounded, (int)sizeof room);
    printf("%d %d %d\n", (ull)d == tenTo19, (long long)ld == most, (long long)o == odd);
    switch (odd == 9007199254740993 ? 1 : 0) { case (int)1.5L: printf("one\n"); break; default: printf("other\n"); }
    return 0;
}

/* Arithmetic on unsigned int wraps at 32 bits (C11 6.2.5p9) in a constant
   expression too, before a wider type takes the result: in initializers
   with static storage, case labels, array bounds and bit-field widths. */
#include <stdio.h>
static const long minusOne = 1u - 2;
static const long carry = 0xffffffffu + 1;
static const unsigned long long allOnes = -1u;
static const double asDouble = 0u - 1;
static const float asFloat = -2u;
static const long doubled = 0x80000000u * 2;
static const long product = 100000u * 100000u;
static const long shifted = (1u << 31) << 1;
static const long inverted = ~0u + 2;
static const long chosen = 1 ? -1 : 0u;
static const long table[] = { 0xdeadbeefu + 0xcafebabeu, (long)(0u - 1), (0u - 1) / 2, (0u - 7) % 10, (5u - 6) >> 28 };
static const int compared[] = { (0u - 1) > 0, (1u - 2) + 1 == 0, 0xffffffffu + 1 == 0, -1 < 0u, (0u - 1) / 0xffff };
struct Narrow { unsigned value : (0u - 1) >> 28; };
char room[(0xffffffffu + 11) * 2];
int numbers[3] = { [0xffffffffu + 3] = 9 };
static int kind(long x) {
    switch (x) {
    case 1u - 2: return 1;
    case 0xffffffffu + 5: return 2;
    case 0x80000000u * 2 + 9: return 3;
    default: return 4;
    }
}
static int narrowKind(int x) {
    switch (x) {
    case 0u - 3: return 1;
    case 0xfffffff0: return 2;
    default: return 3;
    }
}
static int byteKind(unsigned char x) {
    switch (x) {
    case 255: return 1;
    case (unsigned char)-2: return 2;
    default: return 3;
    }
}
static long local(long x) {
    static const long k = 0xffffffffu + 1;
    return x + k;
}
int main(void) {
    volatile unsigned one = 1, big = 0xffffffffu;
    struct Narrow narrow = { 0xff };
    printf("%ld %ld %llu %.0f %.0f %ld\n", minusOne, carry, allOnes, asDouble, asFloat, doubled);
    printf("%ld %ld %ld %ld\n", product, shifted, inverted, chosen);
    printf("%ld %ld %ld %ld %ld\n", table[0], table[1], table[2], table[3], table[4]);
    printf("%d %d %d %d %d\n", compared[0], compared[1], compared[2], compared[3], compared[4]);
    printf("%d %d %d\n", narrow.value, (int)sizeof room, numbers[2]);
    printf("%d %d %d %d\n", kind(4294967295L), kind(4), kind(9), kind(-1));
    printf("%d %d %d\n", narrowKind(-3), narrowKind(-16), narrowKind(0));
    printf("%d %d %d %ld\n", byteKind(255), byteKind(254), byteKind(0), local(5));
    printf("%ld %ld %llu %.0f\n", (long)(one - 2), (long)(big + 1), (unsigned long long)-one, (double)(0u - one));
    return 0;
}

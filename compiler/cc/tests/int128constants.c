// Constant expressions with operands of 128 bits: computed in 128 bits,
// whatever the width of the result (enumerators, array sizes, case
// labels, static initializers, conversions to and from floating types).
#include <stdio.h>
typedef unsigned __int128 u128;
typedef __int128 i128;
typedef unsigned long long ull;
enum { SHIFTED = (int)((u128)32 >> 64), HIGH = (int)(((u128)86400000000000ull * 100000000) >> 64), BELOW = (i128)-1 < 0, ABOVE = (u128)-1 > 5 };
static char sized[(int)(((u128)1 << 65) >> 63)];
static const ull third = (ull)(((u128)1 << 64) / 3), rest = (ull)(((u128)1 << 64) % 1000);
static const int truths[] = { ((u128)1 << 64) ? 1 : 2, !((u128)1 << 100), ((u128)1 << 64) && 1, ((u128)1 << 64) > 5, ((u128)1 << 64) == 0, (_Bool)((u128)1 << 64) };
static const u128 product = (u128)0xffffffffffffffffull * 0xffffffffffffffffull;
static const u128 pattern = ((u128)0x0123456789abcdefull << 64) | 0xfedcba9876543210ull;
static const i128 quotient = -((i128)1 << 100) / 7, remainder_ = -((i128)1 << 100) % 7, shifted = (-(i128)1 << 100) >> 90;
static const i128 most = (i128)(((u128)1 << 127) - 1), least = -(i128)(((u128)1 << 127) - 1) - 1;
static const u128 flipped = ~(u128)0 ^ 255, chosen = 1 ? (u128)3 << 70 : 0;
static const double asDouble = (double)(((u128)1 << 100) + 1), negativeDouble = (double)-((i128)3 << 80);
static const float asFloat = (float)(((i128)1 << 53) + ((i128)1 << 29) + 1);
static const u128 fromDouble = (u128)0x1.8p100;
static const i128 fromNegative = (i128)-0x1.8p100;
struct pair { int first; u128 second; } pairs[2] = { { 1, (u128)5 << 64 }, { 2, 9 } };
static void show(const char *name, u128 x) { printf("%s %016llx%016llx\n", name, (ull)(x >> 64), (ull)x); }
static const char *name(int x) {
    switch (x) {
    case (int)((u128)3 << 64 >> 64): return "three";
    case (int)((u128)1 << 64 >> 62): return "four";
    }
    return "other";
}
int main(void) {
    printf("%d %d %d %d %d\n", SHIFTED, HIGH, BELOW, ABOVE, (int)sizeof sized);
    printf("%llx %llx %d%d%d%d%d%d\n", third, rest, truths[0], truths[1], truths[2], truths[3], truths[4], truths[5]);
    show("product", product), show("pattern", pattern), show("quotient", (u128)quotient), show("remainder", (u128)remainder_), show("shifted", (u128)shifted);
    show("most", (u128)most), show("least", (u128)least), show("flipped", flipped), show("chosen", chosen);
    show("fromDouble", fromDouble), show("fromNegative", (u128)fromNegative), show("pair", pairs[0].second), show("pair", pairs[1].second);
    printf("%a %a %a\n", asDouble, negativeDouble, asFloat);
    printf("%s %s %s\n", name(3), name(4), name(0));
    return 0;
}

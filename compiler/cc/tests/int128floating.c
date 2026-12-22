// Between integers of 128 bits (and _BitInt's of more) and the floating
// types: to long double with its 64 bits, to float and double rounded
// once, to nearest and a tie to even; from long double with all its bits.
#include <stdio.h>
#include <string.h>
typedef unsigned __int128 u128;
typedef __int128 i128;
typedef unsigned long long ull;
static void show(long double v) { ull m; unsigned short e; memcpy(&m, &v, 8); memcpy(&e, (char *)&v + 8, 2); printf("%04x%016llx ", e, m); }
__attribute__((noinline)) long double wide(i128 x) { return (long double)x; }
__attribute__((noinline)) long double uwide(u128 x) { return (long double)x; }
__attribute__((noinline)) double middle(u128 x) { return (double)x; }
__attribute__((noinline)) float narrow(i128 x) { return (float)x; }
__attribute__((noinline)) float unarrow(u128 x) { return (float)x; }
__attribute__((noinline)) i128 back(long double x) { return (i128)x; }
__attribute__((noinline)) u128 uback(long double x) { return (u128)x; }
__attribute__((noinline)) i128 fromDouble(double x) { return (i128)x; }
__attribute__((noinline)) u128 fromFloat(float x) { return (u128)x; }
static void show128(u128 x) { printf("%016llx%016llx\n", (ull)(x >> 64), (ull)x); }
int main(void) {
    u128 one = 1;
    show(wide(((i128)1 << 53) + 1)), show(uwide((one << 63) + 1)), show(wide(-(((i128)1 << 62) - 1))), puts("");
    show(uwide(~(ull)0)), show(uwide(one << 64)), show(uwide((one << 64) + 1)), show(uwide((one << 64) + 3)), puts("");
    show(uwide((one << 65) + 2)), show(uwide((one << 65) + 6)), show(uwide((one << 65) + 3)), show(uwide(~(u128)0)), puts("");
    show(wide(0)), show(wide(-1)), show(wide((i128)(one << 127))), show(wide((i128)(~(u128)0 >> 1))), puts("");
    printf("%a %a %a %a\n", middle((one << 100) + 1), middle((one << 100) + (one << 47)), middle((one << 100) + (one << 47) + 1), middle(~(u128)0));
    printf("%a %a %a\n", narrow(((i128)1 << 53) + ((i128)1 << 29) + 1), narrow(((i128)1 << 53) + ((i128)1 << 29)), narrow(-((i128)5 << 120)));
    printf("%a %a %a\n", unarrow(one << 127), unarrow((one << 100) + (one << 76) + 1), unarrow(~(u128)0));
    show128((u128)back(0x1.fffffffffffffffep100L)), show128((u128)back(-0x1.0000000000000002p90L)), show128(uback(0x1.fffffffffffffffep127L)), show128(uback(0x1.fffffffffffffffep63L));
    show128((u128)back(-0.99L)), show128((u128)back(-3.99L)), show128((u128)fromDouble(-0x1.8p126)), show128(fromFloat(0x1.fffffep127f)), show128(uback(uwide((one << 63) + 1)));
    long double mixed = 0.5L + (long double)((one << 62) + 1) * 2 - wide(1);
    show(mixed), puts("");
    return 0;
}

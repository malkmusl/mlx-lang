// __builtin_add_overflow, sub and mul with operands or results of 128
// bits: whether the exact result fits the result's type, a product's 256
// bits too, and a negative one in a wider unsigned type.
#include <stdio.h>
typedef unsigned __int128 u128;
typedef __int128 i128;
typedef unsigned long long ull;
__attribute__((noinline)) int smul(i128 a, i128 b, i128 *r) { return __builtin_mul_overflow(a, b, r); }
__attribute__((noinline)) int umul(u128 a, u128 b, u128 *r) { return __builtin_mul_overflow(a, b, r); }
__attribute__((noinline)) int mixed(i128 a, u128 b, i128 *r) { return __builtin_mul_overflow(a, b, r); }
__attribute__((noinline)) int narrow(u128 a, i128 b, long *r) { return __builtin_mul_overflow(a, b, r); }
__attribute__((noinline)) int sadd(i128 a, i128 b, i128 *r) { return __builtin_add_overflow(a, b, r); }
__attribute__((noinline)) int uadd(u128 a, u128 b, u128 *r) { return __builtin_add_overflow(a, b, r); }
__attribute__((noinline)) int usub(u128 a, u128 b, u128 *r) { return __builtin_sub_overflow(a, b, r); }
__attribute__((noinline)) int widened(int a, int b, u128 *r) { return __builtin_sub_overflow(a, b, r); }
static void show(int overflow, u128 r) { printf("%d %016llx%016llx\n", overflow, (ull)(r >> 64), (ull)r); }
int main(void) {
    i128 r, most = (i128)(~(u128)0 >> 1), least = -most - 1;
    u128 u;
    long l;
    int f;
    f = smul((i128)1 << 100, (i128)1 << 100, &r), show(f, (u128)r);
    f = smul((i128)1 << 62, (i128)1 << 62, &r), show(f, (u128)r);
    f = smul((i128)1 << 6, -((i128)1 << 126) - 1, &r), show(f, (u128)r);
    f = smul(least, -1, &r), show(f, (u128)r);
    f = smul(least, 1, &r), show(f, (u128)r);
    f = smul((i128)1 << 64, -((i128)1 << 63), &r), show(f, (u128)r);
    f = smul((i128)1 << 64, (i128)1 << 63, &r), show(f, (u128)r);
    f = umul(~(u128)0 - 1, ~(u128)0 - 1, &u), show(f, u);
    f = umul(~(u128)0, ~(u128)0, &u), show(f, u);
    f = umul(~(u128)0, 1, &u), show(f, u);
    f = umul((u128)1 << 100, (u128)1 << 30, &u), show(f, u);
    f = umul((u128)1 << 100, (u128)1 << 27, &u), show(f, u);
    f = mixed(-1, (u128)1 << 127, &r), show(f, (u128)r);
    f = mixed(1, (u128)1 << 127, &r), show(f, (u128)r);
    f = mixed(-1, ~(u128)0, &r), show(f, (u128)r);
    f = narrow((u128)1 << 32, -((i128)1 << 31), &l), show(f, (u128)l);
    f = narrow((u128)1 << 127, 2, &l), show(f, (u128)l);
    f = sadd(most, 1, &r), show(f, (u128)r);
    f = sadd(least, -1, &r), show(f, (u128)r);
    f = sadd(most, least, &r), show(f, (u128)r);
    f = uadd(~(u128)0, 1, &u), show(f, u);
    f = usub(0, 1, &u), show(f, u);
    f = widened(1, 2, &u), show(f, u);
    f = widened(2, 1, &u), show(f, u);
    return 0;
}

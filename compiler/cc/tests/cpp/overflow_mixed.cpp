// Epoch 112: __builtin_{add,sub,mul}_overflow over integers of up to 64
// bits whose types differ (WTF's Checked<T> of int times unsigned, of
// bytes and shorts) is computed exactly in 128 bits, inline: a product of
// two unsigned 64-bit values past 2^127, into a signed or an unsigned
// result, a negative result for an unsigned one.
#include <stdio.h>
template<typename A, typename B, typename R> __attribute__((noinline)) int mul(A a, B b, R* r) { return __builtin_mul_overflow(a, b, r); }
template<typename A, typename B, typename R> __attribute__((noinline)) int add(A a, B b, R* r) { return __builtin_add_overflow(a, b, r); }
template<typename A, typename B, typename R> __attribute__((noinline)) int sub(A a, B b, R* r) { return __builtin_sub_overflow(a, b, r); }
int main() {
    unsigned u; int i; unsigned short s; unsigned char c; long long l; unsigned long long q;
    int f[24]; int k = 0;
    f[k++] = mul(-3, 5u, &u); f[k++] = (int)u;
    f[k++] = mul(3, 5u, &u); f[k++] = (int)u;
    f[k++] = mul(70000, 70000u, &i); f[k++] = i;
    f[k++] = mul((unsigned short)300, (unsigned short)300, &s); f[k++] = s;
    f[k++] = mul((unsigned char)15, (unsigned char)17, &c); f[k++] = c;
    f[k++] = mul(0xffffffffffffffffull, 0xffffffffffffffffull, &l); f[k++] = (int)l;
    f[k++] = mul(0xffffffffffffffffull, 0xffffffffffffffffull, &q); f[k++] = (int)q;
    f[k++] = mul(0x80000000ull, 0x80000000ull, &l); f[k++] = (int)(l >> 32);
    f[k++] = add(-1, 1u, &u); f[k++] = (int)u;
    f[k++] = sub(1u, 2, &i); f[k++] = i;
    f[k++] = sub(0ull, 1ll, &q); f[k++] = (int)q;
    f[k++] = add(0x7fffffffffffffffll, 1u, &l); f[k++] = (int)l;
    for (int j = 0; j < k; j++) printf("%d ", f[j]);
    printf("\n");
    return 0;
}

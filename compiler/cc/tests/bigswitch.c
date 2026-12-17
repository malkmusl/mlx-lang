/* A switch of many cases is found by halving its sorted cases (ir.mlx,
   switchTree): signed and unsigned controlling values, negative and
   large cases, GNU case ranges, fallthrough, with and without default. */
#include <stdio.h>
__attribute__((noinline)) int s(int v) {
    switch (v) {
    case 40: return 1; case -7: return 2; case 3: return 3; case 1000000: return 4;
    case 12 ... 15: return 5; case -2147483647 - 1: return 6; case 2147483647: return 7;
    case 0: case 1: return 8; case 99: v += 1; /* fallthrough */ case 100: return 9 + v;
    case -100 ... -50: return 10; case 77: return 11; case 5: return 12;
    default: return -1;
    }
}
__attribute__((noinline)) int u(unsigned long v) {
    switch (v) {
    case 0: return 1; case 1: return 2; case 2: return 3; case 0xffffffffffffffffUL: return 4;
    case 0x8000000000000000UL: return 5; case 0x7fffffffffffffffUL: return 6; case 10 ... 20: return 7;
    case 1000: return 8;
    }
    return 0;
}
__attribute__((noinline)) int c(unsigned char v) {
    switch (v) { case 'a': return 1; case 'b': return 2; case 'z': return 3; case 200: return 4; case 255: return 5;
                 case '0' ... '9': return 6; case ' ': return 7; case '\n': return 8; default: return 0; }
}
int main(void) {
    int sv[] = { 40, -7, 3, 1000000, 12, 14, 15, 16, 11, -2147483647 - 1, 2147483647, 0, 1, 2, 99, 100, 101, -100, -75, -50, -49, -101, 77, 5, 4, 6, 1000001 };
    long sum = 0;
    for (unsigned i = 0; i < sizeof sv / sizeof sv[0]; i++) { printf("%d ", s(sv[i])); sum += s(sv[i]); }
    printf("\n");
    unsigned long uv[] = { 0, 1, 2, 3, 0xffffffffffffffffUL, 0xfffffffffffffffeUL, 0x8000000000000000UL, 0x7fffffffffffffffUL, 9, 10, 15, 20, 21, 1000, 999 };
    for (unsigned i = 0; i < sizeof uv / sizeof uv[0]; i++) printf("%d ", u(uv[i]));
    printf("\n");
    for (int i = 0; i < 256; i++) sum = sum * 3 + c((unsigned char)i);
    printf("%ld\n", sum);
    return 0;
}

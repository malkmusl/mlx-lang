// Places of fewer than eight bytes side by side in the frame: the front
// end says eight for each of them, and what one's accesses reach is still
// only its own. Scalars put into every lane of a vector go through such
// places; ints, floats and small structs whose address is taken lie in
// them; a loop writes and reads neighbours in turn, a union reads the
// whole of one that is written by its parts.
#include <stdio.h>
#include <string.h>
typedef float f4 __attribute__((vector_size(16)));
typedef unsigned u4 __attribute__((vector_size(16)));
struct Two { short a, b; };
struct Three { unsigned char r, g, b; };
union Word { unsigned whole; struct { unsigned short low, high; } half; unsigned char byte[4]; };

__attribute__((noinline)) void unpack(const unsigned *p, float *out) {
    u4 px;
    memcpy(&px, p, sizeof px);
    f4 r = __builtin_convertvector(px & 0xff, f4) * (1 / 255.0f);
    f4 g = __builtin_convertvector((px >> 8) & 0xff, f4) * (1 / 255.0f);
    memcpy(out, &r, sizeof r);
    memcpy(out + 4, &g, sizeof g);
}

__attribute__((noinline)) void swap(int *x, int *y) { int t = *x; *x = *y; *y = t; }
__attribute__((noinline)) int through(int a, int b, int c) {
    int x = a, y = b, z = c;
    swap(&x, &y);
    y += 1;
    swap(&y, &z);
    return x * 10000 + y * 100 + z;
}

__attribute__((noinline)) unsigned mixed(unsigned seed, int turns) {
    volatile int count = 0;
    union Word u, v;
    struct Two t = {1, 2};
    struct Three c = {3, 4, 5};
    float f = 0.5f;
    u.whole = seed;
    v.whole = ~seed;
    for (int i = 0; i < turns; i++) {
        u.half.low ^= v.half.high;
        v.byte[i & 3] += u.byte[3 - (i & 3)];
        t.a += t.b;
        t.b = (short)(t.a ^ u.half.low);
        c.g = (unsigned char)(c.r + v.byte[0]);
        c.r = c.b;
        c.b = c.g;
        f = f * 0.5f + (float)c.r;
        count = count + 1;
    }
    return u.whole * 31 + v.whole * 7 + (unsigned short)t.a + (unsigned short)t.b * 3u + c.r + c.g * 256u + c.b * 65536u + (unsigned)f + (unsigned)count;
}

int main(void) {
    unsigned px[4] = {0x01020304, 0xff00ff80, 0x7f7f7f7f, 0x00ff00ff};
    float out[8];
    unpack(px, out);
    for (int i = 0; i < 8; i++) { unsigned bits; memcpy(&bits, out + i, 4); printf("%08x%c", bits, i % 4 == 3 ? '\n' : ' '); }
    printf("%d %d\n", through(1, 2, 3), through(7, 7, 9));
    for (int k = 0; k < 6; k++) printf("%u ", mixed(0x9e3779b9u * (unsigned)(k + 1), k * 5));
    printf("\n");
    return 0;
}

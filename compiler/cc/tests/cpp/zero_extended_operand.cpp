// A 32-bit operation zero-extended right after it (emitZeroExtended):
// its operand, read last by it, stays in the register taken for the
// extension (JSC's roundArgumentCountToAlignFrame, a frame's size).
#include <stdio.h>
struct Frame { unsigned size; unsigned extra; long pad; };
__attribute__((noinline)) unsigned sink(unsigned v) { return v * 3; }
__attribute__((noinline)) void setup(Frame* f, unsigned argc, unsigned count) {
    unsigned n = argc;
    if (count && count > n) n = count;
    f->pad = (unsigned long)(f->size = ((n + 5 + 1) & ~1u) - 5);
    f->extra = 0;
}
__attribute__((noinline)) unsigned chain(unsigned a, unsigned b) {
    unsigned x = (a & 0xffu) - 16;
    unsigned y = (b | 4u) ^ 3u;
    unsigned z = (x + y) - 7;
    return sink(x) + sink(y) + z;
}
int main() {
    Frame f;
    unsigned total = 0;
    for (unsigned i = 0; i < 20; i++) {
        setup(&f, i, i & 3);
        total = total * 31 + f.size;
        total += chain(i * 77, i + 3);
    }
    printf("%u %u\n", f.size, total);
    return 0;
}

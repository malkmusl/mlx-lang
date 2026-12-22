// An object declared with an alignment beyond its type's is aligned so
// ([dcl.align]), a scalar of a few bytes too: the frame packed after
// optimization (frame.compact) gave places of less than 16 bytes 8. In
// a function, a function inlined into it, a loop's body, through an
// address kept, of a class with such a member, and gnu's attribute.
#include <cstdint>
#include <cstdio>

[[gnu::noinline]] static int aligned(const void *p, unsigned alignment) { return (uintptr_t)p % alignment == 0; }
struct Flag { alignas(16) bool value; };
struct Small { char c[3]; };

[[gnu::noinline]] static void several(char c) {
    char pad = c;
    alignas(16) int i = 5;
    alignas(32) long l = 6;
    alignas(64) char ch = 7;
    alignas(16) double d = 1.5;
    alignas(8) char c8 = 1;
    alignas(16) short s = 2;
    alignas(16) Small three = { { 1, 2, 3 } };
    Flag flag = { true };
    int gnu __attribute__((aligned(16))) = 9;
    printf("%d %d %d %d %d %d %d %d %d %d\n", aligned(&i, 16), aligned(&l, 32), aligned(&ch, 64), aligned(&d, 16), aligned(&c8, 8), aligned(&s, 16), aligned(&three, 16), aligned(&flag, 16), aligned(&gnu, 16), aligned(&pad, 1));
    printf("%d %ld %d %g %d %d %d %d %d %d\n", i, l, ch, d, c8, s, three.c[2], flag.value, gnu, pad);
}

[[gnu::noinline]] static void few(char c) {
    char pad = c;
    alignas(16) int i = 5;
    alignas(32) long l = 6;
    alignas(16) double d = 1.5;
    alignas(16) short s = 2;
    alignas(16) Small three = { { 1, 2, 3 } };
    printf("%d %d %d %d %d\n", aligned(&i, 16), aligned(&l, 32), aligned(&d, 16), aligned(&s, 16), aligned(&three, 16));
    (void)pad;
}

static int inlined(int v) {
    alignas(16) int kept = v;
    int other = v + 1;
    return aligned(&kept, 16) * 100 + aligned(&other, 4) * 10 + (kept + 1 == other);
}

[[gnu::noinline]] static int loops(int n) {
    int count = 0;
    char odd[3] = { 1, 2, 3 };
    for (int k = 0; k < n; k++) {
        alignas(16) int each = k;
        const int *address = &each;
        long between = k;
        count += aligned(address, 16) + aligned(&between, 8) + (*address == k);
    }
    return count + aligned(odd, 1) + odd[1];
}

int main() {
    several(3);
    few(1);
    printf("%d %d\n", inlined(1), inlined(2));
    printf("%d\n", loops(4));
    return 0;
}

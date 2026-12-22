// A function takes the stack its values need: the frame is made for an
// estimate from above before the code is there, 96 bytes at least and
// 160 for walk(), and was left at it, so 60000 calls ran out of the 8 MiB
// that do for hundreds of thousands. (step: the bytes from one call's
// frame to the next one's; gcc -O0 takes 48 to 128 here.)
#include <stdio.h>
#include <string.h>
#define KEPT __attribute__((noinline))
static unsigned reached;
static long last;
static long step;
static void measure(const char *local) {
    long frame = (long)local, bytes = last - frame;
    if (last && bytes > step) step = bytes;
    last = frame;
}
static void report(const char *name, unsigned long value, long most) {
    printf("%s: %lu %s\n", name, value, step <= most ? "small" : "large");
    if (step > most) printf("  %ld bytes a call\n", step);
    last = 0;
    step = 0;
}
KEPT static unsigned walk(unsigned n, unsigned acc) {
    char here;
    measure(&here);
    if (n == 0) return acc;
    reached = n;
    return walk(n - 1, acc * 31u + n) + 1u;
}
// Values kept over calls: in callee-saved registers and, past those, in
// slots.
KEPT static unsigned long many(unsigned n, unsigned long a, unsigned long b, unsigned long c, unsigned long d) {
    char here;
    measure(&here);
    if (n == 0) return a + b + c + d;
    unsigned long e = a * 3 + n, f = b ^ e, g = c + f, h = d - g;
    unsigned long inner = many(n - 1, e, f, g, h);
    return inner + a * 2 + b * 3 + c * 5 + d * 7 + e + f + g + h + n;
}
KEPT static double floats(unsigned n, double x, float y) {
    char here;
    measure(&here);
    if (n == 0) return x + y;
    double z = x * 0.5 + n;
    return floats(n - 1, z, y + 0.25f) + z + y;
}
// An array of its own.
struct Text { char name[32]; int length; };
KEPT static int copies(unsigned n, const struct Text *from) {
    struct Text mine = *from;
    char here;
    measure(&here);
    mine.name[n % 31] = 'a' + n % 26;
    if (n == 0) return strlen(mine.name) + mine.length;
    mine.length += n % 3;
    int below = copies(n - 1, &mine);
    return below + mine.name[n % 31] + mine.length % 2;
}
// Arguments on the stack, an odd number of them and an even one.
KEPT static long stacked(long a, long b, long c, long d, long e, long f, long g, unsigned n) {
    char here;
    measure(&here);
    if (n == 0) return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7;
    return stacked(b, c, d, e, f, g, a + n, n - 1) + (n & 1) + g;
}
KEPT static long odd(long a, long b, long c, long d, long e, long f, unsigned n) {
    char here;
    measure(&here);
    if (n == 0) return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6;
    return odd(b, c, d, e, f, a + n, n - 1) + (n & 3) + f;
}
int main(void) {
    struct Text text = { "", 0 };
    memset(text.name, 'x', 31);
    report("walk", walk(60000u, 0u), 64);
    report("many", many(20000u, 1, 2, 3, 4), 144);
    report("floats", (unsigned long)floats(20000u, 1.5, 2.5f), 80);
    report("copies", copies(20000u, &text), 128);
    report("stacked", stacked(1, 2, 3, 4, 5, 6, 7, 20000u), 128);
    report("odd", odd(1, 2, 3, 4, 5, 6, 20000u), 128);
    printf("%u\n", reached);
    return 0;
}

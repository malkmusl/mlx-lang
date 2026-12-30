// The blocks that end in a call of a function that does not return (an
// assertion's crash) go behind their function's other code
// (compiler/selfhost/ir/block_order.mlx, optimize.coldLast), so the code
// after the check follows its branch; tools/check_cc.sh counts the blocks
// moved per function. What the crash's block does before its call (a
// store another thread or a signal handler sees, a volatile one, the
// arguments read from the function's values) it still does, in its order;
// a function that takes a local's address or has a loop around the check
// gives the same results, as do those the LIR back end does not compile
// (setjmp, a variable argument list); a block that returns is not moved.
#include <stdio.h>
#include <stdint.h>
#include <setjmp.h>
#include <stdarg.h>
static jmp_buf out;
volatile int seen;
int noted;
static uint64_t hash = 1469598103934665603ull;
static void mix(uint64_t v) { hash = (hash ^ v) * 1099511628211ull; }
__attribute__((noreturn, noinline)) void die(int code) { mix(0xdead0000u + (unsigned)code); mix((uint64_t)seen); mix((uint64_t)noted); longjmp(out, code); }
__attribute__((noinline)) unsigned one(const unsigned char* p, unsigned n, unsigned len) {
    if (n > len) die(3);
    return p[len - n];
}
__attribute__((noinline)) unsigned two(const unsigned char* p, unsigned n, unsigned len, int flag) {
    if (n > len) die(4);
    unsigned c = p[len - n];
    if (c == 0xff) die(5);
    if (flag) return c + 1;
    return c;
}
// The stores before the crash are made, in their order, and only there.
__attribute__((noinline)) int stores(int* a, int i, int n) {
    if (i >= n) { seen = i; noted = n; seen = i + 1; die(6); }
    return a[i];
}
// The crash reads the function's values.
__attribute__((noinline)) int reads(int* a, int i, int n) {
    int v = a[0] * 3;
    if (i >= n) die(v + i);
    return a[i] + v;
}
// A loop around the check.
__attribute__((noinline)) long loop(const int* a, int n, int limit) {
    long sum = 0;
    for (int i = 0; i < n; i++) {
        if (a[i] > limit) die(7 + i);
        sum += a[i];
    }
    return sum;
}
// A local's address taken, and read in the crash's block and after it.
__attribute__((noinline)) void fill(int* p, int v) { *p = v * 2; }
__attribute__((noinline)) int address(int v) {
    int local;
    fill(&local, v);
    if (local > 100) { noted = local; die(8); }
    return local + 1;
}
// setjmp in the function itself: the value kept in memory across it.
__attribute__((noinline)) int jumps(int v) {
    static jmp_buf here;
    volatile int kept = v;
    if (setjmp(here)) return kept + 1000;
    kept = v * 2;
    if (v > 5) { if (v > 50) die(9); longjmp(here, 1); }
    return kept;
}
__attribute__((noinline)) int variadic(int count, ...) {
    va_list list; va_start(list, count);
    int sum = 0;
    for (int i = 0; i < count; i++) { int v = va_arg(list, int); if (v < 0) { va_end(list); die(10); } sum += v; }
    va_end(list);
    return sum;
}
// The cold block is the function's last already: nothing moves.
__attribute__((noinline)) int last(int v) {
    if (v >= 0) return v * 2;
    die(11);
}
// A block that returns is not one that ends the run: nothing moves.
__attribute__((noinline)) int returns(int v) {
    if (v > 9) return -1;
    return v + 1;
}
// Signed zero and NaN across the check.
__attribute__((noinline)) double floats(double x, double y) {
    if (x != x) die(12);
    return x * y;
}
union U { float f; uint32_t u; };
__attribute__((noinline)) uint32_t puns(union U* u, int i) {
    u->f = -0.0f;
    if (i > 3) die(13);
    return u->u;
}
#define TRY(expr) do { int code = setjmp(out); if (code == 0) { mix((uint64_t)(expr)); } else { mix(0x1000u + (unsigned)code); } } while (0)
int main(void) {
    unsigned char bytes[9] = {1, 2, 3, 0xff, 5, 6, 7, 8, 9};
    int ints[6] = {4, 9, 16, 25, 36, 49};
    for (unsigned n = 0; n < 11; n++) { TRY(one(bytes, n, 8)); TRY(two(bytes, n, 8, (int)(n & 1))); }
    for (int i = -1; i < 8; i++) { TRY(stores(ints, i < 0 ? 0 : i, 6)); TRY(reads(ints, i < 0 ? 0 : i, 6)); }
    TRY(loop(ints, 6, 100)); TRY(loop(ints, 6, 20)); TRY(loop(ints, 0, 0));
    TRY(address(7)); TRY(address(70));
    TRY(jumps(2)); TRY(jumps(7)); TRY(jumps(70));
    TRY(variadic(3, 1, 2, 3)); TRY(variadic(3, 1, -2, 3)); TRY(variadic(0));
    TRY(last(4)); TRY(last(-4)); TRY(returns(3)); TRY(returns(30));
    double nan = 0.0; nan = nan / nan;
    union { double d; uint64_t u; } bits;
    TRY((bits.d = floats(-0.0, 5.0), bits.u)); TRY((bits.d = floats(nan, 5.0), bits.u)); TRY((bits.d = floats(2.5, -0.0), bits.u));
    union U u; TRY(puns(&u, 1)); TRY(puns(&u, 9));
    printf("%016llx\n", (unsigned long long)hash);
    return 0;
}

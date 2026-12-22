/* An enumeration takes its integer type from its enumerators, as gcc and
   clang have it: unsigned int, int with a negative one, and long where 32
   bits do not hold them. Enumerators that int holds are ints. */
#include <stddef.h>
#include <stdio.h>
#define KIND(e) _Generic((e), int: "int", unsigned: "unsigned", long: "long", unsigned long: "ulong", default: "other")
enum Small { A, B, C };
enum Signed { Below = -1, Above = 1 };
enum Flags { None = 0, High = 0x80000000, All = 0xffffffffu };
enum Mixed { Minus = -1, Large = 0x80000000 };
enum Big { Zero, Tera = 1ull << 40, Next, Shifted = Tera << 1 };
enum Far { Deep = -5000000000, Deeper };
enum Whole { Top = 0xffffffffffffffff, One = 1 };
enum Step { Last = 0x7fffffff, After };
struct Holder { char head; enum Big big; char tail; };
struct Bits { enum Flags f : 32; enum Small s : 2; enum Signed n : 2; };
__attribute__((noinline)) static long long widen(enum Flags f) { return f; }
__attribute__((noinline)) static int positive(enum Flags f) { return f > 0; }
__attribute__((noinline)) static unsigned long long big(enum Big b) { return b; }
__attribute__((noinline)) static long before(enum Small s) { return s - 1; }
__attribute__((noinline)) static int kind(enum Flags f) { switch (f) { case None: return 0; case High: return 1; case All: return 2; } return 3; }
static enum Flags table[] = { High, All, None };
static long long wide[] = { High, All, Tera, Deep, After };
int main(void) {
    enum Small a = A; enum Signed s = Below; enum Flags f = High; enum Mixed m = Large; enum Big b = Tera; enum Far d = Deep; enum Whole w = Top; enum Step t = After;
    printf("%s %s %s %s %s %s %s %s\n", KIND(a), KIND(s), KIND(f), KIND(m), KIND(b), KIND(d), KIND(w), KIND(t));
    printf("%s %s %s %s\n", KIND(B), KIND(Below), KIND(High), KIND(Tera));
    printf("%s %s %s %s\n", KIND(a + 1), KIND(s + 1), KIND(b + 1), KIND(High + 1));
    printf("%d %d %d %d %d\n", (int)sizeof(enum Small), (int)sizeof(enum Flags), (int)sizeof(enum Mixed), (int)sizeof(enum Big), (int)sizeof(enum Whole));
    printf("%d %d %d\n", (int)offsetof(struct Holder, big), (int)offsetof(struct Holder, tail), (int)sizeof(struct Holder));
    printf("%lld %lld %d %d\n", widen(High), widen(All), positive(All), All > 0);
    printf("%llu %llu %llu %lld %lld\n", big(Tera), big(Next), big(Shifted), (long long)d, (long long)Deeper);
    printf("%lld %llu %u\n", (long long)m, (unsigned long long)w, (unsigned)t);
    printf("%ld %d %d %d\n", before(A), kind(High), kind(All), kind((enum Flags)7));
    printf("%lld %lld %lld %lld %lld\n", wide[0], wide[1], wide[2], wide[3], wide[4]);
    struct Bits bits = { All, C, Below };
    printf("%d %d %d %lld\n", bits.f > 0, bits.s, bits.n, (long long)table[1]);
    return 0;
}

// What a call and the body put in its place may differ in, and must not
// (compiler/selfhost/backend/fx/passes/inline.mlx): results nothing
// reads, results of a function that ends without a return, bool and
// narrow arguments and results, references, `this` returned, structs in
// registers, in memory (one, two, among seven and more words, beside
// ints and floats beyond the registers), a struct parameter the body
// writes, a float passed on, and the bodies that stay calls (noinline,
// recursion). Compiled at -O2 with the fast back end and without.
extern "C" int printf(const char *, ...);
extern "C" [[noreturn]] void exit(int);
typedef unsigned char u8;
typedef unsigned short u16;

static volatile int seen;
static int counter;

// A result nobody reads, of every kind.
static int bump(int by) { counter += by; return counter; }
static inline int *slot(int *p, int n) { p[n] += 1; return p + n; }
struct Pair { long a, b; };
struct Small { int x; short y; char z; };
struct Mixed { double d; int i; };
struct Big { long w[3]; };
struct Bigger { int n; long w[5]; double d; };
struct Odd { char c[19]; };
static Pair makePair(long a, long b) { counter++; Pair p = { a, b }; return p; }
static Big makeBig(long a) { counter++; Big b = { { a, a + 1, a + 2 } }; return b; }

// Bool and narrow kinds: what the registers hold above them is not
// theirs.
static bool even(int n) { return !(n & 1); }
static bool both(bool a, bool b) { return a && b; }
static u8 low(int n) { return (u8)n; }
static signed char lowSigned(int n) { return (signed char)n; }
static u16 half(unsigned n) { return (u16)n; }
static short halfSigned(int n) { return (short)n; }
static int widen(u8 a, signed char b, u16 c, short d) { return a + b * 1000 + c * 7 + d * 3; }
static long wide(int a, unsigned b) { return (long)a - (long)b; }

// References and `this`.
struct Builder {
    int count = 0;
    long sum = 0;
    Builder &add(int n) { count++; sum += n; return *this; }
    Builder &operator<<(const Pair &p) { sum += p.a * p.b; return *this; }
    const long &total() const { return sum; }
    bool empty() const { return !count; }
};
static inline int &pick(int &a, int &b, bool first) { return first ? a : b; }

// Structs in memory.
static long sumBig(Big b) { return b.w[0] * 100 + b.w[1] * 10 + b.w[2]; }
static long changeBig(Big b) { b.w[1] = 7; long *p = b.w; return p[0] + p[1] + p[2]; }
static long two(Big a, int n, Big b) { return a.w[n] * b.w[2 - n] + a.w[0]; }
static double wider(Bigger b) { double s = b.d; for (int i = 0; i < b.n; i++) s += b.w[i]; return s; }
static int odd(Odd o, int at) { int s = 0; for (int i = 0; i < 19; i++) s += o.c[i] * (i == at ? 100 : 1); return s; }
static long many(int a, int b, int c, int d, int e, int f, int g, signed char h, Big s, u16 k) { return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7L + h * 8L + sumBig(s) + k * 9L; }
static double floats(double a, double b, double c, double d, double e, double f, double g, double h, double i, float j, int k) { return a + b * 2 + c * 3 + d * 4 + e * 5 + f * 6 + g * 7 + h * 8 + i * 9 + j * 10 + k; }
static long small(Small s, Mixed m, Pair p) { return s.x + s.y + s.z + (long)m.d + m.i + p.a - p.b; }
static Big passOn(Big b, long by) { for (long &w : b.w) w += by; return b; }

// Floats of both widths.
static float halfOf(float f) { return f / 2; }
static double twice(float f) { return f * 2.0; }
static float narrowed(double d) { return (float)d; }

// A function that ends without a return, on a way its callers do not go.
static int sometimes(int n) { if (n > 0) return n * 3; if (n < -100) seen = n; __builtin_unreachable(); }
[[noreturn]] static void stop(int code) { printf("stop %d\n", code); exit(code); }
static int checked(int n) { if (n < 0) stop(n); return n + 1; }

__attribute__((noinline)) static int apart(Big b, bool f) { return f ? (int)b.w[0] : (int)b.w[2]; }
static int depth(Big b, int n) { return n == 0 ? (int)b.w[0] : depth(passOn(b, 1), n - 1) + n; }

int main(int argc, char **argv) {
    int cells[4] = { 1, 2, 3, 4 };
    for (int i = 0; i < 3; i++) { bump(i); slot(cells, i); makePair(i, 1); makeBig(i); even(i); }
    printf("unread %d %d %d %d\n", counter, cells[0], cells[1], cells[2]);
    int n = argc + 299;
    printf("narrow %d %d %d %d %d %d\n", even(n), both(n > 5, n & 1), low(n), lowSigned(n - 100), half(n * 1000), halfSigned(n * 200));
    printf("widen %d %ld\n", widen((u8)n, (signed char)(n - 90), (u16)(n * 300), (short)(n * 130)), wide(-n, (unsigned)-n));
    Builder b;
    Pair p = { n, 2 };
    b.add(n).add(3) << p << makePair(5, 6);
    b.add(1);
    printf("this %d %ld %d\n", b.count, b.total(), b.empty());
    int x = 1, y = 2;
    pick(x, y, n > 5) = 40;
    pick(x, y, n < 5) += 5;
    printf("reference %d %d\n", x, y);
    Big g = makeBig(n);
    printf("memory %ld %ld %ld %ld %ld\n", sumBig(g), changeBig(g), g.w[1], two(g, 1, makeBig(4)), two(makeBig(2), argc - 1, g));
    Bigger h = { 5, { 1, 2, 3, 4, 5 }, 0.5 };
    Odd o;
    for (int i = 0; i < 19; i++) o.c[i] = (char)(i * 5 + argc);
    printf("wider %.1f %d %d\n", wider(h), odd(o, argc), odd(o, 18));
    printf("many %ld\n", many(1, 2, 3, 4, 5, 6, n, (signed char)n, g, (u16)-1));
    printf("floats %.2f\n", floats(1, 2, 3, 4, 5, 6, 7, 8, n, 0.25f, 3));
    Small s = { n, -3, 'c' };
    Mixed m = { 2.75, -9 };
    printf("small %ld\n", small(s, m, p));
    printf("pass %ld %ld\n", sumBig(passOn(passOn(g, 2), -1)), g.w[0]);
    printf("float %.3f %.3f %.3f\n", halfOf(n), twice(halfOf((float)n)), narrowed(n / 3.0));
    printf("ends %d %d\n", sometimes(n), checked(n));
    printf("calls %d %d %d\n", apart(g, true), apart(g, false), depth(g, 3));
    return n == 300 ? checked(-7) : 0;
}

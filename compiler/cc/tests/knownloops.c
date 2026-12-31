// Loops whose whole course is known when they are compiled (the fast
// back end's unroll runs them itself: compiler/selfhost/backend/fx/
// passes/loops.mlx): lengths of literals, hashes, tables of every
// width, pointers that walk, and next to them loops that only look so.
#include <stdio.h>
#define N __attribute__((noinline))
static inline unsigned long length(const char *s) { unsigned long n = 0; while (s[n]) n++; return n; }
static inline const char *end(const char *s) { while (*s) s++; return s; }
static inline unsigned hash(const char *s) { unsigned h = 5381; for (; *s; s++) h = h * 33 ^ (unsigned char)*s; return h; }
static const short shorts[] = { -1, 300, -32768, 32767, 5, 0, 9 };
static const unsigned long longs[] = { 1, ~0ul, 1ul << 63, 7 };
static const signed char bytes[300] = { 1, -2, 3, -4, [299] = 100 };
static int writable[] = { 1, 2, 3, 0 };
N static unsigned long lengths(void) { return length("") + 10 * length("a") + 100 * length("hello, world") + 1000 * length("with\0out"); }
N static int middle(void) { const char *s = "from the middle"; return (int)(end(s + 5) - s) * 100 + *(end(s) - 2); }
N static unsigned hashes(void) { return hash("name") ^ hash("") ^ hash("\xff\x80 high"); }
N static int tables(void) { int s = 0; for (int i = 0; shorts[i]; i++) s = s * 3 + shorts[i]; return s; }
N static unsigned long wide(void) { unsigned long s = 0; for (int i = 3; i >= 0; i--) s = (s << 1) + longs[i] / 3; return s; }
N static int many(void) { int s = 0; for (int i = 0; i < 300; i++) s += bytes[i] * i; return s; }
N static int toolong(void) { int s = 1; for (int i = 0; i < 5000; i++) s = s * 7 + 1; return s; }
N static int changed(void) { int s = 0; for (int i = 0; writable[i]; i++) s += writable[i]; return s; }
N static int from(int s) { for (const char *p = "add"; *p; p++) s += *p; return s; }
N static int found(int c) { const char *s = "abcdefghijklmnop"; for (int i = 0; s[i]; i++) if (s[i] == c) return i; return -1; }
N static int nested(void) { int s = 0; for (int i = 0; i < 12; i++) for (int j = 0; j < i; j++) s += i * j; return s; }
N static unsigned primes(void) { unsigned m = 0; for (unsigned n = 2; n < 32; n++) { unsigned p = 1; for (unsigned d = 2; d * d <= n; d++) if (n % d == 0) p = 0; m |= p << n; } return m; }
N static int choose(int c) { const char *s = c ? "yes" : "never"; return (int)length(s); }
int main(void) {
    printf("%lu %d %u %d %lu %d %d\n", lengths(), middle(), hashes(), tables(), wide(), many(), toolong());
    printf("%d ", changed()); writable[2] = 9; printf("%d\n", changed());
    printf("%d %d %d %d %d %x %d %d\n", from(1), found('c'), found('z'), found(0), nested(), primes(), choose(0), choose(1));
    return 0;
}

// GCC vector types where the packed instructions must keep C's meaning:
// volatile vectors, NaN and signed zero, puns through unions and memcpy,
// vectors in structs, by value through calls, across setjmp, in atomics'
// neighbourhood, of 4, 8, 32 and 64 bytes, and unsigned comparisons.
#include <stdio.h>
#include <string.h>
#include <setjmp.h>
#include <stdarg.h>
#include <stdint.h>
typedef float f4 __attribute__((vector_size(16)));
typedef double d2 __attribute__((vector_size(16)));
typedef int i4 __attribute__((vector_size(16)));
typedef unsigned u4 __attribute__((vector_size(16)));
typedef unsigned char b16 __attribute__((vector_size(16)));
typedef signed char c16 __attribute__((vector_size(16)));
typedef short s8 __attribute__((vector_size(16)));
typedef unsigned short w8 __attribute__((vector_size(16)));
typedef long long q2 __attribute__((vector_size(16)));
typedef unsigned long long uq2 __attribute__((vector_size(16)));
typedef unsigned char b4 __attribute__((vector_size(4)));
typedef unsigned short w4 __attribute__((vector_size(8)));
typedef float f2 __attribute__((vector_size(8)));
typedef float f8 __attribute__((vector_size(32)));
typedef int i16 __attribute__((vector_size(64)));
typedef unsigned char b2 __attribute__((vector_size(2)));

static void pf(const char *n, const float *p, int c) { printf("%s:", n); for (int i = 0; i < c; i++) { uint32_t u; memcpy(&u, p + i, 4); printf(" %08x", u); } printf("\n"); }
static void pi(const char *n, const void *p, int bytes) { const unsigned char *b = p; printf("%s:", n); for (int i = 0; i < bytes; i++) printf("%s%02x", i % 4 ? "" : " ", b[i]); printf("\n"); }
#define PI(n, v) pi(n, &(v), sizeof(v))

struct holder { char tag; f4 v; int after; };
union pun { f4 f; u4 u; unsigned char bytes[16]; };
static volatile f4 vol = {1, 2, 3, 4};
static i4 global = {1, -2, 3, -4};
static jmp_buf jb;

__attribute__((noinline)) static f4 addf(f4 a, f4 b) { return a + b; }
__attribute__((noinline)) static i4 pick(int n, ...) { va_list ap; va_start(ap, n); int a = va_arg(ap, int); double d = va_arg(ap, double); va_end(ap); i4 r = {a, (int)d, n, a + n}; return r; }
__attribute__((noinline)) static void through(i4 *p, i4 *q) { *p = *p + *q; *q = *q * *p; }
__attribute__((noinline)) static void jump(i4 *p) { *p = *p + 1; longjmp(jb, 1); }

int main(void) {
    float zero = 0.0f, nan = zero / zero, inf = 1.0f / zero;
    f4 a = {0.0f, -0.0f, nan, inf}, b = {-0.0f, 0.0f, 1.0f, -inf};
    f4 s = a + b, m = a * b, d = a - b, q = b / a, n = -a;
    pf("add", (float *)&s, 2); pf("mul", (float *)&m, 2); pf("sub", (float *)&d, 2); pf("neg", (float *)&n, 2);
    printf("inf lanes: %g %g %g\n", s[3] != s[3] ? 1.0 : 0.0, m[3], d[3]);
    i4 eq = a == b, ne = a != b, lt = a < b, le = a <= b, gt = a > b, ge = a >= b;
    PI("eq", eq); PI("ne", ne); PI("lt", lt); PI("le", le); PI("gt", gt); PI("ge", ge);
    f4 nn = {nan, nan, 1, 2}; i4 e2 = nn == nn, n2 = nn != nn, l2 = nn < nn, g2 = nn >= nn; PI("nan eq", e2); PI("nan ne", n2); PI("nan lt", l2); PI("nan ge", g2);
    (void)q;
    d2 da = {0.0, -0.0}, db = {-0.0, 2.5}; d2 ds = da + db, dq = db * db - da; q2 dc = da <= db; PI("dadd", ds); PI("dq", dq); PI("dle", dc);

    // volatile: every read and write stays.
    f4 v1 = vol; vol = v1 + v1; f4 v2 = vol; pf("volatile", (float *)&v2, 4);
    vol += v1; v2 = vol; pf("volatile+=", (float *)&v2, 4);

    // puns
    union pun p; p.f = (f4){1.0f, -1.0f, 0.5f, -0.0f}; p.u = p.u ^ 0x80000000u; pf("pun", (float *)&p.f, 4);
    p.bytes[3] ^= 0x80; f4 pv = p.f + p.f; pf("pun bytes", (float *)&pv, 4);
    u4 um; float fs[4] = {1, 2, 3, 4}; memcpy(&um, fs, 16); um = um >> 23; PI("memcpy", um);
    unsigned char raw[20]; for (int i = 0; i < 20; i++) raw[i] = i * 13; b16 ru; memcpy(&ru, raw + 3, 16); ru = ru + ru; memcpy(raw + 1, &ru, 16); pi("unaligned", raw, 20);

    // struct member, array of vectors, pointer aliases
    struct holder h = {7, {1, 2, 3, 4}, 9}; h.v = h.v * h.v; h.v[1] = 10; printf("holder %d %g %g %g %g %d\n", h.tag, h.v[0], h.v[1], h.v[2], h.v[3], h.after);
    i4 arr[3] = {{1, 2, 3, 4}, {5, 6, 7, 8}, {9, 10, 11, 12}}; through(&arr[0], &arr[1]); through(&arr[2], &arr[2]); PI("alias", arr);
    int *lane = (int *)&arr[1]; lane[2] = 100; arr[1] = arr[1] + arr[1]; PI("lane ptr", arr[1]);
    global = global * global - global; global[1]++; PI("global", global);
    f4 cf = addf(addf(a, b), (f4){1, 2, 3, 4}); pf("call", (float *)&cf, 2);
    i4 va = pick(3, 5, 6.5); PI("variadic", va);

    // setjmp: a vector changed after setjmp is seen after longjmp (it is in memory)
    volatile int count = 0; i4 keep = {1, 2, 3, 4};
    if (setjmp(jb) == 0) { count++; keep = keep * 2; jump(&keep); }
    PI("setjmp", keep); printf("count %d\n", (int)count);

    // integer lanes of every width, wrap-around, shifts, unsigned compares
    b16 ba, bb; c16 ca; for (int i = 0; i < 16; i++) { ba[i] = i * 37 + 200; bb[i] = 250 - i * 29; ca[i] = i * 37 - 100; }
    b16 bs = ba + bb, bd = ba - bb, bm = ba * bb, bx = ba ^ bb, bsh = ba << 3, bsr = ba >> 2; c16 csr = ca >> 2, cn = -ca, ct = ~ca;
    PI("b add", bs); PI("b sub", bd); PI("b mul", bm); PI("b xor", bx); PI("b shl", bsh); PI("b shr", bsr); PI("c sar", csr); PI("c neg", cn); PI("c not", ct);
    c16 bgt = ba > bb, blt = ba < bb, bge = ba >= bb, ble = ba <= bb, cgt = ca > (c16)bb, cne = ca != (c16)ba; PI("b gt", bgt); PI("b lt", blt); PI("b ge", bge); PI("b le", ble); PI("c gt", cgt); PI("c ne", cne);
    w8 wa = {65535, 1, 32768, 32767, 0, 256, 255, 40000}, wb = {1, 65535, 32767, 32768, 0, 255, 256, 50000}; s8 sa = (s8)wa, sb = (s8)wb;
    w8 wm = wa * wb, wd = wa / (wb | 1), wr = wa % (wb | 1); s8 wgt = wa > wb, sgt = sa > sb, sle = sa <= sb; s8 sdiv = sa / (sb | 1), ssr = sa >> 3; w8 wsr = wa >> 3, wsl = wa << 15;
    PI("w mul", wm); PI("w div", wd); PI("w rem", wr); PI("w gt", wgt); PI("s gt", sgt); PI("s le", sle); PI("s div", sdiv); PI("s sar", ssr); PI("w shr", wsr); PI("w shl", wsl);
    u4 ua = {0xffffffffu, 1, 0x80000000u, 0x7fffffff}, ub = {1, 0xffffffffu, 0x7fffffff, 0x80000000u}; i4 ia = (i4)ua, ib = (i4)ub;
    u4 umul = ua * ub, udiv = ua / ub, ush = ua >> 31, usl = ua << 31; i4 ugt = ua > ub, uge = ua >= ub, igt = ia > ib, ile = ia <= ib, imul = ia * ib, isr = ia >> 31, ineg = -ia;
    PI("u mul", umul); PI("u div", udiv); PI("u shr", ush); PI("u shl", usl); PI("u gt", ugt); PI("u ge", uge); PI("i gt", igt); PI("i le", ile); PI("i mul", imul); PI("i sar", isr); PI("i neg", ineg);
    uq2 qa = {0xffffffffffffffffull, 0x8000000000000000ull}, qb = {1, 0x7fffffffffffffffull}; q2 sqa = (q2)qa, sqb = (q2)qb;
    uq2 qs = qa + qb, qm = qa * qb, qsh = qa >> 63, qsl = qb << 63; q2 qgt = qa > qb, sqgt = sqa > sqb, qeq = qa == qb, sqsr = sqa >> 5, qle = qa <= qb;
    PI("q add", qs); PI("q mul", qm); PI("q shr", qsh); PI("q shl", qsl); PI("q gt", qgt); PI("sq gt", sqgt); PI("q eq", qeq); PI("sq sar", sqsr); PI("q le", qle);
    // shift counts: by a variable, by a vector
    int k = 5; u4 vk = {0, 1, 31, 4}; u4 s1 = ua >> k, s2 = ub << vk, s3 = ua >> vk; i4 s4 = ia >> vk; PI("shr k", s1); PI("shl v", s2); PI("shr v", s3); PI("sar v", s4);

    // small and large vectors
    b4 x4 = {250, 3, 128, 255}, y4 = {10, 250, 128, 1}; b4 z4 = x4 + y4, m4 = x4 * y4, g4 = (b4)(x4 > y4); PI("4 add", z4); PI("4 mul", m4); PI("4 gt", g4);
    b2 x2 = {250, 3}, y2 = {10, 250}; b2 z2 = x2 + y2; PI("2 add", z2);
    w4 xw = {65535, 2, 3, 40000}, yw = {2, 3, 4, 40000}; w4 zw = xw * yw + xw; PI("8 w", zw);
    f2 xf = {1.5f, -2.5f}, yf = {0.0f, 2.0f}; f2 zf = xf / yf, mf = xf * yf - xf; pf("8 f div", (float *)&zf, 2); pf("8 f", (float *)&mf, 2);
    f8 x8 = {1, 2, 3, 4, 5, 6, 7, 8}, y8 = {8, 7, 6, 5, 4, 3, 2, 1}; f8 z8 = x8 * y8 + x8 / y8; z8 -= 1.0f; pf("32 f", (float *)&z8, 8);
    i16 xi, yi; for (int i = 0; i < 16; i++) { xi[i] = i * 1000003; yi[i] = 77 - i * 9; }
    i16 zi = xi * yi + (xi > yi) - (xi >> 3); zi ^= yi; PI("64 i", zi);
    printf("sizes %zu %zu %zu %zu %zu %zu, alignments %zu %zu %zu %zu\n", sizeof(b2), sizeof(b4), sizeof(w4), sizeof(f4), sizeof(f8), sizeof(i16), _Alignof(b2), _Alignof(b4), _Alignof(w4), _Alignof(f4));
    printf("holder %zu %zu\n", sizeof(struct holder), __builtin_offsetof(struct holder, after));
    return 0;
}

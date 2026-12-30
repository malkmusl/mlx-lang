// A load read only by the branch after it is compared in memory (the
// back end's State.compareLoads: cmp BYTE PTR [rdi+5], 0x21 and a jump,
// not a load into a register and a compare of the register), where the
// constant is one the bytes can hold; tools/check_cc.sh counts them per
// function. Every width and signedness against the values at the edges of
// each, the results as gcc's.
#include <stdio.h>
#include <stdint.h>
struct S { uint8_t b; int8_t sb; uint16_t h; int16_t sh; uint32_t w; int32_t sw; uint64_t q; int64_t sq; void* p; volatile int v; float f; double d; unsigned bit : 1; unsigned bits : 3; _Atomic int a; };
#define T(name, field, op, k) __attribute__((noinline)) int name(struct S* s) { if (s->field op k) return 1; return 0; }
T(b_eq, b, ==, 0) T(b_ne, b, !=, 0) T(b_ge, b, >=, 0x21) T(b_lt, b, <, 200) T(b_gt255, b, >, 255) T(b_eq255, b, ==, 255) T(b_eq256, b, ==, 256) T(b_ltm1, b, <, -1)
T(sb_lt, sb, <, -5) T(sb_ge, sb, >=, 100) T(sb_eq, sb, ==, -128) T(sb_ne, sb, !=, 127) T(sb_gt, sb, >, 127) T(sb_eq200, sb, ==, 200)
T(h_eq, h, ==, 0xd800) T(h_lt, h, <, 0x8000) T(h_ge, h, >=, 65535) T(sh_lt, sh, <, -300) T(sh_gt, sh, >, 300) T(sh_eq, sh, ==, -1)
T(w_eq, w, ==, 0xfffffc00u) T(w_lt, w, <, 0x80000000u) T(w_ge, w, >=, 7) T(w_eqm1, w, ==, 0xffffffffu) T(sw_lt, sw, <, -7) T(sw_ge, sw, >=, 0x7fffffff) T(sw_eq, sw, ==, -2147483647-1) T(sw_le, sw, <=, 100)
T(q_eq, q, ==, 0) T(q_lt, q, <, 0x7fffffff) T(q_gt, q, >, 0x80000000ull) T(q_ge, q, >=, 0xffffffffffffff00ull) T(sq_lt, sq, <, -3) T(sq_gt, sq, >, 0x100000000ll) T(sq_le, sq, <=, 5)
T(v_eq, v, ==, 3)
__attribute__((noinline)) int p_eq(struct S* s, void* o) { if (s->p == o) return 1; return 0; }
__attribute__((noinline)) int q_ltr(struct S* s, uint64_t o) { if (s->q < o) return 1; return 0; }
__attribute__((noinline)) int sq_ltr(struct S* s, int64_t o) { if (s->sq < o) return 1; return 0; }
__attribute__((noinline)) int idx_b(uint8_t* a, long i) { if (a[i] == 7) return 1; return 0; }
__attribute__((noinline)) int idx_w(int32_t* a, long i) { if (a[i] < -1) return 1; return 0; }
__attribute__((noinline)) int idx_q(uint64_t* a, long i, uint64_t o) { if (a[i] >= o) return 1; return 0; }
__attribute__((noinline)) int ptr_b(uint8_t* a) { if (*a) return 1; return 0; }
__attribute__((noinline)) int ptr_nb(uint8_t* a) { if (!*a) return 1; return 0; }
__attribute__((noinline)) int ptr_sq(int64_t* a) { if (*a) return 1; return 0; }
__attribute__((noinline)) int both(struct S* s) { int x = s->sw; if (x > 3) return x; return 0; }
__attribute__((noinline)) int flt(struct S* s) { if (s->f == 0) return 1; if (s->d != s->d) return 2; return 0; }
__attribute__((noinline)) int bitf(struct S* s) { if (s->bit) return 1; if (s->bits == 5) return 2; return 0; }
__attribute__((noinline)) int atom(struct S* s) { if (s->a == 3) return 1; if (__atomic_load_n(&s->sw, __ATOMIC_SEQ_CST) == 5) return 2; return 0; }
__attribute__((noinline)) int reg(int x, long y) { if (x == 4) return 1; if (y < 7) return 2; return 0; }
__attribute__((noinline)) int local(int x) { volatile int y = x; int z[4]; z[1] = x; if (y == 5) return 1; if (z[1] < 9) return 2; return 0; }
__attribute__((noinline)) int twice(struct S* s) { int n = 0; if (s->b == 3) n += 1; if (s->b == 3) n += 2; if (s->sw > 4) n += 4; while (s->w != 0) { s->w--; n += 8; } return n; }
int main(void) {
    static const int64_t vals[] = { 0, 1, -1, 3, 5, 7, 0x21, 100, 127, 128, 200, 255, 256, -5, -128, -300, 300, 0x7fff, 0x8000, 0xd800, 65535, 0x7fffffff, 0x80000000ll, 0xfffffc00ll, 0xffffffffll, 0x100000000ll, -2147483648ll, -7, -3, (int64_t)0xffffffffffffff00ull, (int64_t)0x8000000000000000ull, 0x7fffffffffffffffll };
    unsigned long h = 0;
    for (unsigned i = 0; i < sizeof vals / sizeof *vals; i++) {
        int64_t x = vals[i]; struct S s = { (uint8_t)x, (int8_t)x, (uint16_t)x, (int16_t)x, (uint32_t)x, (int32_t)x, (uint64_t)x, x, (void*)x, (int)x, (float)x, x == 7 ? 0.0 / 0.0 : -0.0 * (double)x, (unsigned)x & 1, (unsigned)(x >> 1) & 7, (int)x };
        int r[] = { b_eq(&s), b_ne(&s), b_ge(&s), b_lt(&s), b_gt255(&s), b_eq255(&s), b_eq256(&s), b_ltm1(&s), sb_lt(&s), sb_ge(&s), sb_eq(&s), sb_ne(&s), sb_gt(&s), sb_eq200(&s), h_eq(&s), h_lt(&s), h_ge(&s), sh_lt(&s), sh_gt(&s), sh_eq(&s),
            w_eq(&s), w_lt(&s), w_ge(&s), w_eqm1(&s), sw_lt(&s), sw_ge(&s), sw_eq(&s), sw_le(&s), q_eq(&s), q_lt(&s), q_gt(&s), q_ge(&s), sq_lt(&s), sq_gt(&s), sq_le(&s), v_eq(&s),
            p_eq(&s, (void*)3), q_ltr(&s, 100), sq_ltr(&s, -2), idx_b(&s.b - 3, 3), idx_w(&s.sw - 2, 2), idx_q(&s.q - 5, 5, 0x80000000ull), ptr_b(&s.b), ptr_nb(&s.b), ptr_sq(&s.sq), local((int)x), both(&s), flt(&s), bitf(&s), atom(&s), reg((int)x, x) };
        for (unsigned k = 0; k < sizeof r / sizeof *r; k++) h = h * 131 + r[k] + 1;
        s.w &= 7; h = h * 131 + twice(&s);
    }
    printf("%lx\n", h); return 0;
}

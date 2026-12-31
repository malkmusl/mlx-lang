// Constants that are no immediate: floats of 4 and 8 bytes and vectors of
// 16, read from memory where they are used, as an operand or into a
// register, inside loops and before them; zeros, a negative zero, NaN and
// infinities; constants folded from conversions and arithmetic, and those
// that must not be (a division by zero, a result too small).
#include <stdio.h>
#include <string.h>
#include <emmintrin.h>

static unsigned bits(float x) { unsigned u; memcpy(&u, &x, 4); return u; }
static unsigned long long wide(double x) { unsigned long long u; memcpy(&u, &x, 8); return u; }

__attribute__((noinline)) float line(float x) { return x * 1.5f + 0.25f; }
__attribute__((noinline)) double curve(double x) { return (x * 0.1 - 2.5) * x + 1e300 / 1e10; }
__attribute__((noinline)) float zeros(float x, int which) { return which == 0 ? 0.0f : which == 1 ? -0.0f : x; }
__attribute__((noinline)) float folded(float x) { return x * (1.0f / 255.0f) + (float)(3 * 7) - (float)0.1; }
__attribute__((noinline)) float unfolded(void) { float zero = 0; return 1.0f / zero; }
__attribute__((noinline)) float tiny(void) { float x = 1e-30f; return x * x; }
__attribute__((noinline)) double special(int which) { return which == 0 ? __builtin_inf() : which == 1 ? __builtin_nan("") : -__builtin_inf(); }

__attribute__((noinline)) void fill(float *out, int n) {
    for (int i = 0; i < n; i++) { out[i] = (float)i * 0.3f + 7.125f; }
}
__attribute__((noinline)) void store(float *f, double *d) { f[0] = 1.0f; f[2] = -2.5f; d[0] = 0.5; d[1] = 0.1; }

__attribute__((noinline)) __m128i blend(__m128i x) {
    x = _mm_and_si128(x, _mm_set_epi32(0x00FF00FF, 0x12345678, 0x0F0F0F0F, -1));
    return _mm_add_epi32(x, _mm_set1_epi32(1000001));
}
__attribute__((noinline)) __m128i many(__m128i x, int n) {
    for (int i = 0; i < n; i++) {
        x = _mm_xor_si128(x, _mm_set_epi32(1, 2, 3, 4));
        x = _mm_add_epi16(x, _mm_set1_epi16(257));
        x = _mm_shuffle_epi32(x, 0x39);
        x = _mm_or_si128(x, _mm_set_epi8(1, 0, 2, 0, 4, 0, 8, 0, 16, 0, 32, 0, 64, 0, -128, 0));
    }
    return x;
}
__attribute__((noinline)) __m128 scale(__m128 x) { return _mm_add_ss(_mm_mul_ps(x, _mm_setr_ps(1, 0.5f, 0.25f, -3)), _mm_set_ss(0.75f)); }

static void show(__m128i x) { unsigned w[4]; _mm_storeu_si128((__m128i *)w, x); printf("%08x %08x %08x %08x\n", w[0], w[1], w[2], w[3]); }

int main(void) {
    printf("%08x %016llx\n", bits(line(3)), wide(curve(4)));
    printf("%08x %08x %08x\n", bits(zeros(5, 0)), bits(zeros(5, 1)), bits(zeros(5, 2)));
    printf("%08x %08x %08x\n", bits(folded(10)), bits(unfolded()), bits(tiny()));
    printf("%016llx %d %016llx\n", wide(special(0)), special(1) != special(1), wide(special(2)));
    float out[37];
    fill(out, 37);
    unsigned sum = 0;
    for (int i = 0; i < 37; i++) { sum = sum * 31 + bits(out[i]); }
    printf("%08x\n", sum);
    float f[3] = {9, 9, 9};
    double d[2];
    store(f, d);
    printf("%g %g %g %g %g\n", f[0], f[1], f[2], d[0], d[1]);
    show(blend(_mm_set_epi32(0x01020304, -1, 0x7FFFFFFF, 99)));
    show(many(_mm_set_epi32(5, 6, 7, 8), 13));
    show(_mm_castps_si128(scale(_mm_setr_ps(1, 2, 3, 4))));
    return 0;
}

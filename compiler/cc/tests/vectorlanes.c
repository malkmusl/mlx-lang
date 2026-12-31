// Values of 128 bits seen lane by lane: filled anew in every turn of a
// loop, some lanes left as they were; taken apart into two words and put
// together again; complements and comparisons without a sign (all ones
// made from nothing); conversions of lanes known to be positive, or not;
// more constants in a loop than there are registers.
#include <stdio.h>
#include <string.h>
#include <emmintrin.h>
typedef float F __attribute__((vector_size(16)));
typedef int I __attribute__((vector_size(16)));
typedef unsigned U __attribute__((vector_size(16)));
typedef unsigned short H __attribute__((vector_size(16)));
typedef unsigned char B __attribute__((vector_size(16)));
#define ALWAYS static inline __attribute__((always_inline))
static unsigned state = 12345;
static unsigned next(void) { state = state * 1103515245u + 12345u; return state >> 7; }
static void showU(const char *name, U v) { printf("%s %08x %08x %08x %08x\n", name, v[0], v[1], v[2], v[3]); }
static void showF(const char *name, F v) { printf("%s %.6g %.6g %.6g %.6g\n", name, v[0], v[1], v[2], v[3]); }
ALWAYS F asF(U v) { F r; memcpy(&r, &v, sizeof r); return r; }
ALWAYS U asU(F v) { U r; memcpy(&r, &v, sizeof r); return r; }
ALWAYS F choose(I c, F t, F e) { return asF(((U)c & asU(t)) | (~(U)c & asU(e))); }

// Every lane written: nothing of the turn before is left.
__attribute__((noinline)) U filled(const unsigned *from, int turns) {
    U sum = {0, 0, 0, 0}, row;
    for (int i = 0; i < turns; i++) {
        for (int k = 0; k < 4; k++) row[k] = from[(i * 5 + k * 3) & 31] + k;
        sum += row ^ (row >> 3);
    }
    return sum;
}
// Lane 2 only in some turns.
__attribute__((noinline)) U partly(const unsigned *from, int turns) {
    U sum = {0, 0, 0, 0}, row = {1, 2, 3, 4};
    for (int i = 0; i < turns; i++) {
        row[0] = from[i & 31];
        row[1] = from[(i + 7) & 31];
        if (from[i & 31] & 4) row[2] = i;
        row[3] += row[2];
        sum += row;
    }
    return sum;
}
__attribute__((noinline)) F smallest(F x, F y) { return choose(x > y, y, x); }
__attribute__((noinline)) void clampAll(F *v, int n, F low, F high) {
    for (int i = 0; i < n; i++) {
        F x = choose(v[i] > high, high, v[i]);
        v[i] = choose(x > low, x, low);
    }
}
__attribute__((noinline)) U below(U a, U b) { return (U)(a < b); }
__attribute__((noinline)) U notAbove(U a, U b) { return (U)(a <= b) ^ (U)(a > b); }
__attribute__((noinline)) H halfBelow(H a, H b) { return (H)(a < b) | ~a; }
__attribute__((noinline)) B byteBelow(B a, B b) { return (B)(a >= b) & ~b; }
// Half floats as skcms reads them.
__attribute__((noinline)) F fromHalf(U h) {
    U s = h & 0x8000, em = h ^ s;
    F norm = asF((s << 16) + (em << 13) + ((127 - 15) << 23));
    return choose((I)(em < 0x0400), (F){0, 0, 0, 0}, norm);
}
__attribute__((noinline)) F bytesToFloat(U v) { return __builtin_convertvector(v & 0xff, F) * (1 / 255.0f); }
__attribute__((noinline)) F highToFloat(U v) { return __builtin_convertvector(v >> 24, F); }
__attribute__((noinline)) F wordsToFloat(U v) { return __builtin_convertvector(v, F); }
__attribute__((noinline)) F signedToFloat(U v) { return __builtin_convertvector((I)v, F); }
__attribute__((noinline)) I toInt(F v) { return __builtin_convertvector(v * 255.0f + 0.5f, I); }
__attribute__((noinline)) void changePlaces(F *p) { F t = p[0]; p[0] = p[2]; p[2] = t; }
__attribute__((noinline)) F polynomial(const F *from, int n) {
    F sum = {0, 0, 0, 0};
    for (int i = 0; i < n; i++) {
        F x = from[i], r = {0.5f, 0.25f, 0.125f, 1.0f};
        r = r * x + 1.5f;
        r = r * x - 0.75f;
        r = r * x + 2.25f;
        r = r * x - 3.5f;
        r = r * x + 0.0625f;
        r = r * x - 1.125f;
        r = r * x + 0.3125f;
        r = r * x - 5.0f;
        r = r * x + 7.0f;
        r = r * x - 9.0f;
        r = r * x + 11.0f;
        r = r * x - 0.015625f;
        r = r * x + 13.0f;
        r = r * x - 17.0f;
        r = r * x + 19.0f;
        sum += r;
    }
    return sum;
}
// A shuffled value moved by five bytes: its halves lie over the edges
// of the words that were shuffled.
__attribute__((noinline)) void slide(unsigned char *out, int m, B v) {
    __m128i all = _mm_set1_epi32(m), turned = _mm_shuffle_epi32((__m128i)v, 0x39);
    H a = (H)_mm_slli_si128(all, 5), b = (H)_mm_srli_si128(turned, 3);
    for (int i = 0; i < 8; i++) { unsigned short e = a[i]; memcpy(out + i * 2, &e, 2); }
    for (int i = 0; i < 8; i++) { unsigned short e = b[i]; memcpy(out + 16 + i * 2, &e, 2); }
}

int main(void) {
    unsigned from[32];
    for (int i = 0; i < 32; i++) from[i] = next();
    showU("filled", filled(from, 9));
    showU("partly", partly(from, 11));
    F a = {1, -2, 3.5f, 0}, b = {0.5f, -1, 4, -0.0f};
    showF("smallest", smallest(a, b));
    F many[3] = {{-1, 0.25f, 2, 0.5f}, {7, -7, 0.75f, 1}, {0, 1, 0.125f, -0.5f}};
    clampAll(many, 3, (F){0, 0, 0, 0}, (F){1, 1, 1, 1});
    for (int i = 0; i < 3; i++) showF("clamped", many[i]);
    U x = {1, 0x80000000u, 0xffffffffu, 5}, y = {2, 0x7fffffffu, 0xffffffffu, 4};
    showU("below", below(x, y));
    showU("below", below(y, x));
    showU("notAbove", notAbove(x, y));
    showU("half", (U)halfBelow((H)x, (H)y));
    showU("byte", (U)byteBelow((B)x, (B)y));
    showF("fromHalf", fromHalf((U){0x3c00, 0xc000, 0x0001, 0x7bff}));
    showF("fromHalf", fromHalf((U){0x8000, 0x3555, 0x0400, 0xb800}));
    U words = {0x80ff01feu, 0xffffffffu, 0x7fffff80u, 0x00000001u};
    showF("bytes", bytesToFloat(words));
    showF("high", highToFloat(words));
    showF("words", wordsToFloat(words));
    showF("signed", signedToFloat(words));
    showU("toInt", (U)toInt((F){0.5f, -1, 1000, 0.001f}));
    changePlaces(many);
    for (int i = 0; i < 3; i++) showF("places", many[i]);
    F points[4] = {{0.5f, 0.25f, -0.5f, 1}, {0, 0.125f, -1, 0.75f}, {1, -0.25f, 0.5f, 0.5f}, {-1, 0, 0.5f, 0.25f}};
    showF("polynomial", polynomial(points, 4));
    unsigned char slid[32];
    slide(slid, 0x04030201, (B)words);
    for (int i = 0; i < 32; i++) printf("%02x%s", slid[i], i % 16 == 15 ? "\n" : "");
    return 0;
}

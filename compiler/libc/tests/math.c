// The math library against exact values: `math LIBM [SECONDS-FACTOR]`.
//
//   - the functions with a rounding: their largest error against the
//     80-bit functions of the C library this program runs on, over random
//     arguments of the usual size, near 1, near multiples of pi and over
//     all bit patterns, below a limit for each (in units of the last place);
//   - the exact ones (fmod, remainder, remquo, fma, fmaf, rounding, the
//     conversions to whole numbers): the same bits as that C library's;
//   - special arguments (zeros, infinities, NaN, subnormals, the ends of the
//     range), alone and in pairs: the same value and sign;
//   - results that are whole or exact (10^n, 2^n, cubes, small powers), NaNs
//     (quiet, with what they carry), sines of 2^1000;
//   - the sines, the arc tangent and round() while the processor rounds
//     down, up and toward zero;
//   - all of it twice where the processor has FMA: with it and without.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <xmmintrin.h>

static uint64_t state = 88172645463325252ull;
static uint64_t next(void) { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return state; }
static double between(double a, double b) { return a + (b - a) * ((next() >> 11) * 0x1p-53); }
static double of(uint64_t u) { double d; memcpy(&d, &u, 8); return d; }
static uint64_t bits(double d) { uint64_t u; memcpy(&u, &d, 8); return u; }
static uint32_t bitsf(float d) { uint32_t u; memcpy(&u, &d, 4); return u; }
static double anyone(void) { double d; do d = of(next()); while (!isfinite(d)); return d; }
static float anyfloat(void) { float f; uint32_t u = (uint32_t)(next() >> 20); memcpy(&f, &u, 4); return f; }

static int failures, checks;
static void *lib;
static void *find(const char *name) { void *f = dlsym(lib, name); if (!f) { printf("FAIL %s is missing\n", name); failures++; } return f; }

static double ulps(double got, long double want) {
    double w = (double)want;
    if (isnan(got) || isnan(w)) return isnan(got) && isnan(w) ? 0 : 1e9;
    if (isinf(got) || isinf(w)) return got == w ? 0 : 1e9;
    if (got == 0 && w == 0) return signbit(got) == signbit(w) ? 0 : 1e9;
    int e = -1021;
    if (fabs(w) >= 0x1p-1022) frexp(w, &e);
    return (double)(fabsl((long double)got - want) / ldexpl(1, e - 53));
}
static double ulpsf(float got, double want) {
    float w = (float)want;
    if (isnan(got) || isnan(w)) return isnan(got) && isnan(w) ? 0 : 1e9;
    if (isinf(got) || isinf(w)) return got == w ? 0 : 1e9;
    if (got == 0 && w == 0) return signbit(got) == signbit(w) ? 0 : 1e9;
    int e = -125;
    if (fabsf(w) >= 0x1p-126f) frexpf(w, &e);
    return fabs(got - want) / ldexp(1, e - 24);
}

typedef double (*D1)(double);
typedef double (*D2)(double, double);
typedef float (*F1)(float);
typedef float (*F2)(float, float);
typedef long double (*L1)(long double);
typedef long double (*L2)(long double, long double);

static const double SPECIAL[] = { 0.0, -0.0, 1, -1, 2, -2, 0.5, -0.5, 3, -3, 4, 7, 8, 10, 100, 1000, 1e22, 1024, -1074, -1075, -1075.5, 1023.9999, 0x1p-1074, -0x1p-1074,
    0x1p-1022, 0x1p-1030, 1e-300, 1e-20, 1e-17, 0x1p-27, 0x1p-28, 709.782712893384, 709.79, -745.13, -745.2, 0x1p52, 0x1p53, 9007199254740991.0, -9007199254740993.0, 0x1p63,
    1e300, -1e300, 1.7976931348623157e308, -1.7976931348623157e308, INFINITY, -INFINITY, NAN };
#define SPECIALS (sizeof SPECIAL / sizeof *SPECIAL)

static void report(const char *name, double worst, double limit, double x, double y) {
    checks++;
    if (worst > limit) { printf("FAIL %s: %.3f ulps at %.17g, %.17g (limit %.2f)\n", name, worst, x, y, limit); failures++; }
}

// An argument: a third of the usual size, some near 1 or a multiple of
// pi / 2, a quarter any bits at all.
static int bounded; // all below 2^20, where the sines take their usual path
static double pick(int i, double low, double high) {
    if (bounded) return i & 1 ? between(-0x1p20, 0x1p20) : i & 2 ? (double)(next() % 667000) * M_PI_2 : between(low, high);
    switch (i & 7) {
    case 0: return 1 + between(-0.02, 0.02);
    case 1: return (1 + between(-0.02, 0.02)) * (i & 8 ? 1e-6 : 1);
    case 2: return (double)(next() % 1000000) * M_PI_2;
    case 3: case 4: return anyone();
    default: return between(low, high);
    }
}

static void one(const char *name, L1 exact, double low, double high, double limit, int count) {
    D1 f = (D1)find(name);
    if (!f) return;
    double worst = 0, at = 0;
    for (int i = 0; i < count; i++) {
        double x = i < (int)SPECIALS && !bounded ? SPECIAL[i] : pick(i, low, high), u = ulps(f(x), exact(x));
        if (u > worst) worst = u, at = x;
    }
    report(name, worst, limit, at, 0);
}
static void two(const char *name, L2 exact, double low, double high, double limit, int count) {
    D2 f = (D2)find(name);
    if (!f) return;
    double worst = 0, atx = 0, aty = 0;
    for (int i = 0; i < count; i++) {
        double x, y;
        if (i < (int)(SPECIALS * SPECIALS)) x = SPECIAL[i / SPECIALS], y = SPECIAL[i % SPECIALS];
        else if (i % 5 == 0) x = anyone(), y = x * between(-4, 4);
        else x = pick(i, low, high), y = pick((int)(next() >> 40), low, high);
        double u = ulps(f(x, y), exact(x, y));
        if (u > worst) worst = u, atx = x, aty = y;
    }
    report(name, worst, limit, atx, aty);
}
static void onef(const char *name, D1 exact, double low, double high, double limit, int count) {
    F1 f = (F1)find(name);
    if (!f) return;
    double worst = 0, at = 0;
    for (int i = 0; i < count; i++) {
        float x = i < (int)SPECIALS ? (float)SPECIAL[i] : i & 1 ? anyfloat() : (float)pick(i, low, high);
        double u = ulpsf(f(x), exact(x));
        if (u > worst) worst = u, at = x;
    }
    report(name, worst, limit, at, 0);
}
static void twof(const char *name, D2 exact, double low, double high, double limit, int count) {
    F2 f = (F2)find(name);
    if (!f) return;
    double worst = 0, atx = 0, aty = 0;
    for (int i = 0; i < count; i++) {
        float x, y;
        if (i < (int)(SPECIALS * SPECIALS)) x = (float)SPECIAL[i / SPECIALS], y = (float)SPECIAL[i % SPECIALS];
        else x = i & 1 ? anyfloat() : (float)between(low, high), y = i & 2 ? anyfloat() : (float)between(low, high);
        double u = ulpsf(f(x, y), exact(x, y));
        if (u > worst) worst = u, atx = x, aty = y;
    }
    report(name, worst, limit, atx, aty);
}

static int same(double a, double b) { return bits(a) == bits(b) || (isnan(a) && isnan(b)); }
static int samef(float a, float b) { return bitsf(a) == bitsf(b) || (isnan(a) && isnan(b)); }
#define DIFFERS(...) do { failures++; printf("FAIL " __VA_ARGS__); return; } while (0)

// A number whose exponent lies near y's now and then, and is odd or whole.
static double beside(double y) {
    switch (next() % 4) {
    case 0: return y * between(-8, 8);
    case 1: return y * (double)(next() % 64) * 0.5;
    case 2: return ldexp(y, (int)(next() % 200) - 100) * between(0.5, 1);
    default: return anyone();
    }
}

static void remainders(int count) {
    D2 mod = (D2)find("fmod"), rem = (D2)find("remainder");
    F2 modf32 = (F2)find("fmodf"), remf = (F2)find("remainderf");
    double (*quo)(double, double, int *) = find("remquo");
    if (!mod || !rem || !quo || !modf32 || !remf) return;
    checks++;
    for (int i = 0; i < count; i++) {
        double y = i < (int)(SPECIALS * SPECIALS) ? SPECIAL[i % SPECIALS] : i & 1 ? anyone() : between(-100, 100);
        double x = i < (int)(SPECIALS * SPECIALS) ? SPECIAL[i / SPECIALS] : beside(y);
        int p = 0, q = 0;
        if (!same(mod(x, y), fmod(x, y))) DIFFERS("fmod(%a, %a) = %a, not %a\n", x, y, mod(x, y), fmod(x, y));
        if (!same(rem(x, y), remainder(x, y))) DIFFERS("remainder(%a, %a) = %a, not %a\n", x, y, rem(x, y), remainder(x, y));
        double a = quo(x, y, &p), b = remquo(x, y, &q);
        if (!same(a, b) || (!isnan(b) && isfinite(y) && ((p & 7) != (q & 7) || (p < 0) != (q < 0)))) DIFFERS("remquo(%a, %a) = %a and %d, not %a and %d\n", x, y, a, p, b, q);
        float u = (float)x, v = i & 2 ? anyfloat() : (float)y;
        if (!samef(modf32(u, v), fmodf(u, v))) DIFFERS("fmodf(%a, %a) = %a, not %a\n", u, v, modf32(u, v), fmodf(u, v));
        if (!samef(remf(u, v), remainderf(u, v))) DIFFERS("remainderf(%a, %a) = %a, not %a\n", u, v, remf(u, v), remainderf(u, v));
    }
}

static void fused(int count) {
    double (*f)(double, double, double) = find("fma");
    float (*g)(float, float, float) = find("fmaf");
    if (!f || !g) return;
    checks++;
    for (int i = 0; i < count; i++) {
        double x, y, z;
        if (i < 47 * 47 * 47) x = SPECIAL[i % 47], y = SPECIAL[i / 47 % 47], z = SPECIAL[i / 2209];
        else {
            // The product near the ends of the range, z near the product,
            // near its last bits, or its rounding taken away.
            x = i & 1 ? anyone() : between(-2, 2); y = i & 2 ? anyone() : between(-2, 2);
            if (i & 4) x = ldexp(between(1, 2), (int)(next() % 2100) - 1074), y = ldexp(between(1, 2), -1040 - ilogb(x) + (int)(next() % 80));
            if (i & 8) x = of(bits(x) & ~0x3FFFFFFull), y = of(bits(y) & ~0x1FFFFFFull);
            switch (next() % 4) {
            case 0: z = -x * y; break;
            case 1: z = x * y * ldexp(between(-2, 2), (int)(next() % 120) - 60); break;
            case 2: z = ldexp(copysign(1, between(-1, 1)), ilogb(x * y == 0 || isinf(x * y) ? 1 : x * y) + (int)(next() % 112) - 56); break;
            default: z = anyone();
            }
        }
        if (!same(f(x, y, z), fma(x, y, z))) DIFFERS("fma(%a, %a, %a) = %a, not %a\n", x, y, z, f(x, y, z), fma(x, y, z));
        float u = i & 1 ? anyfloat() : (float)between(-2, 2), v = i & 2 ? anyfloat() : (float)between(-2, 2), w = i & 4 ? anyfloat() : (float)(-u * v * between(0.9, 1.1));
        if (i & 8) w = ldexpf(copysignf(1, w), (int)(next() % 60) - 30 + (u * v == 0 || !isfinite(u * v) ? 0 : ilogbf(u * v)));
        if (!samef(g(u, v, w), fmaf(u, v, w))) DIFFERS("fmaf(%a, %a, %a) = %a, not %a\n", u, v, w, g(u, v, w), fmaf(u, v, w));
    }
}

static void whole(int count) {
    static const struct { const char *name; D1 theirs; } A[] = { { "floor", floor }, { "ceil", ceil }, { "trunc", trunc }, { "round", round }, { "rint", rint }, { "nearbyint", nearbyint }, { "fabs", fabs }, { "sqrt", sqrt } };
    static const struct { const char *name; F1 theirs; } B[] = { { "floorf", floorf }, { "ceilf", ceilf }, { "truncf", truncf }, { "roundf", roundf }, { "rintf", rintf }, { "nearbyintf", nearbyintf }, { "fabsf", fabsf }, { "sqrtf", sqrtf } };
    static const struct { const char *name; long (*theirs)(double); } C[] = { { "lround", lround }, { "lrint", lrint } };
    static const struct { const char *name; long (*theirs)(float); } D[] = { { "lroundf", lroundf }, { "lrintf", lrintf } };
    for (int k = 0; k < 8; k++) {
        D1 f = (D1)find(A[k].name); F1 g = (F1)find(B[k].name);
        long (*l)(double) = k < 2 ? find(C[k].name) : 0; long (*m)(float) = k < 2 ? find(D[k].name) : 0;
        if (!f || !g) return;
        checks++;
        for (int i = 0; i < count; i++) {
            // Halves, their neighbours, sizes around 2^52 and 2^23.
            double x = i < (int)SPECIALS ? SPECIAL[i] : i % 4 == 0 ? of(bits((double)(int64_t)(next() % 2001 - 1000) * 0.5) + next() % 3 - 1) : i % 4 == 1 ? between(-0x1p53, 0x1p53) : i % 4 == 2 ? anyone() : between(-10, 10);
            float y = i % 4 == 1 ? (float)between(-0x1p24, 0x1p24) : i % 4 == 2 ? anyfloat() : (float)x;
            if (!same(f(x), A[k].theirs(x))) DIFFERS("%s(%a) = %a, not %a\n", A[k].name, x, f(x), A[k].theirs(x));
            if (!samef(g(y), B[k].theirs(y))) DIFFERS("%s(%a) = %a, not %a\n", B[k].name, y, g(y), B[k].theirs(y));
            if (l && l(x) != C[k].theirs(x)) DIFFERS("%s(%a) = %ld, not %ld\n", C[k].name, x, l(x), C[k].theirs(x));
            if (m && m(y) != D[k].theirs(y)) DIFFERS("%s(%a) = %ld, not %ld\n", D[k].name, y, m(y), D[k].theirs(y));
        }
    }
}

// ldexp's last step alone may round: results among the subnormals.
static void powers(int count) {
    double (*f)(double, int) = find("ldexp"), (*g)(double, long) = find("scalbln");
    if (!f || !g) return;
    checks++;
    for (int i = 0; i < count; i++) {
        double x = anyone();
        int n = x == 0 ? 0 : i & 1 ? -ilogb(x) - 1022 - (int)(next() % 56) : (int)(next() % 5000) - 2500;
        if (!same(f(x, n), ldexp(x, n)) || !same(g(x, n), ldexp(x, n))) DIFFERS("ldexp(%a, %d) = %a, not %a\n", x, n, f(x, n), ldexp(x, n));
    }
}

// Whole and exact results, and others the nearest double to which MPFR
// gave: the ends of the ranges, beside multiples of pi, arguments of
// 2^1000.
static void values(void) {
    static const struct { const char *name; double x, want; } A[] = {
        { "log10", 1e3, 3 }, { "log10", 1e22, 22 }, { "log10", 10, 1 }, { "log2", 0x1p-1074, -1074 }, { "log2", 8, 3 }, { "log2", 0x1p1023, 1023 },
        { "exp2", -1074, 0x1p-1074 }, { "exp2", 1023, 0x1p1023 }, { "exp2", 10, 1024 }, { "cbrt", 27, 3 }, { "cbrt", -1e15, -1e5 }, { "cbrt", 0x1p-1074, 0x1p-358 },
        { "sin", 0x1p1000, -0x1.460b8ae1c886ep-3 }, { "sin", 1e22, -0x1.b453ab76bf397p-1 }, { "cos", 1e22, 0x1.0be2cef01c8f4p-1 }, { "tan", 1e22, -0x1.a0f79c1b6b257p+0 },
        { "cos", 0x1.6ac5b262ca1ffp+849, -0x1.14ae72e6ba22fp-61 }, { "sin", 0x1.6ac5b262ca1ffp+849, 1 },
        { "sin", 0x1.921fb54442d18p+1, 0x1.1a62633145c07p-53 }, { "cos", 0x1.921fb54442d18p+0, 0x1.1a62633145c07p-54 }, { "tan", 0x1.921fb54442d18p+0, 0x1.d02967c31cdb5p+53 }, { "cos", 0x1p-26, 0x1.fffffffffffffp-1 },
        { "tgamma", 171, 0x1.4ab7864418639p+1019 }, { "tgamma", 0x1.573fae561f647p+7, 0x1.ffffffffffe51p+1023 }, { "tgamma", -170.5, -0x1.7d2374dfcda7ap-1022 }, { "tgamma", -180.5, -0.0 }, { "tgamma", -0x1.6dfffffffffffp+7, -0x0.0000000000006p-1022 }, { "tgamma", 5, 24 }, { "tgamma", 0x1p-1074, INFINITY }, { "tgamma", 0.5, 0x1.c5bf891b4ef6bp+0 },
        { "lgamma", 2, 0 }, { "lgamma", 1, 0 }, { "lgamma", 0x1p-1074, 0x1.74385446d71c3p+9 }, { "lgamma", -0.5, 0x1.43f89a3f0edd6p+0 }, { "lgamma", 100.5, 0x1.696f7f9481308p+8 }, { "lgamma", 0x1.754d9278b51a7p+1014, 0x1.fffffffffffffp+1023 }, { "lgamma", 0x1.754d9278b51a8p+1014, INFINITY }, { "lgamma", -INFINITY, INFINITY },
        { "tanh", 1e-300, 1e-300 }, { "asinh", -0.0, -0.0 }, { "sinh", -INFINITY, -INFINITY }, { "sinh", 710.4758600739439, 0x1.ffffffffffd3bp+1023 }, { "acosh", 1, 0 }, { "acosh", 1e308, 0x1.62f1d6695e8ecp+9 }, { "atanh", -1, -INFINITY },
    };
    checks++;
    for (size_t i = 0; i < sizeof A / sizeof *A; i++) {
        D1 f = (D1)find(A[i].name);
        if (f && bits(f(A[i].x)) != bits(A[i].want)) { printf("FAIL %s(%a) = %a, not %a\n", A[i].name, A[i].x, f(A[i].x), A[i].want); failures++; }
    }
    D2 power = (D2)find("pow");
    for (int x = -9; power && x < 10; x++) for (int y = 0; y < 17; y++) {
        double want = 1;
        for (int k = 0; k < y; k++) want *= x;
        if (bits(power(x, y)) != bits(want)) { printf("FAIL pow(%d, %d) = %a, not %a\n", x, y, power(x, y), want); failures++; }
    }
}

// A NaN gives a quiet NaN with its bits, a signalling one too.
static void nans(void) {
    static const char *const NAMES[] = { "exp", "exp2", "expm1", "log", "log2", "log10", "log1p", "sin", "cos", "tan", "asin", "acos", "atan", "sinh", "cosh", "tanh", "asinh", "acosh", "atanh", "cbrt", "erf", "erfc", "tgamma",
        "floor", "ceil", "trunc", "round", "rint", "sqrt", "logb" };
    static const char *const PAIRS[] = { "fmod", "remainder", "atan2", "hypot", "fmin", "fmax", "fdim", "nextafter", "pow" };
    double loud = of(0x7FF0000000001234ull);
    checks++;
    for (size_t i = 0; i < sizeof NAMES / sizeof *NAMES; i++) {
        D1 f = (D1)find(NAMES[i]);
        if (f && bits(f(loud)) != 0x7FF8000000001234ull) { printf("FAIL %s of a signalling NaN gives %016llx\n", NAMES[i], (unsigned long long)bits(f(loud))); failures++; }
    }
    for (size_t i = 0; i < sizeof PAIRS / sizeof *PAIRS; i++) {
        D2 f = (D2)find(PAIRS[i]);
        if (f && (bits(f(loud, 1)) != 0x7FF8000000001234ull || bits(f(1, loud)) != 0x7FF8000000001234ull || !isnan(f(loud, 0)))) { printf("FAIL %s of a signalling NaN\n", PAIRS[i]); failures++; }
    }
    double (*scale)(double, int) = find("ldexp"), (*part)(double, int *) = find("frexp"), (*f)(double, double, double) = find("fma");
    int e;
    if (scale && part && f && (bits(scale(loud, 3)) != 0x7FF8000000001234ull || bits(part(loud, &e)) != 0x7FF8000000001234ull || bits(f(2, 3, loud)) != 0x7FF8000000001234ull)) { puts("FAIL ldexp, frexp or fma of a signalling NaN"); failures++; }
}

// What is built on others: the same as those.
static void built(void) {
    void (*both)(double, double *, double *) = find("sincos"), (*bothf)(float, float *, float *) = find("sincosf");
    D1 sine = (D1)find("sin"), cosine = (D1)find("cos"), ten = (D1)find("exp10");
    float (*quof)(float, float, int *) = find("remquof"), (*scalef)(float, long) = find("scalblnf");
    F1 powerf = (F1)find("logbf");
    D2 rem = (D2)find("drem");
    if (!both || !bothf || !sine || !cosine || !ten || !quof || !scalef || !powerf || !rem) return;
    checks++;
    for (int i = 0; i < 20000; i++) {
        double x = i & 1 ? anyone() : between(-30, 30), s, c;
        float y = i & 1 ? anyfloat() : (float)x, u, v;
        int p = 0, q = 0;
        both(x, &s, &c); bothf(y, &u, &v);
        if (!same(s, sine(x)) || !same(c, cosine(x)) || ulpsf(u, sin(y)) > 0.6 || ulpsf(v, cos(y)) > 0.6) DIFFERS("sincos(%a)\n", x);
        if (!samef(quof(y, 3.25f, &p), remquof(y, 3.25f, &q)) || (isfinite(y) && ((p & 7) != (q & 7) || (p < 0) != (q < 0)))) DIFFERS("remquof(%a)\n", y);
        if (!samef(scalef(y, i % 300 - 150), scalblnf(y, i % 300 - 150)) || !samef(powerf(y), logbf(y)) || !same(rem(x, 1.5), remainder(x, 1.5))) DIFFERS("scalblnf, logbf or drem(%a)\n", y);
        double t = between(-300, 300);
        if (ulps(ten(t), exp10l(t)) > 0.6) DIFFERS("exp10(%a) = %a\n", t, ten(t));
    }
}

// Beside the zeros of ln gamma below -2 the digits after the point count.
static void logarithm_of_gamma(int count) {
    D1 f = (D1)find("lgamma");
    if (!f) return;
    double worst = 0, at = 0;
    for (int i = 0; i < count; i++) {
        double x = i & 1 ? between(-40, 0) : pick(i / 2, 0, 100), u = ulps(f(x), lgammal(x));
        if (u > 5 && fabs(f(x) - (double)lgammal(x)) < 0x1p-53) u = 0;
        if (u > worst) worst = u, at = x;
    }
    report("lgamma", worst, 5, at, 0);
}

// The processor rounding another way: every step to the nearest all the same.
static void ways(int count) {
    static const struct { const char *name; L1 exact; double low, high; } A[] = { { "sin", sinl, -100, 100 }, { "cos", cosl, -100, 100 }, { "tan", tanl, -100, 100 }, { "atan", atanl, -3, 3 }, { "exp", expl, -700, 700 }, { "log", logl, 0.01, 100 } };
    static const unsigned WAYS[] = { _MM_ROUND_DOWN, _MM_ROUND_UP, _MM_ROUND_TOWARD_ZERO };
    for (size_t k = 0; k < sizeof A / sizeof *A; k++) {
        D1 f = (D1)find(A[k].name);
        double worst = 0, at = 0;
        for (int i = 0; f && i < count; i++) {
            double x = i % 3 ? between(A[k].low, A[k].high) : k == 5 ? between(0.9, 1.1) : ldexp(between(-1, 1), -(int)(next() % 40));
            long double want = A[k].exact(x);
            _MM_SET_ROUNDING_MODE(WAYS[i % 3 == 0 ? next() % 3 : (unsigned)i % 3]);
            double got = f(x);
            _MM_SET_ROUNDING_MODE(_MM_ROUND_NEAREST);
            double u = ulps(got, want);
            if (u > worst) worst = u, at = x;
        }
        report(A[k].name, worst, 2, at, 0);
    }
    D1 whole = (D1)find("round");
    F1 wholef = (F1)find("roundf");
    checks++;
    for (int i = 0; whole && wholef && i < count; i++) {
        double x = (double)((int)(next() % 401) - 200) * 0.25;
        _MM_SET_ROUNDING_MODE(WAYS[i % 3]);
        double got = whole(x);
        float gotf = wholef((float)x);
        _MM_SET_ROUNDING_MODE(_MM_ROUND_NEAREST);
        if (!same(got, round(x)) || !samef(gotf, (float)round(x))) DIFFERS("round(%a) = %a, not %a\n", x, got, round(x));
    }
}

static void round_of(int n) {
    one("exp", expl, -700, 709, 0.52, n); one("exp2", exp2l, -1022, 1023, 0.52, n); one("expm1", expm1l, -3, 3, 0.7, n);
    one("log", logl, 0.01, 100, 0.52, n); one("log2", log2l, 0.01, 100, 0.52, n); one("log10", log10l, 0.01, 100, 1.7, n); one("log1p", log1pl, -0.9, 3, 0.52, n);
    one("sin", sinl, -10, 10, 0.62, n); one("cos", cosl, -10, 10, 0.62, n); one("tan", tanl, -10, 10, 0.65, n);
    bounded = 1; one("sin", sinl, -10, 10, 0.62, n * 4); one("cos", cosl, -10, 10, 0.62, n * 4); one("tan", tanl, -10, 10, 0.65, n); bounded = 0;
    one("asin", asinl, -1, 1, 0.7, n); one("acos", acosl, -1, 1, 0.7, n); one("atan", atanl, -8, 8, 0.52, n);
    one("cbrt", cbrtl, -1000, 1000, 0.7, n);
    two("pow", powl, 0.1, 20, 0.52, n * 2); two("atan2", atan2l, -10, 10, 0.52, n); two("hypot", hypotl, -10, 10, 0.8, n);
    onef("expf", exp, -80, 80, 0.51, n); onef("exp2f", exp2, -120, 120, 0.51, n); onef("expm1f", expm1, -20, 20, 0.51, n); onef("logf", log, 0.01, 100, 0.51, n); onef("log2f", log2, 0.01, 100, 0.51, n); onef("log10f", log10, 0.01, 100, 0.51, n); onef("log1pf", log1p, -0.9, 3, 0.51, n);
    onef("sinf", sin, -10, 10, 0.6, n); onef("cosf", cos, -10, 10, 0.6, n); onef("tanf", tan, -10, 10, 0.6, n); onef("asinf", asin, -1, 1, 0.51, n); onef("acosf", acos, -1, 1, 0.51, n); onef("atanf", atan, -8, 8, 0.51, n);
    onef("sinhf", sinh, -20, 20, 0.51, n); onef("coshf", cosh, -20, 20, 0.51, n); onef("tanhf", tanh, -5, 5, 0.51, n); onef("asinhf", asinh, -20, 20, 0.51, n); onef("acoshf", acosh, 1, 20, 0.51, n); onef("atanhf", atanh, -1, 1, 0.51, n);
    onef("cbrtf", cbrt, -1000, 1000, 0.51, n); onef("erff", erf, -4, 4, 0.51, n); onef("erfcf", erfc, -4, 12, 0.51, n); onef("tgammaf", tgamma, -10, 35, 0.51, n); onef("lgammaf", lgamma, 0, 100, 0.51, n);
    twof("powf", pow, 0.1, 20, 0.53, n * 2); twof("atan2f", atan2, -10, 10, 0.51, n); twof("hypotf", hypot, -10, 10, 0.51, n);
    one("erf", erfl, -4, 4, 0.95, n); one("erfc", erfcl, -2, 27, 3, n);
    one("sinh", sinhl, -20, 20, 2, n); one("cosh", coshl, -20, 20, 2, n); one("tanh", tanhl, -5, 5, 2.5, n); one("asinh", asinhl, -20, 20, 2, n); one("acosh", acoshl, 1, 20, 2.1, n); one("atanh", atanhl, -1, 1, 1.8, n);
    one("tgamma", tgammal, -20, 171, 0.8, n); logarithm_of_gamma(n * 2);
    values(); nans(); built(); ways(n / 4);
    powers(n); remainders(n); fused(n * 2); whole(n / 4);
}

int main(int count, char **arguments) {
    lib = dlopen(arguments[1], RTLD_NOW);
    if (!lib) { printf("FAIL %s\n", dlerror()); return 1; }
    int n = count > 2 ? atoi(arguments[2]) : 400000;
    int (*fuse)(int) = find("__mlxlibm_fuse");
    if (!fuse) return 1;
    int has = fuse(1);
    round_of(n);
    if (has) { if (fuse(0)) { puts("FAIL FMA is still used"); failures++; } round_of(n); }
    if (failures) { printf("%d of %d failed\n", failures, checks); return 1; }
    printf("ok   libm: %d checks of the errors and the exact functions, %s\n", checks, has ? "with FMA and without" : "without FMA");
}

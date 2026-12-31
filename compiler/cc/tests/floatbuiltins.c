// The floating builtins, each evaluating its operand once
// (`__builtin_isnan(next())` called it twice, __builtin_fabs three
// times), the magnitude of a NaN and of -0.0 without the sign, the sign
// of __builtin_nan, and all of it in constant expressions. gcc prints the
// same.
#include <stdio.h>
#include <string.h>
static int calls;
static double next(double v) { calls++; return v; }
static float nextf(float v) { calls++; return v; }
static unsigned long long bits(double d) { unsigned long long b; memcpy(&b, &d, 8); return b; }
static unsigned bitsf(float d) { unsigned b; memcpy(&b, &d, 4); return b; }
static double s1 = __builtin_fabs(-2.0);
static double s2 = __builtin_nan("");
static double s3 = -__builtin_inf();
static int s4 = __builtin_isnan(0.0);
enum { E = __builtin_isinf(1.0) + 3 };
// (Looked at in the object, tools/check_cc.sh: no branch, no multiplication.)
double magnitude_of(double x) { return __builtin_fabs(x); }
int is_infinite(double x) { return __builtin_isinf(x) != 0; }
double magnitude_known(void) { return __builtin_fabs(-2.5); }
int main(void) {
    printf("%g %d %g\n", magnitude_of(-1.5), is_infinite(1e300), magnitude_known());
    printf("%llx %llx %x %llx\n", bits(__builtin_nan("")), bits(s2), bitsf(__builtin_nanf("")), bits(-__builtin_nan("")));
    printf("%llx %llx\n", bits(__builtin_fabs(-__builtin_nan(""))), bits(__builtin_fabs(-0.0)));
    printf("%g %g %d %d\n", s1, s3, s4, E);
    calls = 0; printf("%g", __builtin_fabs(next(-3))); printf(" %d\n", calls);
    calls = 0; printf("%g", __builtin_fabsf(nextf(3))); printf(" %d\n", calls);
    calls = 0; printf("%d", __builtin_isnan(next(3))); printf(" %d\n", calls);
    calls = 0; printf("%d", __builtin_isinf(next(3)) != 0); printf(" %d\n", calls);
    calls = 0; printf("%d", __builtin_isfinite(next(3)) != 0); printf(" %d\n", calls);
    calls = 0; printf("%d", __builtin_isinf_sign(next(-__builtin_inf()))); printf(" %d\n", calls);
    calls = 0; printf("%d", __builtin_expect(next(3) > 1, 1)); printf(" %d\n", calls);
    int i = 0;
    printf("%d", (int)__builtin_expect_with_probability(i++, 1, .5)); printf(" %d\n", i);
    char buffer[10];
    printf("%zu\n", __builtin_object_size(buffer, 0) > 9);
    return 0;
}

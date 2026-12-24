// A constant expression of type float has a float's precision (C11
// 6.4.4.2p4, FLT_EVAL_METHOD 0): each literal, operation and conversion
// is rounded to a float before a double takes it, as at run time.
#include <stdio.h>
#include <string.h>
static const double tenth = 0.1f;
static const double third = 1.0f / 3;
static const double sum = 0.1f + 0.2f;
static const double lost = 16777216.0f + 1.0f;
static const double difference = 1.0f - 1e-9f;
static const double product = 1.1f * 1.1f;
static const double huge = 3e38f * 10.0f;
static const double cast = (float)0.1;
static const double table[] = {0.3f, -1.1f, 1 ? 0.7f : 0.0, (0.9f)};
static const float mixed = 0.1f + 0.2;
static const int whole = 16777216.0f + 1.0f == 16777216.0f;
static const long counted = (long)(0.1f * 10000000000.0f);
// An integer converted to a float is rounded once.
static const float once = 9007199791611905LL;
static const float large = 18446743523953737727ULL;
static const double both = (float)9007199791611905LL;
static const double top = 18446744073709551615ULL;
struct Range { float low, high; double wide; };
static const struct Range range = {0.1f, 0.1, 0.1f};
static unsigned long long bits(double d) { unsigned long long u; memcpy(&u, &d, 8); return u; }
int main(void) {
    volatile float f01 = 0.1f, f02 = 0.2f, one = 1, f11 = 1.1f, big = 3e38f;
    volatile long long i = 9007199791611905LL;
    volatile unsigned long long u = 18446743523953737727ULL;
    printf("%llx %llx %llx %.1f %llx\n", bits(tenth), bits(third), bits(sum), lost, bits(difference));
    printf("%llx %llx %llx\n", bits(product), bits(huge), bits(cast));
    for (int n = 0; n < 4; n++) printf("%llx ", bits(table[n]));
    printf("%llx %d %ld\n", bits(mixed), whole, counted);
    printf("%llx %llx %llx %llx\n", bits(once), bits(large), bits(both), bits(top));
    printf("%llx %llx %llx\n", bits(range.low), bits(range.high), bits(range.wide));
    printf("%d %d %d %d %d\n", tenth == f01, third == one / 3, sum == f01 + f02, product == f11 * f11, huge == big * 10.0f);
    printf("%d %d %d\n", once == (float)i, large == (float)u, mixed == (float)(f01 + 0.2));
    return 0;
}

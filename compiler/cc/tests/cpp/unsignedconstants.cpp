// Arithmetic on unsigned int wraps at 32 bits before the result is
// widened, in every constant expression.
#include <stdint.h>
#include <stdio.h>
static_assert(1u - 2 == 4294967295L, "unsigned wraps before it is widened");
static_assert((long)-1u == 4294967295L, "negation of an unsigned");
static_assert((long)(0u - 1) > 0, "an unsigned is not negative");
static_assert((double)(0u - 1) == 4294967295.0, "unsigned to double");
static_assert(0xffffffffu + 1 == 0 && 100000u * 100000u == 1410065408 && (0u - 1) / 2 == 0x7fffffff);
constexpr long carry = 0xffffffffu + 1;
constexpr uint64_t hash(uint32_t h) { return h * 0x9e3779b9u + 0x7f4a7c15u; }
constexpr uint64_t product = 0x9e3779b9u * 3 + 0x7f4a7c15u;
static_assert(hash(3) == product);
template <long N> struct Value { static constexpr long number = N; };
template <typename T> constexpr long lowest = T(0) - 1;
const long global = 0u - 2;
struct Holder { static const long mask = ~0u; long own = 1u - 3; };
static int kind(unsigned long long x) {
    switch (x) {
    case 0u - 1: return 1;
    case 0xffffffffu + 3: return 2;
    default: return 3;
    }
}
int main() {
    Holder holder;
    int sized[(0u - 1) >> 30];
    printf("%ld %llu %ld %ld\n", carry, (unsigned long long)product, Value<0u - 1>::number, lowest<unsigned>);
    printf("%ld %ld %ld %d\n", global, (long)Holder::mask, holder.own, (int)(sizeof sized / sizeof sized[0]));
    printf("%d %d %d\n", kind(4294967295), kind(2), kind(~0ull));
    return 0;
}

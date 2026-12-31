// The floating builtins in C++: a call, a conversion and a reference as
// operands evaluated once, in constexpr functions, templates and static
// objects' initializers. g++ prints the same.
#include <cmath>
#include <cstdio>
#include <limits>
#include <new>
static int calls;
constexpr double twice(double v) { return v * 2; }
constexpr bool bounded(double v) { return __builtin_isfinite(twice(v)); }
constexpr double magnitude(double v) { return __builtin_fabs(twice(v)); }
constexpr double infinity = std::numeric_limits<double>::infinity();
static_assert(bounded(3) && !bounded(infinity) && !bounded(-infinity) && !bounded(__builtin_nan("")));
static_assert(magnitude(-3) == 6 && magnitude(infinity) == infinity && magnitude(-infinity) == infinity);
static_assert(__builtin_isnan(__builtin_nan("")) && __builtin_isinf_sign(-infinity) == -1);
template<typename T> T absolute(T v) { if (__builtin_isnan(v)) return -1; return __builtin_fabs(v++); }
template<typename T> struct Box { static constexpr T most = __builtin_fabs(T(-2.5)); };
double next(double v) { ++calls; return v; }
double made = __builtin_fabs(next(-4));
struct Value { double number; operator double() const { ++calls; return number; } };
int asked = [] { return __builtin_isnan(next(2)) ? 1 : 2; }();
int main()
{
    std::printf("%g %g %g\n", absolute(-2.0), absolute(-3.5f), (double)Box<float>::most);
    std::printf("%g %d %d\n", made, asked, calls);
    Value v { -7 };
    double d = -1;
    double &r = d;
    calls = 0;
    std::printf("%g %d\n", __builtin_fabs(v), calls);
    std::printf("%d %g\n", calls, __builtin_fabs(r -= 1));
    std::printf("%g %d\n", std::fabs(-0.5), std::isnan(std::nan("")));
    std::printf("%Lg %d %d\n", __builtin_fabsl(-2.5L), __builtin_isinf(-(long double)infinity) != 0, __builtin_isfinite(1.0L) != 0);
    return 0;
}

// The type of an arithmetic expression after the integral promotions and
// the usual arithmetic conversions ([conv.prom], [expr.arith.conv]), and
// of a conditional ([expr.cond]): overload resolution, auto, decltype and
// template arguments see it.
#include <stdio.h>
#include <type_traits>
static const char *name(int) { return "int"; }
static const char *name(unsigned) { return "unsigned"; }
static const char *name(long) { return "long"; }
static const char *name(unsigned long) { return "ulong"; }
static const char *name(long long) { return "llong"; }
static const char *name(unsigned long long) { return "ullong"; }
static const char *name(char) { return "char"; }
static const char *name(signed char) { return "schar"; }
static const char *name(wchar_t) { return "wchar_t"; }
static const char *name(char16_t) { return "char16_t"; }
static const char *name(char32_t) { return "char32_t"; }
static const char *name(char *) { return "char *"; }
static const char *name(const char *) { return "const char *"; }
static const char *name(const void *) { return "const void *"; }
static const char *object(int &) { return "int &"; }
static const char *object(const int &) { return "const int &"; }
template <typename T> T larger(T a, T b) { return a < b ? b : a; }
template <typename T, typename U> using Sum = decltype(T() + U());
static_assert(std::is_same_v<Sum<char32_t, int>, unsigned> && std::is_same_v<Sum<wchar_t, wchar_t>, int>);
static_assert(std::is_same_v<Sum<long long, unsigned long>, unsigned long long> && std::is_same_v<Sum<long, long long>, long long>);
static_assert(std::is_same_v<Sum<const int, const int>, int> && std::is_same_v<decltype(U'a' - U'b'), unsigned>);
static_assert(std::is_same_v<decltype(~U'a'), unsigned> && std::is_same_v<decltype(-L'a'), int> && std::is_same_v<decltype(U'a' << 1L), unsigned>);
enum Wide : unsigned long { Far = 1 };
int main() {
    volatile bool yes = true;
    char32_t c32 = U'7'; char16_t c16 = u'a'; wchar_t w = L'b'; char c = 'a'; signed char sc = 1;
    long long ll = 1; unsigned long ul = 1; long l = 1;
    const int fixed = 5; int free = 6;
    char buffer[4] = "ab"; char *text = buffer; const char *literal = "cd"; void *any = buffer;
    printf("%s %s %s %s\n", name(c32 + 1), name(c16 + c16), name(w - L'0'), name(c32 - U'0'));
    printf("%s %s %s\n", name(c32), name(yes ? c32 : c32), name(yes ? c32 : 1));
    printf("%s %s %s\n", name(ll + ul), name(l + ll), name(Far + ll));
    printf("%s %s %s %s\n", name(yes ? c : sc), name(yes ? c : c), name(yes ? ll : l), name(yes ? ul : ll));
    printf("%s %s %s\n", name(yes ? text : literal), name(yes ? literal : text), name(yes ? text : any));
    printf("%s %s %s\n", object(yes ? free : fixed), object(yes ? fixed : free), object(free));
    (yes ? free : l == 2 ? free : free) = 9;
    auto digit = c32 - U'0';
    printf("%u %d %d\n", larger(digit, 9u), free, larger(w - L'0', 3));
    return 0;
}

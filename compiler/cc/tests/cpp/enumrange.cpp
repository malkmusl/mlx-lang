// An enumeration without a fixed underlying type takes the first of int,
// unsigned int, long and unsigned long that holds its enumerators
// ([dcl.enum]/7); it is promoted by the values it holds ([conv.prom]/3).
#include <stdio.h>
#include <type_traits>
enum Small { A, B, C };
enum Signed { Below = -1, Above = 1 };
enum Flags { None = 0, High = 0x80000000, All = 0xffffffffu };
enum Mixed { Minus = -1, Large = 0x80000000 };
enum Big { Zero, Tera = 1ull << 40, Next, Shifted = Tera << 1 };
enum Whole { Top = 0xffffffffffffffff };
struct Holder { Big big; char tail; };
struct Class { enum Mask { Low = 1, Upper = 1u << 31, Both = Low | Upper }; Mask mask; };
template <typename E> using Under = std::underlying_type_t<E>;
static_assert(std::is_same_v<Under<Small>, unsigned> && std::is_same_v<Under<Signed>, int> && std::is_same_v<Under<Flags>, unsigned>);
static_assert(std::is_same_v<Under<Mixed>, long> && std::is_same_v<Under<Big>, unsigned long> && std::is_same_v<Under<Whole>, unsigned long>);
static_assert(std::is_same_v<decltype(A + 1), int> && std::is_same_v<decltype(+C), int> && std::is_same_v<decltype(High + 1), unsigned>);
static_assert(std::is_same_v<decltype(+Tera), long> || std::is_same_v<decltype(+Tera), unsigned long>);
static_assert(sizeof(Small) == 4 && sizeof(Mixed) == 8 && sizeof(Big) == 8 && sizeof(Holder) == 16);
static_assert(All > 0 && High == 0x80000000 && Next == Tera + 1 && Class::Both == 0x80000001u);
static const char *name(int) { return "int"; }
static const char *name(unsigned) { return "unsigned"; }
static const char *name(long) { return "long"; }
template <Flags F> struct Named { static constexpr unsigned long long value = F; };
__attribute__((noinline)) long long widen(Flags f) { return f; }
__attribute__((noinline)) bool positive(Flags f) { return f > 0; }
__attribute__((noinline)) unsigned long long big(Big b) { return b; }
__attribute__((noinline)) long before(Small s) { return s - 1; }
__attribute__((noinline)) int which(Big b) { switch (b) { case Zero: return 0; case Tera: return 1; case Next: return 2; default: return 3; } }
int main() {
    printf("%s %s %s %s\n", name(A), name(Below), name(High), name(Minus));
    printf("%lld %lld %d %d\n", widen(High), widen(All), positive(All), All > 0);
    printf("%llu %llu %llu %llu\n", big(Tera), big(Shifted), Named<High>::value, (unsigned long long)Top);
    printf("%ld %d %d %d\n", before(A), which(Tera), which(Next), which(Zero));
    Class c{Class::Both};
    printf("%d %u %lld\n", (c.mask & Class::Upper) != 0, (unsigned)c.mask, (long long)Large);
    return 0;
}

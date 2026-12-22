// The integral promotions of a bit-field ([conv.prom]/5): to int when int
// holds all its values, to unsigned int for 32 unsigned bits; one wider
// than int keeps its type, one of an enumeration is promoted as that
// enumeration's values are.
#include <stdio.h>
enum Plain { NONE, SOME, ALL };
enum Fixed : unsigned { LOW, HIGH = 6 };
struct Fields {
    unsigned five : 5;
    unsigned full : 32;
    unsigned long long longer : 20;
    unsigned long long wide : 40;
    unsigned char byte : 6;
    bool flag : 1;
    Plain plain : 3;
    Fixed fixed : 4;
    unsigned count() const { return five; }
};
const char *name(int) { return "int"; }
const char *name(unsigned) { return "unsigned"; }
const char *name(long) { return "long"; }
const char *name(unsigned long) { return "unsigned long"; }
const char *name(long long) { return "long long"; }
const char *name(unsigned long long) { return "unsigned long long"; }
template <typename T> const char *deduced(T) { return name(T()); }

int table[8] = {10, 11, 12, 13, 14, 15, 16, 17};
__attribute__((noinline)) int read(const Fields &f) { return *(table + 5 + (f.five - 4)); }
__attribute__((noinline)) long widened(const Fields &f, int by) { return f.byte - by; }
__attribute__((noinline)) bool under(const Fields &f, int limit) { return f.five < limit; }
template <typename T> __attribute__((noinline)) long left(const T &f, int used) {
    auto rest = f.longer - used;
    return rest;
}
constexpr long atCompileTime() {
    struct { unsigned width : 7; } box = {2};
    return box.width - 3;
}
static_assert(atCompileTime() == -1);

int main() {
    Fields f = {3, 3, 3, 3, 3, true, SOME, HIGH};
    printf("%d %ld %d %ld\n", read(f), widened(f, 5), under(f, -1), left(f, 9));
    printf("%s %s %s %s\n", name(f.five - 1), name(f.full - 1), name(f.longer - 1), name(f.byte - 1));
    printf("%s %s %s %s\n", name(f.flag - 1), name(f.fixed - 1), name(-f.five), name(~f.longer));
    printf("%s %s\n", name(f.five << 1L), name(f.wide + 1));
    printf("%s %s %s\n", deduced(f.five), deduced(f.longer), deduced(f.five * 2));
    printf("%ld %d\n", atCompileTime(), f.count() > 2);
    switch (f.five - 4) {
    case -1: printf("minus one\n"); break;
    default: printf("other\n"); break;
    }
    return 0;
}

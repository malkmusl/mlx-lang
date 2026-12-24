// Bit-fields of a constexpr object made by its constructor: a bool one
// shares its byte with its neighbours, whose bits stay as they are when
// the constant evaluator reads or writes it.
#include <stdio.h>
#include <string.h>
enum class Kind : unsigned char { None, Small, Large = 5 };
struct Symbol {
    const char *name; unsigned id;
    unsigned char extensions[3];
    unsigned kind : 4;
    bool built : 1;
    int level : 3;
    unsigned wide : 20;
    constexpr Symbol(const char *n, unsigned i, unsigned k, bool b, int l) : name(n), id(i), extensions { 1, 2, 3 }, kind(k), built(b), level(l), wide(i * 3) {}
    constexpr int sum() const { return kind * 1000 + built * 100 + level * 10 + (int)wide; }
};
struct Flags {
    bool a : 1, b : 1, c : 1;
    Kind kind : 3;
    bool d : 1;
    signed char low : 3;
    unsigned short rest : 11;
    bool last : 1;
    unsigned long long big : 40;
    bool after : 1;
    constexpr Flags(int bits) : a(bits & 1), b(bits & 2), c(bits & 4), kind(Kind::Large), d(true), low(-3), rest(1000), last(bits & 8), big(0x123456789aull), after(true) {}
    constexpr Flags flipped() const { Flags f = *this; f.a = !f.a; f.b = !f.b; f.c = !f.c; f.d = 0; f.last = !f.last; f.after = false; f.low += 1; f.rest++; f.kind = Kind::Small; return f; }
    constexpr int code() const { return a | b << 1 | c << 2 | (int)kind << 3 | d << 6 | (low & 7) << 7 | last << 10; }
};
constexpr Symbol plain("plain", 17, 6, false, 3), built("built", 100, 9, true, -2);
static_assert(plain.sum() == 6081 && built.sum() == 9380);
constexpr Flags five(5), all(15), turned = five.flipped();
static_assert(five.code() == (5 | 5 << 3 | 1 << 6 | 5 << 7) && turned.code() == (2 | 1 << 3 | 6 << 7 | 1 << 10));
static_assert(five.rest == 1000 && turned.rest == 1001 && turned.big == 0x123456789aull && five.after && !turned.after);
static void show(const Symbol &s) { printf("%s %u %d%d%d %d %d %d %d\n", s.name, s.id, s.extensions[0], s.extensions[1], s.extensions[2], s.kind, s.built, s.level, s.wide); }
static void show(const Flags &f) { printf("%d%d%d %d %d %d %d %d %llx %d\n", f.a, f.b, f.c, (int)f.kind, f.d, f.low, f.rest, f.last, (unsigned long long)f.big, f.after); }
int main() {
    show(plain), show(built), show(five), show(all), show(turned);
    constexpr Flags local(10);
    static constexpr Flags kept = local.flipped();
    volatile int bits = 10;
    Flags made(bits), other = made.flipped();
    show(local), show(kept), show(made), show(other);
    printf("%d %d\n", local.code() == made.code(), kept.code() == other.code());
    return 0;
}

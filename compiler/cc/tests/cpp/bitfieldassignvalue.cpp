// An assignment to a bit-field reads as the field after it: the value cut
// to its width, in generated code as in a constant evaluation.
#include <stdint.h>
#include <stdio.h>
enum class Kind : uint8_t { None, One, Two, Three };
struct Slot {
    uint32_t index : 5;
    int32_t delta : 6;
    Kind kind : 2;
    bool used : 1;
    uint64_t hash : 50;
    constexpr unsigned advance() { return index += 7; }
    constexpr int move(int by) { return delta = delta + by; }
};
struct Default { unsigned low : 3 = 13; int copy = low; };
constexpr unsigned wrapped() { Slot s{}; s.index = 30; return s.advance(); }
constexpr int moved() { Slot s{}; return s.move(40); }
static_assert(wrapped() == 5 && moved() == -24);
__attribute__((noinline)) unsigned advance(Slot &s) { return s.advance(); }
__attribute__((noinline)) int move(Slot &s, int by) { return s.move(by); }
__attribute__((noinline)) uint64_t rehash(Slot &s, uint64_t h) { return s.hash = h * 0x9e3779b97f4a7c15u; }
__attribute__((noinline)) Kind next(Slot &s) { return s.kind = static_cast<Kind>(static_cast<int>(s.kind) + 1); }
int main() {
    Slot s{};
    s.index = 30;
    unsigned index = advance(s);
    int delta = move(s, 40);
    printf("%u %u %d %d\n", index, s.index, delta, s.delta);
    uint64_t h = rehash(s, 77);
    printf("%d %d\n", h == s.hash, (int)(h >> 50));
    int a = static_cast<int>(next(s)), b = static_cast<int>(next(s)), c = static_cast<int>(next(s)), d = static_cast<int>(next(s));
    printf("%d %d %d %d\n", a, b, c, d);
    unsigned copy = s.index = 35;
    printf("%u %u\n", s.index, copy);
    auto set = [&](unsigned v) { return s.index = v; };
    printf("%u %d\n", set(40), Default{}.copy);
    return 0;
}

// A constexpr variable, and a const integer one with a constant value,
// is initialised by its initialiser converted to the variable's type
// ([dcl.init]/17, [conv.integral]): every use wider than the variable
// sees that value, and so does an index made with it.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
constexpr unsigned none = -1;            // 4294967295
constexpr uint16_t mask16 = ~0;          // 65535
constexpr uint8_t byteMax = -1;          // 255
constexpr int allBits = 0xffffffff;      // -1
constexpr char high = 200;               // -56
constexpr signed char low = 0x80;        // -128
constexpr bool flagged = 0x300 & 0x100;  // true
constexpr bool fraction = 0.25;          // true
constexpr int truncatedValue = -2.75;    // -2
constexpr uint64_t wide = -1;
constexpr unsigned parenthesized = (unsigned)-2;
struct Table {
    static constexpr unsigned notFound = -1;
    static constexpr uint8_t limit = 511;
};
template <typename T> struct Limits { static constexpr T most = ~0; };
template <typename T> constexpr T everyBit = -1;
constexpr uint16_t copied = everyBit<int>;

static_assert(none == 4294967295L);
static_assert(none > 0 && mask16 == 65535 && byteMax == 255 && allBits < 0 && high == -56 && low == -128);
static_assert(flagged == true && fraction && flagged + 1 == 2);
static_assert(truncatedValue == -2 && wide > 0 && Table::notFound + 1L == 4294967296L && Table::limit == 255);
static_assert(Limits<uint8_t>::most == 255 && Limits<uint16_t>::most + 1 == 65536 && Limits<int>::most == -1);
static_assert(everyBit<uint16_t> == 65535 && everyBit<unsigned> == 4294967295L && copied == 65535);

static int table[65536];
#define OUT __attribute__((noinline))
OUT static int lookup(uint64_t hash) { return table[hash & mask16]; }
OUT static bool isMask(uint16_t x) { return x == mask16; }
OUT static bool isByteMax(uint8_t x) { return x == byteMax; }
OUT static uint64_t widest() { return none; }
OUT static size_t find() { return Table::notFound; }
OUT static double real() { return none; }
OUT static long widen(long x) { return x; }
OUT static long local(long x) {
    constexpr uint8_t inner = -2;
    const unsigned most = -1;
    const uint8_t cut = 0x1ff;
    static constexpr uint16_t half = 0x18000;
    auto captured = [](long y) { return y + inner + most; };
    return captured(x) + cut + half;
}

int main() {
    volatile uint16_t v16 = 0xffff;
    volatile uint8_t v8 = 0xff;
    table[0x5678] = 42;
    printf("%d %d %d\n", lookup(0x9e3779b912345678ull), isMask(v16), isByteMax(v8));
    printf("%llu %llu %.0f\n", (unsigned long long)widest(), (unsigned long long)find(), real());
    printf("%ld %ld %ld %ld %ld\n", widen(allBits), widen(high), widen(low), widen(parenthesized), widen(copied));
    printf("%d %d %d %ld\n", (int)flagged, (int)fraction, truncatedValue, local(1));
    printf("%d %ld\n", Limits<uint8_t>::most, widen(everyBit<unsigned>));
    return 0;
}

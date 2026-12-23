// auto &[a, b] = s: each name is the member of s itself, a bit-field too
// ([dcl.struct.bind]/5), with the member's type.
#include <cstdio>
#include <string>
#include <type_traits>
#include <utility>

struct Bits { unsigned low : 3; unsigned mid : 5; unsigned high : 8; int plain; };
struct Wide { int sign : 5; unsigned long big : 40; bool flag : 1; mutable int count : 4; int &there; };
struct Named { std::string name; int number; };
struct Base { int one; int two : 7; };
struct Derived : Base {};
struct Point { int x, y; };

static Bits made() { return {1, 2, 3, 4}; }
template <class T> static int sum(T &t) { auto &[a, b, c, d] = t; a += 1; return a + b + c + d; }
static int copies;
struct Counted { Counted() {} Counted(const Counted &) { copies++; } };
struct Two { Counted c; int n; };

int main() {
    Bits bits{5, 17, 200, -3};
    auto &[low, mid, high, plain] = bits;
    static_assert(std::is_same_v<decltype(low), unsigned>);
    static_assert(std::is_same_v<decltype(plain), int>);
    static_assert(std::is_same_v<decltype((plain)), int &>);
    mid = 9;
    high += 1;
    plain = 4;
    std::printf("%u %u %u %d\n", bits.low, bits.mid, bits.high, bits.plain);
    bits.low = 2;
    std::printf("%u %u\n", (unsigned)low, low + mid++);
    const int added = sum(bits);
    std::printf("%d %u\n", added, bits.low);

    int there = 5;
    Wide wide{-7, 1ul << 39, true, 3, there};
    const auto &[sign, big, flag, count, reference] = wide;
    static_assert(std::is_same_v<decltype(sign), const int>);
    static_assert(std::is_same_v<decltype(big), const unsigned long>);
    static_assert(std::is_same_v<decltype(reference), int &>);
    count = 6;
    reference++;
    wide.sign = 3;
    std::printf("%d %lu %d %d %d\n", (int)sign, (unsigned long)big, (int)flag, (int)count, there);

    auto [a, b, c, d] = made();
    a = 7;
    b ^= 31;
    std::printf("%u %u %u %d\n", (unsigned)a, (unsigned)b, (unsigned)c, d);
    auto copied = [a, d, e = b] { return a + d + e; };
    auto referred = [&d] { return ++d; };
    a = 0;
    const int inner = referred();
    std::printf("%u %d %d\n", copied(), inner, d);

    Derived derived;
    auto &[one, two] = derived;
    one = 1;
    two = -2;
    std::printf("%d %d\n", derived.one, derived.two);

    auto [name, number] = Named{"a name", 3};
    auto &&[name2, number2] = Named{"another", 4};
    std::string taken = std::move(name);
    name2 += "!";
    auto text = [&] { return name2 + taken; };
    std::printf("%s %d %d\n", text().c_str(), number, number2);

    Two two2{{}, 5};
    auto &[counted, n] = two2;
    auto held = [&] { return &counted == &two2.c ? n : -1; };
    std::printf("%d %d\n", held(), copies);

    Point points[] = {{1, 2}, {3, 4}};
    int total = 0;
    for (auto &[x, y] : points) { std::swap(x, y); total += x * 10 + y; }
    for (const auto &[x, y] : points) total += [x = x, y = y] { return x - y; }();
    constexpr Point fixed{8, 9};
    const auto &[fx, fy] = fixed;
    std::printf("%d %d %d\n", total, points[0].x, fx + fy);
    return 0;
}

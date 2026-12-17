// A function inlined into its own arguments (`a + b + c`, `max(x,
// max(y, z))`), a load made in the register of the local it is stored to
// (`n = n->next`), and classes passed and returned by their bytes when
// only their assignment is their own (std::span, std::pair,
// std::optional of a trivial type): the values stay as they were.
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <optional>
#include <span>
#include <string>
#include <tuple>
#include <utility>

struct LU { int v; int raw() const { return v; } };
static inline LU operator+(const LU &a, const LU &b) { LU r; r.v = a.raw() + b.raw(); return r; }
template <typename T> inline const T &largest(const T &a, const T &b) { return a < b ? b : a; }
static inline int twice(int x) { int t = x; t *= 2; return t; }

__attribute__((noinline)) int sum4(LU a, LU b, LU c, LU d) { LU s = a + b + c + d; return s.v; }
__attribute__((noinline)) unsigned long top3(unsigned long x, unsigned long y, unsigned long z) { return largest(x, largest(y, largest(z, 7ul))); }
__attribute__((noinline)) int nested(int x) { return twice(twice(twice(x) + 1) + twice(x + 3)); }

struct Node { Node *next; int value; int flags; };
__attribute__((noinline)) long listSum(Node *n) { long s = 0; while (n) { if (n->flags & 2) s += n->value; n = n->next; } return s; }
__attribute__((noinline)) Node *lastOf(Node *n) { Node *last = n; while (n) { last = n; n = n->next; } return last; }

template <typename T> std::span<uint8_t> bytesOf(T &value) { return std::span<uint8_t>(reinterpret_cast<uint8_t *>(&value), sizeof(value)); }
struct Packed { uint8_t storage[6]; uintptr_t get() const { uintptr_t value = 0; std::span<uint8_t> to = bytesOf(value); memcpy(to.data(), storage, 6); return value; } };
__attribute__((noinline)) uintptr_t unpack(const Packed &p) { return p.get(); }
__attribute__((noinline)) size_t spanSum(std::span<const int> s) { size_t t = 0; for (int x : s) t += x; return t; }
__attribute__((noinline)) std::pair<int, long> makePair(int a) { return {a, a * 10L}; }
__attribute__((noinline)) long usePair(std::pair<int, long> p) { return p.first + p.second; }
__attribute__((noinline)) std::optional<LU> maybe(int a) { if (a > 0) return LU{a}; return std::nullopt; }
__attribute__((noinline)) int useMaybe(std::optional<LU> o) { return o ? o->v : -1; }
__attribute__((noinline)) std::tuple<int, double, char> three(int a) { return {a, a / 2.0, 'x'}; }

int main() {
    LU a{1}, b{20}, c{300}, d{4000};
    printf("%d %lu %lu %d\n", sum4(a, b, c, d), top3(3, 9, 5), top3(1, 2, 3), nested(5));
    Node nodes[5];
    for (int i = 0; i < 5; i++) { nodes[i].next = i < 4 ? &nodes[i + 1] : nullptr; nodes[i].value = i * 11; nodes[i].flags = i; }
    printf("%ld %d\n", listSum(nodes), lastOf(nodes)->value);
    Packed p;
    for (int i = 0; i < 6; i++) p.storage[i] = uint8_t(0x10 + i);
    int numbers[] = { 4, 5, 6, 7 };
    printf("%lx %zu\n", (unsigned long)unpack(p), spanSum(numbers));
    printf("%ld %d %d\n", usePair(makePair(4)), useMaybe(maybe(3)), useMaybe(maybe(-2)));
    auto t = three(7);
    printf("%d %.1f %c\n", std::get<0>(t), std::get<1>(t), std::get<2>(t));
    std::pair<std::string, int> named{"hello", 3};
    auto copied = named;
    auto moved = std::move(named);
    std::optional<std::string> text = std::string("abc");
    auto text2 = text;
    printf("%s %d %s %s\n", copied.first.c_str(), moved.second, moved.first.c_str(), text2->c_str());
    return 0;
}

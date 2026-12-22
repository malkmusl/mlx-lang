// A variant's storage is aligned for its most aligned alternative (an
// alignas(32) or alignas(64) one too).
#include <variant>
#include <cstdio>
#include <cstdint>
struct alignas(32) W { int v[8]; };
struct alignas(64) Line { char c[64]; };
int main() {
    std::variant<char, W> a = W{{1, 2, 3, 4, 5, 6, 7, 8}};
    printf("W aligned %d alignof %zu v[7] %d\n", (int)((uintptr_t)&std::get<W>(a) % 32 == 0), alignof(decltype(a)), std::get<W>(a).v[7]);
    std::variant<int, Line> b[3];
    int ok = 1;
    for (auto &x : b) {
        x = Line{};
        ok &= (uintptr_t)&std::get<Line>(x) % 64 == 0;
    }
    printf("Line aligned %d alignof %zu\n", ok, alignof(std::variant<int, Line>));
    return 0;
}

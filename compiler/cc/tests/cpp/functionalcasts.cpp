// `(int(size_t(n) % 8) + 1)`: a cast in parentheses, whose operand
// starts with a type's name, is an expression, no function type.
#include <cstddef>
#include <cstdint>
#include <cstdio>

template<class... T> static int offsets(const T &...t) { return (int(uintptr_t(&t) % alignof(T)) + ...) + (int(sizeof(t) - 1) + ...); }

int main() {
    int n = 17;
    printf("%d %d %d\n", (int(size_t(n) % 8) + 1), (int(unsigned(n) / 2) * 3), (bool(int(n) - 17) ? 1 : 2));
    printf("%zu %zu\n", sizeof(int(char(n) + 1)), sizeof(int (*)(int(int))));
    printf("%d\n", offsets(1, 'c', 2.0));
    return 0;
}

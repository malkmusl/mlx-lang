// The address of an array in C++: its type in deduction and overload
// resolution, through references, in constant expressions and std::begin's
// kin.
#include <stdio.h>
#include <iterator>
#include <type_traits>
template <typename T> struct Name { static const char *get() { return "other"; } };
template <typename T> struct Name<T *> { static const char *get() { return "pointer"; } };
template <typename T, size_t N> struct Name<T (*)[N]> { static const char *get() { return "pointer to array"; } };
template <typename T> const char *name(T) { return Name<T>::get(); }
template <typename T, size_t N> constexpr size_t length(T (*)[N]) { return N; }
static int which(const void *) { return 1; }
static int which(int (*)[3]) { return 2; }
struct Buffer {
    char bytes[16]; int count;
    char *end() { return reinterpret_cast<char *>(&bytes + 1); }
    auto whole() const { return &bytes; }
};
constexpr int numbers[] = { 4, 5, 6, 7 };
static_assert(length(&numbers) == 4 && (*&numbers)[2] == 6 && sizeof(*&numbers) == 16);
static_assert(std::is_same_v<decltype(&numbers), const int (*)[4]>);
static const int (*const table)[4] = &numbers;
int main() {
    int list[3] = { 1, 2, 3 };
    int (&reference)[3] = list;
    auto pointer = &list;
    auto [a, b, c] = *&list;
    printf("%s, %s, %s\n", name(&list), name(&list[0]), name(&reference));
    printf("%d %d %d\n", which(&list), which(list), which(&numbers));
    printf("%d %d %d\n", (int)((char *)(&reference + 1) - (char *)list), (int)sizeof(*pointer), a + b + c);
    Buffer buffer {};
    printf("%d %d\n", (int)(buffer.end() - buffer.bytes), (int)sizeof(*buffer.whole()));
    int total = 0;
    for (int x : *pointer) total += x;
    for (int x : *table) total += x;
    auto capture = [&] { return (int)length(&list) + (*&list)[2]; };
    printf("%d %d %d\n", total, capture(), (int)std::size(*&numbers));
    void *raw = &list;
    printf("%d %d\n", raw == list, static_cast<int *>(raw)[1]);
    return 0;
}

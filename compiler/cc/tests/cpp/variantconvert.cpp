// std::variant's converting constructor and assignment pick the
// alternative overload resolution picks, without narrowing (3.5f into
// variant<int, double> is a double, "abc" into variant<bool, string> a
// string); assigning to the alternative held assigns it (operator= runs),
// also from a variant holding the same one, and from a value that is
// the alternative itself (the allocator scribbles over freed memory).
#include <variant>
#include <string>
#include <cstdio>
#include <cstring>
#include <cstddef>
alignas(16) static char heap[1 << 20];
static size_t used;
extern "C" void *malloc(size_t n) { size_t *p = (size_t *)(heap + used); used += (n + 31) & ~(size_t)15; p[0] = n; return p + 2; }
extern "C" void free(void *q) { if (q) { size_t *p = (size_t *)q - 2; memset(q, 'Z', p[0]); } }
extern "C" void *calloc(size_t a, size_t b) { void *p = malloc(a * b); memset(p, 0, a * b); return p; }
extern "C" void *realloc(void *q, size_t n) { void *p = malloc(n); if (q) memcpy(p, q, ((size_t *)q)[-2] < n ? ((size_t *)q)[-2] : n); return p; }
struct T {
    int v;
    T(int v) : v(v) {}
    T(const T &o) : v(o.v) {}
    T &operator=(const T &o) { v = o.v; printf("assigned %d\n", v); return *this; }
};
int main() {
    std::variant<int, double> a = 3.5f;
    printf("float -> index %zu\n", a.index());
    std::variant<bool, std::string> b = "abc";
    printf("literal -> index %zu\n", b.index());
    std::variant<long, char> c = 'x';
    printf("char -> index %zu\n", c.index());
    std::variant<int, double, std::string> m = 7;
    printf("int -> index %zu\n", m.index());
    m = 2.0f;
    printf("float -> index %zu %g\n", m.index(), std::get<double>(m));
    m = std::string("s");
    printf("string -> index %zu\n", m.index());
    std::variant<int, std::string> d = std::string("hello world, long enough to be on the heap");
    d = std::get<std::string>(d);
    printf("self assign: %s\n", std::get<std::string>(d).c_str());
    std::variant<int, T> e = T(5);
    T &inner = std::get<T>(e);
    e = inner;
    std::variant<int, T> f = T(6);
    e = f;
    printf("v=%d\n", std::get<T>(e).v);
    return 0;
}

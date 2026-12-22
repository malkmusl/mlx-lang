// std::string's append, insert and replace given bytes of the string
// itself: u.append(u), s += s.c_str() + 8, s.insert(0, s.c_str() + 2),
// append(It, It) over the string's own range, append(string_view) of
// itself. The allocator below scribbles 'Z' over what free() is given,
// so a copy made from the old buffer after it was freed shows as Zs;
// the reserved cases show a copy made after the bytes were shifted.
#include <string>
#include <string_view>
#include <cstdio>
#include <cstring>
#include <cstddef>
alignas(16) static char heap[1 << 20];
static size_t used;
extern "C" void *malloc(size_t n) { size_t *p = (size_t *)(heap + used); used += (n + 31) & ~(size_t)15; p[0] = n; return p + 2; }
extern "C" void free(void *q) { if (q) { size_t *p = (size_t *)q - 2; memset(q, 'Z', p[0]); } }
extern "C" void *calloc(size_t a, size_t b) { void *p = malloc(a * b); memset(p, 0, a * b); return p; }
extern "C" void *realloc(void *q, size_t n) { void *p = malloc(n); if (q) memcpy(p, q, ((size_t *)q)[-2] < n ? ((size_t *)q)[-2] : n); return p; }
int main() {
    std::string u("0123456789abcdef"); u.append(u); printf("append self %s\n", u.c_str());
    std::string v("0123456789abcdef"); v += v.c_str() + 8; printf("+= tail %s\n", v.c_str());
    std::string w("0123456789abcdef"); w.append(w.c_str() + 3, 5); printf("append part %s\n", w.c_str());
    std::string x("0123456789abcdef"); x.append(x.begin(), x.end()); printf("append range %s\n", x.c_str());
    std::string y("0123456789abcdef"); y.append(std::string_view(y)); printf("append view %s\n", y.c_str());
    std::string z("0123456789abcdef"); z += std::string_view(z).substr(4); printf("+= view %s\n", z.c_str());
    std::string s("abcdef"); s.reserve(100); s.insert(0, s.c_str() + 2); printf("insert reserved %s\n", s.c_str());
    std::string t("abcdef"); t.reserve(100); t.replace(0, 1, t.c_str() + 3); printf("replace reserved %s\n", t.c_str());
    std::string a("abcdefghijklmno"); a.insert(0, a.c_str() + 10); printf("insert grown %s\n", a.c_str());
    std::string b("abcdef"); b.insert(2, b); printf("insert self %s\n", b.c_str());
    std::string c("abcdef"); c.replace(1, 2, c); printf("replace self %s\n", c.c_str());
    return 0;
}

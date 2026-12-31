// What the library does by blocks of bytes, by selection and with a buffer:
// copies that overlap, elements that are only movable, that count their
// copies, that are volatile or a float, base classes with a member in their
// padding, fills with a value wider than the element, the same in constant
// expressions; stable_sort, partial_sort and nth_element against a plain
// sort; searches at the ends; hashes; numbers as text at their limits.
#include <algorithm>
#include <charconv>
#include <climits>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <list>
#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <unordered_map>
#include <vector>
#include <sys/resource.h>

static uint64_t state = 88172645463325252ull;
static unsigned rnd() { state ^= state << 13; state ^= state >> 7; state ^= state << 17; return (unsigned)(state >> 11); }
static int failures;
#define CHECK(what) do { if (!(what)) { failures++; printf("line %d: %s\n", __LINE__, #what); } } while (0)

struct Counted { static int copies, moves, alive; int v; Counted(int v = 0) : v(v) { alive++; } Counted(const Counted &o) : v(o.v) { copies++; alive++; } Counted(Counted &&o) noexcept : v(o.v) { o.v = -1; moves++; alive++; } Counted &operator=(const Counted &o) { v = o.v; copies++; return *this; } Counted &operator=(Counted &&o) noexcept { v = o.v; if (&o != this) o.v = -1; moves++; return *this; } ~Counted() { alive--; } };
int Counted::copies, Counted::moves, Counted::alive;
struct MoveOnly { int v; MoveOnly(int v = 0) : v(v) {} MoveOnly(const MoveOnly &) = delete; MoveOnly &operator=(const MoveOnly &) = delete; MoveOnly(MoveOnly &&) = default; MoveOnly &operator=(MoveOnly &&) = default; };
struct Base { Base() {} int a = 1; char b = 2; };
struct Derived : Base { char c = 9; };
struct Plain { int key; short order; char tail; };
struct Wide { long a[5]; };

// Two arrays sorted as one: the iterator's reference is a stand-in that
// assigns through to both, and only its value_type holds an element.
struct Pair { int key, tag; };
struct Both {
    int *key, *tag;
    operator Pair() const { return { *key, *tag }; }
    const Both &operator=(const Both &o) const { *key = *o.key; *tag = *o.tag; return *this; }
    const Both &operator=(const Pair &o) const { *key = o.key; *tag = o.tag; return *this; }
    Both(int *key, int *tag) : key(key), tag(tag) {}
    Both(const Both &) = default;
    friend void swap(Both a, Both b) { std::swap(*a.key, *b.key); std::swap(*a.tag, *b.tag); }
};
struct BothAt {
    typedef Pair value_type; typedef ptrdiff_t difference_type; typedef Both reference; typedef void pointer; typedef std::random_access_iterator_tag iterator_category;
    int *key, *tag;
    Both operator*() const { return Both(key, tag); }
    BothAt &operator++() { ++key; ++tag; return *this; } BothAt &operator--() { --key; --tag; return *this; }
    BothAt operator++(int) { BothAt was = *this; ++*this; return was; } BothAt operator--(int) { BothAt was = *this; --*this; return was; }
    BothAt &operator+=(ptrdiff_t n) { key += n; tag += n; return *this; } BothAt &operator-=(ptrdiff_t n) { return *this += -n; }
    BothAt operator+(ptrdiff_t n) const { return { key + n, tag + n }; } BothAt operator-(ptrdiff_t n) const { return { key - n, tag - n }; }
    ptrdiff_t operator-(const BothAt &o) const { return key - o.key; }
    bool operator==(const BothAt &o) const { return key == o.key; } bool operator!=(const BothAt &o) const { return key != o.key; }
    bool operator<(const BothAt &o) const { return key < o.key; } bool operator<=(const BothAt &o) const { return key <= o.key; }
    bool operator>(const BothAt &o) const { return key > o.key; } bool operator>=(const BothAt &o) const { return key >= o.key; }
};
struct ByKey {
    static int key(const Pair &v) { return v.key; }
    static int key(const Both &v) { return *v.key; }
    template <class A, class B> bool operator()(const A &a, const B &b) const { return key(a) < key(b); }
};

template <class T> static void overlaps() {
    for (int n = 0; n < 40; n++) for (int shift = 0; shift < 5; shift++) {
        T a[64], want[64];
        for (int i = 0; i < 64; i++) a[i] = want[i] = (T)(i + 1);
        for (int i = 0; i < n; i++) want[4 + i] = (T)(4 + shift + i + 1);
        CHECK(std::copy(a + 4 + shift, a + 4 + shift + n, a + 4) == a + 4 + n);
        CHECK(!memcmp(a, want, sizeof a));
        for (int i = 0; i < 64; i++) a[i] = want[i] = (T)(i + 1);
        for (int i = n; i-- > 0;) want[4 + shift + i] = want[4 + i];
        CHECK(std::copy_backward(a + 4, a + 4 + n, a + 4 + shift + n) == a + 4 + shift);
        CHECK(!memcmp(a, want, sizeof a));
    }
}

constexpr int inConstants() {
    int a[24] = {}, b[24] = {};
    for (int i = 0; i < 24; i++) a[i] = (i * 7) % 24;
    std::copy(a, a + 24, b);
#ifdef __mlxcc__
    std::stable_sort(b, b + 24); // (constexpr from C++26 on, here always)
#else
    std::sort(b, b + 24);
#endif
    std::partial_sort(a, a + 5, a + 24);
    char c[8] = {};
    std::fill(c, c + 8, 'x');
    std::copy_backward(c, c + 3, c + 8);
    std::string_view s("find the needle here");
    return (std::equal(a, a + 5, b) && c[7] == 'x' ? 100 : 0) + (int)s.find("needle") + (s.compare("find the needle hera") > 0) + (int)(s.find('z') == std::string_view::npos);
}
static_assert(inConstants() == 111);

template <class T> static std::vector<T> some(int n, unsigned few) { std::vector<T> v; for (int i = 0; i < n; i++) v.push_back((T)(rnd() % few)); return v; }

int main() {
    overlaps<char>(); overlaps<short>(); overlaps<int>(); overlaps<double>();
    { MoveOnly a[5] = { 1, 2, 3, 4, 5 }, b[5]; std::move(a, a + 5, b); std::move_backward(b, b + 4, b + 5); std::move(a, a + 1, b); CHECK(b[0].v == 1 && b[1].v == 1 && b[4].v == 4); }
    { Derived d; Base source; memset((char *)&source + 5, 0x55, 3); source.a = 5; std::copy(&source, &source + 1, static_cast<Base *>(&d)); std::copy_backward(&source, &source + 1, static_cast<Base *>(&d) + 1); CHECK(d.a == 5 && d.c == 9); }
    { volatile int a[4] = { 1, 2, 3, 4 }; int b[4]; std::copy(a, a + 4, b); CHECK(b[3] == 4); std::fill(a, a + 4, 7); CHECK(a[2] == 7); }
    { float a[2] = { 0.0f, 1.0f }, b[2] = { -0.0f, 1.0f }; CHECK(std::equal(a, a + 2, b)); float z = 0.0f / a[0]; a[1] = b[1] = z; CHECK(!std::equal(a, a + 2, b)); std::vector<float> x(a, a + 2), y(a, a + 2); CHECK(x != y); }
    { unsigned char a[9]; std::fill(a, a + 9, 0x1ff); CHECK(a[8] == 0xff); std::fill_n(a, 4, 300); CHECK(a[3] == 44 && a[4] == 0xff); CHECK(std::fill_n(a, 0, 1) == a && std::fill_n(a, -3, 1) == a && a[0] == 44); bool t[3]; std::fill(t, t + 3, 2); CHECK(t[2] == true && *(unsigned char *)&t[2] == 1); signed char s[2]; std::fill(s, s + 2, -1.0); CHECK(s[1] == -1); }
    { int a[3] = { 1, 2, 3 }; long b[3]; std::copy(a, a + 3, b); CHECK(b[2] == 3); CHECK(std::equal(a, a + 3, b)); int *none = nullptr; CHECK(std::copy(none, none, a) == a && std::equal(none, none, none)); CHECK(std::copy_n(a, 2, b) == b + 2 && std::copy_n(a, 0, b) == b); }

    // vector, against a plain array of the same steps.
    for (int round = 0; round < 300; round++) {
        std::vector<int> v; std::vector<Counted> c; int want[4096]; int n = 0;
        for (int step = 0; step < 30; step++) {
            int at = n ? (int)(rnd() % (unsigned)(n + 1)) : 0, k = (int)(rnd() % 9), x = (int)rnd();
            switch (rnd() % 8) {
            case 0: v.insert(v.begin() + at, x); c.insert(c.begin() + at, x); memmove(want + at + 1, want + at, sizeof(int) * (size_t)(n - at)); want[at] = x; n++; break;
            case 1: v.insert(v.begin() + at, (size_t)k, x); c.insert(c.begin() + at, (size_t)k, x); memmove(want + at + k, want + at, sizeof(int) * (size_t)(n - at)); for (int i = 0; i < k; i++) want[at + i] = x; n += k; break;
            case 2: if (at < n) { v.erase(v.begin() + at); c.erase(c.begin() + at); memmove(want + at, want + at + 1, sizeof(int) * (size_t)(n - at - 1)); n--; } break;
            case 3: { if (k > n - at) k = n - at; v.erase(v.begin() + at, v.begin() + at + k); c.erase(c.begin() + at, c.begin() + at + k); memmove(want + at, want + at + k, sizeof(int) * (size_t)(n - at - k)); n -= k; break; }
            case 4: v.resize((size_t)(n + k)); c.resize((size_t)(n + k)); for (int i = 0; i < k; i++) want[n + i] = 0; n += k; break;
            case 5: v.resize((size_t)at, 5); c.resize((size_t)at, 5); n = at; break;
            case 6: { std::vector<int> w = v; std::vector<Counted> d = c; v = w; c = d; v.shrink_to_fit(); break; }
            default: { int t[5] = { x, 1, 2, 3, 4 }; v.insert(v.begin() + at, t, t + 5); c.insert(c.begin() + at, t, t + 5); memmove(want + at + 5, want + at, sizeof(int) * (size_t)(n - at)); memcpy(want + at, t, sizeof t); n += 5; }
            }
            CHECK((int)v.size() == n && (int)c.size() == n);
            CHECK(n == 0 || !memcmp(v.data(), want, sizeof(int) * (size_t)n));
            for (int i = 0; i < n; i++) if (c[(size_t)i].v != want[i]) { CHECK(!"the counted ones"); break; }
        }
    }
    CHECK(Counted::alive == 0);
    { std::vector<int> v = { 1, 2, 3, 4, 5, 6, 7, 8 }; v.push_back(v[0]); CHECK(v.back() == 1); v.insert(v.begin(), v[3]); CHECK(v[0] == 4); v.assign((size_t)20, v[1]); CHECK(v.size() == 20 && v[19] == 1); std::list<int> l = { 7, 8, 9 }; v.assign(l.begin(), l.end()); CHECK(v.size() == 3 && v[2] == 9); std::vector<int> w(l.begin(), l.end()); CHECK(w == v); w[1] = 0; CHECK(w != v); std::vector<int> none, more(none); CHECK(none == more && more.empty()); int t[3] = { 3, 2, 1 }; v.assign(t, t + 3); CHECK(v[0] == 3 && v.size() == 3); v.assign(t, t); CHECK(v.empty()); std::vector<char> b((size_t)5, 'q'); b.resize(9, 'r'); CHECK(b[4] == 'q' && b[8] == 'r'); std::vector<std::unique_ptr<int>> u; for (int i = 0; i < 9; i++) u.push_back(std::make_unique<int>(i)); u.erase(u.begin()); CHECK(*u[7] == 8); }

    { std::vector<int> v = { 5, 6, 7, 8 }; v.shrink_to_fit(); v.resize(100, v[0]); for (int i = 4; i < 100; i++) CHECK(v[(size_t)i] == 5); v.assign(v.begin() + 1, v.end()); CHECK(v.size() == 99 && v[0] == 6 && v[2] == 8 && v[3] == 5); }

    // The orders.
    for (int n = 0; n < 140; n++) for (unsigned few : { 3u, 1000000u }) {
        std::vector<int> v = some<int>(n, few), sorted = v, s = v;
        for (size_t i = 1; i < sorted.size(); i++) for (size_t k = i; k > 0 && sorted[k] < sorted[k - 1]; k--) std::swap(sorted[k], sorted[k - 1]);
        std::sort(s.begin(), s.end()); CHECK(s == sorted);
        s = v; std::stable_sort(s.begin(), s.end()); CHECK(s == sorted);
        s = v; std::sort(s.rbegin(), s.rend()); std::reverse(s.begin(), s.end()); CHECK(s == sorted);
        s = v; std::stable_sort(s.rbegin(), s.rend()); std::reverse(s.begin(), s.end()); CHECK(s == sorted);
        for (int m = 0; m <= n; m += 1 + n / 7) {
            s = v; std::partial_sort(s.begin(), s.begin() + m, s.end()); CHECK(std::equal(s.begin(), s.begin() + m, sorted.begin())); std::sort(s.begin(), s.end()); CHECK(s == sorted);
            s = v; std::nth_element(s.begin(), s.begin() + m, s.end());
            if (m < n) { CHECK(s[(size_t)m] == sorted[(size_t)m]); for (int i = 0; i < n; i++) if (i < m ? s[(size_t)i] > s[(size_t)m] : s[(size_t)i] < s[(size_t)m]) { CHECK(!"nth_element"); break; } }
            std::sort(s.begin(), s.end()); CHECK(s == sorted);
        }
        std::vector<Plain> p; for (int i = 0; i < n; i++) p.push_back({ v[(size_t)i], (short)i, 't' });
        std::stable_sort(p.begin(), p.end(), [](const Plain &a, const Plain &b) { return a.key < b.key; });
        for (int i = 1; i < n; i++) if (p[(size_t)i - 1].key > p[(size_t)i].key || (p[(size_t)i - 1].key == p[(size_t)i].key && p[(size_t)i - 1].order >= p[(size_t)i].order)) { CHECK(!"not stable"); break; }
        std::vector<Counted> c; for (int x : v) c.push_back(x);
        std::stable_sort(c.begin(), c.end(), [](const Counted &a, const Counted &b) { return a.v < b.v; });
        for (int i = 0; i < n; i++) if (c[(size_t)i].v != sorted[(size_t)i]) { CHECK(!"stable_sort of the counted"); break; }
        std::vector<std::unique_ptr<int>> u; for (int x : v) u.push_back(std::make_unique<int>(x));
        std::stable_sort(u.begin(), u.end(), [](const auto &a, const auto &b) { return *a < *b; });
        for (int i = 0; i < n; i++) if (*u[(size_t)i] != sorted[(size_t)i]) { CHECK(!"stable_sort of owners"); break; }
        std::vector<std::string> t, q; for (int x : v) t.push_back(std::to_string(x)); q = t; std::sort(t.begin(), t.end()); std::stable_sort(q.begin(), q.end()); CHECK(t == q);
    }
    CHECK(Counted::alive == 0);
    { std::vector<Wide> w; for (long i = 0; i < 100; i++) w.push_back({ { i * 37 % 100, i, 0, 0, i } }); std::stable_sort(w.begin(), w.end(), [](const Wide &a, const Wide &b) { return a.a[0] < b.a[0]; }); for (long i = 0; i < 100; i++) CHECK(w[(size_t)i].a[0] == i && w[(size_t)i].a[1] == w[(size_t)i].a[4]); }
    for (int n : { 2, 9, 16, 17, 40, 200 }) for (int op = 0; op < 4; op++) {
        int key[200], tag[200]; long sum = 0, want = 0;
        for (int i = 0; i < n; i++) { key[i] = i * 37 % 53; tag[i] = key[i] * 1000 + i; want += tag[i]; }
        BothAt first = { key, tag }, last = { key + n, tag + n };
        if (op == 0) std::sort(first, last, ByKey()); else if (op == 1) std::stable_sort(first, last, ByKey()); else if (op == 2) std::partial_sort(first, first + n / 2, last, ByKey()); else std::nth_element(first, first + n / 2, last, ByKey());
        for (int i = 0; i < n; i++) { sum += tag[i]; CHECK(tag[i] / 1000 == key[i]); if (i > 0 && op < 2) CHECK(op == 0 ? key[i - 1] <= key[i] : tag[i - 1] < tag[i]); }
        CHECK(sum == want);
    }
    // Comparisons that agree with nothing: no element lost, none from outside.
    for (int kind = 0; kind < 5; kind++) for (int n = 0; n < 200; n += 7) for (int op = 0; op < 4; op++) {
        std::vector<int> v(n + 32, -1); for (int i = 0; i < n; i++) v[(size_t)(16 + i)] = i;
        auto odd = [kind](int a, int b) { return kind == 0 ? false : kind == 4 ? true : kind == 1 ? ((a ^ b) & 4) != 0 : kind == 2 ? (a * 7919 + b) % 3 == 0 : (rnd() & 1) != 0; };
        int *first = v.data() + 16, *last = first + n;
#ifdef __mlxcc__
        if (op == 0) std::sort(first, last, odd); else if (op == 1) std::stable_sort(first, last, odd); else if (op == 2) std::partial_sort(first, first + n / 3, last, odd); else std::nth_element(first, first + n / 3, last, odd);
#else
        (void)odd; // (libstdc++ leaves the range with these.)
#endif
        std::vector<char> seen((size_t)n); for (int i = 0; i < 16; i++) CHECK(v[(size_t)i] == -1 && last[i] == -1);
        for (int *at = first; at != last; ++at) CHECK(*at >= 0 && *at < n && !seen[(size_t)*at]++);
    }
    // No shape that makes selecting quadratic: rising then falling.
    { static long asked; auto count = [](int a, int b) { asked++; return a < b; }; std::vector<int> v; for (int i = 0; i < 20000; i++) v.push_back(i < 10000 ? i : 20000 - i); std::vector<int> w = v; std::nth_element(w.begin(), w.begin() + 10000, w.end(), count); CHECK(asked < 600000); asked = 0; w = v; std::partial_sort(w.begin(), w.begin() + 10, w.end(), count); CHECK(asked < 400000);
      // Nor one made for it (McIlroy's: the answers are chosen so that the pivots are the worst).
      for (int nth = 0; nth < 4000; nth += 333) {
          std::vector<int> value(4000, 4000), order; for (int i = 0; i < 4000; i++) order.push_back(i); int solid = 0, candidate = 0; asked = 0;
          auto worst = [&](int x, int y) { asked++; if (value[(size_t)x] == 4000 && value[(size_t)y] == 4000) value[(size_t)(x == candidate ? x : y)] = solid++; if (value[(size_t)x] == 4000) candidate = x; else if (value[(size_t)y] == 4000) candidate = y; return value[(size_t)x] < value[(size_t)y]; };
          std::nth_element(order.begin(), order.begin() + nth, order.end(), worst); CHECK(asked < 400000);
          for (int i = 3999; i >= 0; i--) if (value[(size_t)i] == 4000) value[(size_t)i] = solid++;
          asked = 0; std::vector<int> plain(4000); for (int i = 0; i < 4000; i++) plain[(size_t)i] = i;
          std::nth_element(value.begin(), value.begin() + nth, value.end(), count); CHECK(asked < 400000 && value[(size_t)nth] == nth);
          for (int i = 0; i < 4000; i++) if (i < nth ? value[(size_t)i] > nth : value[(size_t)i] < nth) { CHECK(!"nth_element of the worst"); break; }
          std::sort(value.begin(), value.end()); CHECK(value == plain);
      } }
    // The trees' searches, against a sorted array.
    for (int round = 0; round < 50; round++) {
        std::multimap<int, int> m; std::vector<int> v; for (int i = 0; i < round * 3; i++) { int k = (int)(rnd() % 40); m.insert({ k, i }); v.insert(std::upper_bound(v.begin(), v.end(), k), k); }
        for (int k = -1; k < 42; k++) { CHECK(std::distance(m.begin(), m.lower_bound(k)) == std::lower_bound(v.begin(), v.end(), k) - v.begin()); CHECK(std::distance(m.begin(), m.upper_bound(k)) == std::upper_bound(v.begin(), v.end(), k) - v.begin()); }
    }
    // stable_sort's room is given back.
    { std::vector<int> v; for (int i = 0; i < 200000; i++) v.push_back((i + 100000) % 200000); struct rusage before, after; getrusage(RUSAGE_SELF, &before); for (int i = 0; i < 300; i++) { std::vector<int> w = v; std::stable_sort(w.begin(), w.end()); CHECK(w[7] == 7); } getrusage(RUSAGE_SELF, &after); CHECK(after.ru_maxrss - before.ru_maxrss < 40000); }

    // Searches.
    { std::string s = "abcabcabd"; CHECK(s.find("abd") == 6 && s.find("") == 0 && s.find("", 9) == 9 && s.find("", 10) == std::string::npos && s.find("abd", 7) == std::string::npos && s.find("abcabcabdx") == std::string::npos && s.find(s) == 0 && s.find('d') == 8 && s.find('d', 9) == std::string::npos && s.find('a', 100) == std::string::npos && s.find("c", std::string::npos) == std::string::npos);
      std::string z("a\0b\0c", 5); CHECK(z.find('\0', 2) == 3 && z.find(std::string("\0c", 2)) == 3); std::string h("\xff\x01\x80"); CHECK(h.find('\x80') == 2 && std::string_view(h).find('\xff') == 0 && std::string_view("\x80") > std::string_view("a"));
      std::string_view v("needle in a haystack with a needle"); CHECK(v.find("needle", 1) == 28 && v.find("needles") == v.npos && v.find("", 34) == 34 && v.find("", 35) == v.npos && std::string_view().find("") == 0 && std::string_view().find('a') == v.npos && std::string_view().find("a") == v.npos); std::u16string_view w(u"wide text"); CHECK(w.find(u"text") == 5 && w.find(u'x') == 7 && w.compare(u"wide") > 0); }
    // Hashes: equal for equal texts however they are held, and spread.
    { std::hash<std::string> h; std::hash<std::string_view> g; std::unordered_map<size_t, int> seen; char padded[64]; int same = 0; for (int n = 0; n < 40; n++) for (int off = 0; off < 3; off++) { memset(padded, 'k', sizeof padded); padded[off + n] = (char)rnd(); std::string s((size_t)n, 'k'); CHECK(h(s) == g(std::string_view(padded + off, (size_t)n))); } for (int i = 0; i < 20000; i++) same += seen[h("key" + std::to_string(i))]++ != 0; CHECK(same == 0); std::string a(1, '\0'), b(2, '\0'); CHECK(h(a) != h(b) && h(a) != h("")); }
    // Numbers.
    for (long x : { 0L, 9L, 10L, 99L, 100L, 101L, 999L, 1000L, -1L, -10L, -100L, (long)INT_MAX, (long)INT_MIN, LONG_MAX, LONG_MIN }) { char want[32]; snprintf(want, sizeof want, "%ld", x); CHECK(std::to_string(x) == want && std::to_string((int)x) == std::to_string((long)(int)x)); snprintf(want, sizeof want, "%lu", (unsigned long)x); CHECK(std::to_string((unsigned long)x) == want); }
    for (int i = 0; i < 20000; i++) { long x = (long)(((unsigned long)rnd() << 32 | rnd()) >> (rnd() % 64)); if (i & 1) x = -x; char want[32], got[32]; int n = snprintf(want, sizeof want, "%ld", x); auto r = std::to_chars(got, got + n, x); if (r.ec != std::errc() || r.ptr != got + n || memcmp(got, want, (size_t)n)) { CHECK(!"to_chars"); break; } if (std::to_chars(got, got + n - 1, x).ec != std::errc::value_too_large) { CHECK(!"to_chars without room"); break; } long back = 0; auto f = std::from_chars(want, want + n, back); if (f.ec != std::errc() || back != x || f.ptr != want + n) { CHECK(!"from_chars"); break; } }
    { unsigned long u = 7; const char most[] = "18446744073709551615", over[] = "18446744073709551616", longer[] = "00000000000000000000000000000012", much[] = "99999999999999999999999"; CHECK(std::from_chars(most, most + 20, u).ec == std::errc() && u == ULONG_MAX); u = 7; CHECK(std::from_chars(over, over + 20, u).ec == std::errc::result_out_of_range && u == 7); CHECK(std::from_chars(much, much + 23, u).ptr == much + 23 && u == 7); CHECK(std::from_chars(longer, longer + 32, u).ec == std::errc() && u == 12);
      long l = 3; const char low[] = "-9223372036854775808", lower[] = "-9223372036854775809"; CHECK(std::from_chars(low, low + 20, l).ec == std::errc() && l == LONG_MIN); CHECK(std::from_chars(lower, lower + 20, l).ec == std::errc::result_out_of_range); unsigned char b = 1; const char byte[] = "256", hex[] = "ffffffffffffffff", hexer[] = "10000000000000000", rest[] = "12ab"; CHECK(std::from_chars(byte, byte + 3, b).ec == std::errc::result_out_of_range && b == 1); CHECK(std::from_chars(hex, hex + 16, u, 16).ec == std::errc() && u == ULONG_MAX); CHECK(std::from_chars(hexer, hexer + 17, u, 16).ec == std::errc::result_out_of_range); CHECK(std::from_chars(rest, rest + 4, u).ptr == rest + 2 && u == 12); CHECK(std::from_chars(rest + 2, rest + 4, u).ec == std::errc::invalid_argument); CHECK(std::from_chars(rest, rest, u).ec == std::errc::invalid_argument); const char wide[] = "3w5e11264sgsf", wider[] = "3w5e11264sgsg", widest[] = "zzzzzzzzzzzzzz"; CHECK(std::from_chars(wide, wide + 13, u, 36).ec == std::errc() && u == ULONG_MAX); CHECK(std::from_chars(wider, wider + 13, u, 36).ec == std::errc::result_out_of_range && std::from_chars(widest, widest + 13, u, 36).ec == std::errc::result_out_of_range && std::from_chars(widest, widest + 14, u, 36).ptr == widest + 14); char two[70]; CHECK(std::to_chars(two, two + 70, ULONG_MAX, 2).ptr == two + 64 && std::to_chars(two, two + 70, -255, 16).ptr == two + 3 && !memcmp(two, "-ff", 3)); }
    CHECK(std::to_string(LLONG_MAX) == "9223372036854775807" && std::to_string(LLONG_MIN) == "-9223372036854775808" && std::to_string(ULLONG_MAX) == "18446744073709551615" && std::to_string(0.5L) == "0.500000");
    printf("%zu %s\n", std::to_string(1e300).size(), std::to_string(-2.5).c_str());
    printf("%s, %d failures\n", failures ? "bad" : "good", failures);
    return failures != 0;
}

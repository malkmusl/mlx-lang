// The implicit and the defaulted move constructor and move assignment of a
// class with an array member move each element ([class.copy.ctor]/14),
// std::array and arrays of arrays too. The elements were copied, and those
// that can only be moved taken by their bytes: owned and freed twice.
#include <array>
#include <cstdio>
#include <memory>
#include <optional>
#include <tuple>
#include <utility>
#include <vector>
static int live;
struct V {
    int n;
    V(int n = 0) : n(n) { ++live; }
    V(const V& o) : n(o.n) {
        ++live;
        printf("copy%d ", n);
    }
    V(V&& o) : n(o.n) {
        ++live;
        o.n = -1;
        printf("move%d ", n);
    }
    V& operator=(const V& o) {
        n = o.n;
        printf("copy=%d ", n);
        return *this;
    }
    V& operator=(V&& o) {
        n = o.n;
        o.n = -2;
        printf("move=%d ", n);
        return *this;
    }
    ~V() { --live; }
};
struct U {
    int* p;
    explicit U(int* q) : p(q) { }
    U(U&& o) : p(o.p) { o.p = nullptr; }
    ~U() {
        if (p) printf("free%d ", *p);
    }
};
struct Two {
    U u[2];
};
struct Plain {
    V v[2];
};
struct Defaulted {
    std::array<V, 2> v;
    Defaulted(int a, int b) : v { a, b } { }
    Defaulted(Defaulted&&) = default;
    Defaulted& operator=(Defaulted&&) = default;
};
struct Rows {
    V v[2][2];
};
struct Derived : Plain {
    V w;
};
struct Virtual : virtual Plain {
    Virtual() { v[0].n = 5; }
};
struct Owner {
    std::unique_ptr<int> p[2];
};
static Owner chosen(bool first) {
    Owner x, y;
    x.p[0].reset(new int(1));
    y.p[0].reset(new int(2));
    if (first) return x;
    return y;
}
struct Count {
    int n;
    constexpr Count(int n) : n(n) { }
    constexpr Count(const Count& o) : n(o.n + 100) { }
    constexpr Count(Count&& o) : n(o.n + 1) { }
};
struct Counts {
    Count c[2];
};
constexpr int folded() {
    Counts a { { 1, 2 } };
    Counts b = static_cast<Counts&&>(a);
    return b.c[1].n;
}
static_assert(folded() == 3);
template <class T> static void moved(const char* name, T a) {
    printf("%s: ", name);
    T b = std::move(a);
    printf("| ");
    a = std::move(b);
    printf("\n");
}
int main() {
    {
        int x = 5, y = 6;
        Two a { { U(&x), U(&y) } };
        Two b = static_cast<Two&&>(a);
        printf("%d %d ", a.u[0].p != nullptr, b.u[0].p != nullptr);
    }
    printf("\n");
    moved("plain", Plain { { 1, 2 } });
    moved("defaulted", Defaulted(3, 4));
    moved("rows", Rows { { { 1, 2 }, { 3, 4 } } });
    moved("derived", Derived { { { 1, 2 } }, 3 });
    moved("pair", std::pair<Plain, int>(Plain { { 6, 7 } }, 1));
    moved("tuple", std::tuple<std::array<V, 1>>(std::array<V, 1> { 8 }));
    moved("optional", std::optional<Plain>(Plain { { 9, 10 } }));
    {
        Virtual a;
        Virtual b = std::move(a);
        printf("virtual %d %d\n", a.v[0].n, b.v[0].n);
    }
    {
        V v[2] = { 1, 2 };
        auto l = [v] { return v[1].n; };
        printf("| ");
        auto m = std::move(l);
        printf("| %d\n", m());
    }
    {
        std::vector<Owner> list;
        for (int i = 1; i < 4; i++) {
            Owner o;
            o.p[1].reset(new int(i));
            list.push_back(std::move(o));
        }
        for (auto& o : list) printf("%d ", *o.p[1]);
    }
    printf("%d %d live %d\n", *chosen(true).p[0], *chosen(false).p[0], live);
}

// What decltype says of a structured binding ([dcl.struct.bind]): the
// member's or the element's type, const with the binding's own const, never
// a reference where the element is none.
#include <cstdio>
#include <tuple>
#include <utility>
#include <array>
struct M {
    int a;
    const int b;
    int& r;
    mutable int m;
    int arr[2];
};
struct G {
    int x, y;
};
template <int I> int& get(G& g) { return I ? g.y : g.x; }
template <int I> const int& get(const G& g) { return I ? g.y : g.x; }
template <int I> int get(G&& g) { return I ? g.y : g.x; }
namespace std {
template <> struct tuple_size<G> {
    static constexpr int value = 2;
};
template <size_t I> struct tuple_element<I, G> {
    using type = int;
};
}
template <class A, class B> constexpr bool same = std::is_same_v<A, B>;
int f(int&) { return 1; }
int f(const int&) { return 2; }
int main() {
    int n = 1;
    M m { 1, 2, n, 3, { 4, 5 } };
    const M cm = m;
    {
        auto [a, b, r, mu, arr] = m;
        printf("%d%d%d%d%d ", same<decltype(a), int>, same<decltype(b), const int>,
            same<decltype(r), int&>, same<decltype(mu), int>, same<decltype(arr), int[2]>);
        decltype(a) c = a;
        c = 9;
        printf("%d ", a);
    }
    {
        const auto [a, b, r, mu, arr] = m;
        printf("%d%d%d%d%d ", same<decltype(a), const int>, same<decltype(b), const int>,
            same<decltype(r), int&>, same<decltype(mu), int>, same<decltype(arr), const int[2]>);
    }
    {
        const auto& [a, b, r, mu, arr] = m;
        printf("%d%d%d%d ", same<decltype(a), const int>, same<decltype(b), const int>,
            same<decltype(r), int&>, same<decltype(mu), int>);
    }
    {
        auto& [a, b, r, mu, arr] = cm;
        printf("%d%d%d%d ", same<decltype(a), const int>, same<decltype(b), const int>,
            same<decltype(r), int&>, same<decltype(mu), int>);
        printf("%d%d\n", f(a), f(r));
    }
    int ar[2] = { 1, 2 };
    const int car[2] = { 1, 2 };
    int aa[2][2] = {};
    {
        auto [x, y] = ar;
        printf("%d ", same<decltype(x), int>);
        decltype(x) c = x;
        c = 5;
        printf("%d ", x);
        decltype((x)) d = x;
        d = 6;
        printf("%d ", x);
    }
    {
        const auto [x, y] = ar;
        auto& [z, w] = ar;
        const auto& [u, v] = ar;
        auto&& [q, r] = std::move(ar);
        printf("%d%d%d%d ", same<decltype(x), const int>, same<decltype(z), int>,
            same<decltype(u), const int>, same<decltype(q), int>);
    }
    {
        auto& [z, w] = car;
        auto [x, y] = aa;
        auto& [p, q] = aa;
        auto [k, l] = p;
        printf("%d%d%d%d\n", same<decltype(z), const int>, same<decltype(x), int[2]>,
            same<decltype(p), int[2]>, same<decltype(k), int>);
    }
    std::pair<int, int&> pr(1, n);
    std::tuple<int, const int, int&> tu(1, 2, n);
    std::array<int, 2> sa { 1, 2 };
    G g { 1, 2 };
    {
        auto [a, b] = pr;
        const auto [c, d] = pr;
        auto& [e, h] = pr;
        printf("%d%d%d%d%d%d ", same<decltype(a), int>, same<decltype(b), int&>,
            same<decltype(c), const int>, same<decltype(d), int&>, same<decltype(e), int>,
            same<decltype(h), int&>);
    }
    {
        auto [a, b, x] = tu;
        const auto [c, d, y] = tu;
        auto& [e, h, z] = tu;
        printf("%d%d%d%d%d%d%d%d ", same<decltype(a), int>, same<decltype(b), const int>,
            same<decltype(x), int&>, same<decltype(c), const int>, same<decltype(d), const int>,
            same<decltype(y), int&>, same<decltype(e), int>, same<decltype(z), int&>);
    }
    {
        auto [a, b] = sa;
        const auto& [c, d] = sa;
        decltype(a) e = a;
        e = 7;
        printf("%d%d%d ", same<decltype(a), int>, same<decltype(c), const int>, a);
    }
    {
        auto [a, b] = g;
        auto& [c, d] = g;
        const auto [e, h] = g;
        decltype(c) i = c;
        i = 7;
        printf("%d%d%d%d\n", same<decltype(a), int>, same<decltype(c), int>,
            same<decltype(e), const int>, c);
    }
}

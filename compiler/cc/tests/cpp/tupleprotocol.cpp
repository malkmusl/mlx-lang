// A class std::tuple_size is specialized for is bound through its get,
// also when it has as many data members as there are names
// ([dcl.struct.bind]/4): what get returns (a reference, a value) and the
// overload for a const object, an lvalue or an rvalue.
#include <cstdio>
#include <tuple>
#include <utility>
#include <array>
namespace N {
struct Two { int v; int w; };
template<int I> int &get(Two &t) { return I ? t.v : t.w; }
template<int I> int get(const Two &t) { return (I ? t.v : t.w) + 100; }
template<int I> int get(Two &&t) { return (I ? t.v : t.w) + 1000; }
struct Mem { int a = 1, b = 2; template<int I> int get() const & { return I * 10; } template<int I> int get() && { return I * 10 + 5; } };
struct Refs { int a = 1, b = 2; }; template<int I> int &&get(Refs &&r) { return I ? static_cast<int &&>(r.a) : static_cast<int &&>(r.b); } template<int I> int &get(Refs &r) { return I ? r.a : r.b; }
struct Plain { int a, b; }; struct Three { int v; }; template<int I> long get(const Three &t) { return t.v * I; }
}
namespace std {
template<> struct tuple_size<N::Two> { static constexpr size_t value = 2; }; template<size_t I> struct tuple_element<I, N::Two> { using type = int; }; 
template<> struct tuple_size<N::Mem> { static constexpr size_t value = 2; }; template<size_t I> struct tuple_element<I, N::Mem> { using type = int; };
template<> struct tuple_size<N::Refs> { static constexpr size_t value = 2; }; template<size_t I> struct tuple_element<I, N::Refs> { using type = int; };
template<> struct tuple_size<N::Three> { static constexpr size_t value = 3; }; template<size_t I> struct tuple_element<I, N::Three> { using type = long; };
template<> struct tuple_element<0, const N::Two> { using type = const int; }; template<> struct tuple_element<1, const N::Two> { using type = const int; }; template<> struct tuple_size<const N::Two> { static constexpr size_t value = 2; }; template<size_t I> struct tuple_element<I, const N::Mem> { using type = const int; }; template<> struct tuple_size<const N::Mem> { static constexpr size_t value = 2; };
}
int main() {
    N::Two t{1, 2};
    { auto &[a, b] = t; a = 5; printf("%d %d %d\n", a, b, t.w); }
    { const auto &[a, b] = t; printf("%d %d\n", a, b); }
    { auto [a, b] = t; printf("%d %d\n", a, b); a = 9; printf("%d\n", t.w); }
    { auto &&[a, b] = t; a = 6; printf("%d %d %d\n", a, b, t.w); }
    { auto &&[a, b] = N::Two{3, 4}; printf("%d %d\n", a, b); }
    { N::Mem m; auto [a, b] = m; printf("%d %d\n", a, b); auto &[c, d] = m; printf("%d %d\n", c, d); const auto [e, f] = N::Mem(); printf("%d %d\n", e, f); }
    { N::Refs r; auto [a, b] = r; a = 7; printf("%d %d %d\n", a, b, r.b); auto &[c, d] = r; c = 8; printf("%d %d %d\n", c, d, r.b); }
    { N::Plain p{1, 2}; auto &[a, b] = p; a = 3; printf("%d %d\n", p.a, b); }
    { auto [x, y, z] = N::Three{4}; printf("%ld %ld %ld\n", x, y, z); }
    { std::pair<int, int> p{1, 2}; auto &[a, b] = p; b = 5; printf("%d %d\n", p.second, a); auto [i, j, k] = std::make_tuple(1, 2.5, 'c'); printf("%d %g %c\n", i, j, k); int g = 3; auto [m, n] = std::tuple<int &, int>(g, 4); m = 9; printf("%d %d\n", g, n); auto [q, r] = std::array<int, 2>{7, 8}; printf("%d %d\n", q, r); const auto &[s, u] = std::make_pair(1, 2); printf("%d %d\n", s, u); }
}

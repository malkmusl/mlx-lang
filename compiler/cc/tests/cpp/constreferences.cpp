// const of a reference type is the reference itself ([dcl.ref]/1), and a
// partial specialization for `const T` is chosen before one for T.
#include <cstdio>
#include <tuple>
template <class T> struct C {
    using type = const T;
};
template <class T> using D = const T;
typedef int& R;
template <class T> const T& f();
template <class T> struct E {
    using type = typename std::add_const<T>::type;
    using t2 = const typename C<T>::type;
};
struct G { };
namespace std {
template <> struct tuple_element<0, G> {
    using type = int;
};
template <> struct tuple_size<G> {
    static constexpr int value = 2;
};
}
namespace first {
int run() {
    printf("%d%d%d%d%d%d%d\n", __is_same(C<int&>::type, int&), __is_same(D<int&>, int&),
        __is_same(const R, int&), __is_same(decltype(f<int&>()), int&),
        __is_same(E<int&>::type, int&), __is_same(E<int&>::t2, int&),
        __is_same(std::tuple_element<0, const std::tuple<int&>>::type, int&));
    printf("%d%d %d\n", __is_same(std::tuple_element<0, const std::tuple<int>>::type, const int),
        __is_same(std::tuple_element<0, const G>::type, const int),
        (int)std::tuple_size<const G>::value);
    return 0;
}
}
struct G2 { };
struct H { };
namespace std {
template <size_t I> struct tuple_element<I, G2> {
    using type = int;
};
template <> struct tuple_element<0, H> {
    using type = int;
};
}
template <class T> struct A;
template <class T> struct A<const T> {
    static const int v = 1;
};
template <> struct A<G2> {
    static const int v = 2;
};
template <int I, class T> struct B;
template <int I, class T> struct B<I, const T> {
    static const int v = 1;
};
template <int I> struct B<I, G2> {
    static const int v = 2;
};
template <class T, int I> struct DD {
    static const int v = 0;
};
template <class T, int I> struct DD<const T, I> {
    static const int v = 1;
};
template <int I> struct DD<G2, I> {
    static const int v = 2;
};
int main() {
    first::run();
    printf("%d%d %d %d %d%d%d\n", __is_same(std::tuple_element<0, const G2>::type, const int),
        __is_same(std::tuple_element<0, const H>::type, const int), A<const G2>::v,
        B<0, const G2>::v, DD<const G2, 0>::v, DD<G2, 0>::v, DD<const int, 0>::v);
}

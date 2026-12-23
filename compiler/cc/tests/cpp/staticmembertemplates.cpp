// A static member variable template defined outside its class takes the
// definition's initializer (its instances were made as if it had none).
#include <cstdio>

struct C {
    int v;
    C() : v(-1) {}
    C(int x) : v(x) {}
    ~C() {}
};

namespace n {
struct S {
    template <int N> static C braces;
    template <int N> static int product;
    template <int N> static C copied;
    template <class T, int N> static const C ofType;
    template <int N> static thread_local C each;
    template <int N> static inline C inside{ N };
    template <int N = 6> static C defaulted;
    struct Nested {
        template <int N> static C deep;
    };
    template <int N> static int first() { return inside<N>.v; }
};
template <int N> C S::braces{ N };
template <int N> int S::product = N * 2;
template <int N> C S::copied = C(N);
} // namespace n
template <class T, int N> const C n::S::ofType = C(N + sizeof(T));
template <int N> thread_local C n::S::each{ N };
template <int N> C n::S::defaulted{ N };
template <int N> C n::S::Nested::deep = N;

template <class T> struct Of {
    static C a;
    static C b;
    static int d[2];
    static thread_local C e;
};
template <class T> C Of<T>::a{ 5 };
template <class T> C Of<T>::b(sizeof(T));
template <class T> int Of<T>::d[2] = { 1, sizeof(T) };
template <class T> thread_local C Of<T>::e{ 8 };

int main() {
    using n::S;
    printf("%d %d %d %d\n", S::braces<3>.v, S::product<3>, S::copied<3>.v, S::ofType<int, 3>.v);
    printf("%d %d %d %d %d\n", S::each<3>.v, S::inside<3>.v, S::defaulted<>.v, S::Nested::deep<4>.v, S::first<9>());
    S::braces<3>.v = 11;
    printf("%d %d\n", S::braces<3>.v, S::braces<4>.v);
    printf("%d %d %d %d\n", Of<int>::a.v, Of<int>::b.v, Of<int>::d[1], Of<int>::e.v);
}

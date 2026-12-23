// A default argument of a template or of a function is read in the scope
// of its declaration ([dcl.fct.default], [temp.param]): the names there are
// the template's own, not those of the function or the class around the
// use. `unique_ptr<A>`'s deleter was that of a local type named T.
#include <cstdio>
#include <memory>
#include <type_traits>
struct A {
    int v;
    A(int v = 1) : v(v) { }
    ~A() { printf("~A%d ", v); }
};
struct B {
    int v;
    B(int v = 2) : v(v) { }
    ~B() { printf("~B%d ", v); }
};
template <class T> struct Del {
    void operator()(T* p) const {
        p->~T();
        printf("del%zu ", sizeof(T));
    }
};
template <class T, class D = Del<T>> struct Own {
    T* p;
    ~Own() { D()(p); }
};
template <class T, int N = sizeof(T)> struct Sz {
    static constexpr int value = N;
};
template <class T, class U = T*, class V = std::conditional_t<std::is_pointer_v<U>, T, U>>
int three() {
    return sizeof(V);
}
template <class T> int defaulted(T t = T(), int n = sizeof(T)) { return n; }
template <class T> int braced(T t, A a = { sizeof(T) }) { return a.v; }
template <class T> int bracedList(T t, A a = A { (int)sizeof(T) }) { return a.v; }
template <class T> using Ptr = Own<T>;
template <class T> using Size = Sz<T>;
template <class T> constexpr int sizeV = sizeof(T);
template <class T> constexpr int sizeW = Sz<T>::value;
template <class T> struct Outer {
    template <class U, class W = T> struct In {
        static constexpr int value = sizeof(W) * 100 + sizeof(U);
    };
    template <class U = T> static int fn(int n = sizeof(T) * 10 + sizeof(U)) { return n; }
};
template <class T> auto trailing(T t) -> std::enable_if_t<(sizeof(T) > 2), int> {
    return sizeof(T);
}
template <class T> int trailing(T t, char) { return -1; }
template <class T, std::enable_if_t<sizeof(T) == 8, int> = 0> int en(T) { return 8; }
template <class T, std::enable_if_t<sizeof(T) != 8, int> = 0> int en(T) { return 0; }
int global = 5;
constexpr int k = 7;
enum { E = 9 };
int names(int a = global, int b = k, int c = E, int d = sizeof(A)) {
    return a * 1000 + b * 100 + c * 10 + d;
}
struct S {
    static int member(int a = k, int b = sizeof(T)) { return a * 10 + b; }
    struct T {
        char c[3];
    };
    int x = 1;
    int own(int n = global) { return n + x; }
};
struct T {
    Own<A> o { new A(3) };
    int s = Sz<char>::value;
    static int st() { return Sz<char>::value * 10 + three<short>() + defaulted<char>(); }
    char fill[30];
};
template <class T> struct Gen {
    template <class X> static int go(X x) { return Sz<X>::value + defaulted<X>() + three<X>(); }
};
struct Mem {
    int global = 100, k = 200;
    int run() { return names(); }
    int init = names();
};
int main() {
    {
        using T = B;
        std::unique_ptr<A> p(new A);
    }
    {
        using T = B;
        Own<A> a { new A(4) };
        Ptr<A> p { new A(5) };
    }
    printf("\n");
    {
        T t;
        printf("%d %d\n", t.s, T::st());
    }
    {
        using T = double;
        int b = braced('c'), l = bracedList('c');
        printf("%d %d %d %d %d\n", Sz<char>::value, three<char>(), defaulted<char>(), b, l);
        printf("%d %d %d\n", Size<char>::value, sizeV<char>, sizeW<char>);
    }
    {
        using T = double;
        using U = double;
        using W = double;
        printf("%d %d %d\n", Outer<short>::In<char>::value, Outer<short>::fn(),
            Outer<short>::fn<char>());
    }
    {
        using T = double;
        printf("%d %d %d %d\n", trailing(1), trailing('c', 0), en(1L), en('c'));
    }
    {
        int global = 1;
        int k = 2;
        enum { E = 3 };
        struct A {
            char c[50];
        };
        printf("%d %d %d\n", names(), S::member(), S().own());
    }
    {
        int global = 1;
        auto l = [&] {
            int k = 3;
            return names() + global * 0 + k * 0;
        };
        printf("%d\n", l());
    }
    {
        int global = 1;
        auto l = [=](auto x) { return names() + global * 0 + (int)x * 0; };
        printf("%d\n", l(1));
    }
    printf("%d %d %d\n", Gen<int>::go('c'), Mem().run(), Mem().init);
    {
        enum { L = 4 };
        static int st = 6;
        struct Loc {
            int f(int a = L, int b = L, int c = sizeof(Loc*)) { return a * 100 + b * 10 + c; }
        };
        auto g = [](int a = L, int b = L) { return a * 10 + b; };
        printf("%d %d\n", Loc().f(), g());
        int decl(int a = L);
        struct Q {
            char q[L];
        };
        auto h = [&](int z = sizeof(Q)) { return z; };
        printf("%d\n", h());
    }
    fflush(stdout);
}
int decl(int a) { return a; }

// Functions as template arguments: the overload or the template's
// instance of the parameter's signature ([temp.arg.nontype]), a pointer
// in the template (its size, its type, its address kept and passed on),
// and member templates' instances (`&C::f<int>`).
#include <cstdio>

static int over(int) { return 5; }
static int over(double) { return 6; }
template<class T> static int over(T *) { return 7; }
template<class T> static int sized(T) { return 40 + sizeof(T); }
static int triple(int a) { return a * 3; }
static int two(char) { return 100; }
static int two(int a) { return a; }
static int later(int);

struct A {
    int m = 3;
    int f(int) { return 1; }
    int f(long) { return 2; }
    template<class T> int h(T) { return m * 10 + sizeof(T); }
    template<class T> static int k(T) { return 20 + sizeof(T); }
};

template<int (*P)(double)> static int ofDouble() { return P(1); }
template<int (*P)(char *)> static int ofPointer() { return P(nullptr); }
template<class T, int (*P)(T)> static int ofType() { return P(1); }
template<class T, int (*P)(T)> struct OfType { static int call() { return P(1); } };
template<class T, int (T::*P)(long)> static int member(T &t) { return (t.*P)(1); }
template<auto P> static int anyMember(A &a) { return (a.*P)(1); }

template<class T> struct Pointer { static constexpr int parameter = 0; };
template<class R, class P> struct Pointer<R (*)(P)> { static constexpr int parameter = sizeof(P); };
struct Row { int (*function)(int); int n; };

template<auto P> struct Any {
    static constexpr int size = sizeof(P);
    static int call(int a) { return P(a) + (*P)(a); }
    static int kept(int a) { int (*q)(int) = P; return q(a); }
};
template<int (*P)(int)> struct Function {
    static constexpr int size = sizeof(P);
    static constexpr Row rows[2] = {{P, 1}, {nullptr, 2}};
    static int parameter() { return Pointer<decltype(P)>::parameter; }
    static int given(int (*f)(int), int a) { return f(a); }
    static int call(int a) { return P(a) + (*P)(a) + given(P, 1); }
    template<int (*Q)(int)> static int nested(int a) { return Q(a); }
    static int passedOn(int a) { return nested<P>(a) + Any<P>::call(a); }
};

int main() {
    A a;
    printf("%d %d %d\n", ofDouble<over>(), ofDouble<sized>(), ofDouble<&A::k>());
    printf("%d %d %d %d\n", ofPointer<over>(), ofType<int, over>(), OfType<double, over>::call(), OfType<double, sized>::call());
    printf("%d %d %d\n", member<A, &A::f>(a), member<A, &A::h>(a), member<A, &A::h<long>>(a));
    auto p = &A::h<char>;
    printf("%d %d\n", (a.*p)(1), anyMember<&A::h<char>>(a));
    printf("%d %d %d %d\n", Any<triple>::size, Any<triple>::call(2), Any<triple>::kept(5), Any<&sized<char>>::call(1));
    printf("%d %d %d %d\n", Function<triple>::size, Function<triple>::parameter(), Function<triple>::call(2), Function<triple>::rows[0].function(3));
    printf("%d %d %d\n", Function<two>::call(2), Function<two>::passedOn(3), Function<two>::rows[0].function(4));
    printf("%d %d\n", Function<later>::call(1), Any<later>::kept(2));
}

static int later(int a) { return a * 9; }

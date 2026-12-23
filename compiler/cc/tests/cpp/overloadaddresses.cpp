// The address of an overloaded name is the function of the pointer's
// signature ([over.over]): a member function beside member templates and
// static functions of the name, and a template's argument, whose calls go
// to the function chosen.
#include <cstdio>

struct X {
    int s(char) { return 1; }
    static int s(int) { return 2; }
    int s(long) const { return 3; }
    static int s(double) { return 4; }
    static int r(int) { return 21; }
    int r(char) { return 22; }
    int f() { return 5; }
    int f(int) { return 6; }
    template<class T> int f(T *) { return 7; }
    template<class T> int t(T) { return sizeof(T); }
    template<class T> static int u(T *) { return 10 + sizeof(T); }
    int u(int) { return 8; }
    template<class T, class U> U w(T, U u) const { return u + (U)sizeof(T); }
};
struct Y : X { using X::s; int s(short) { return 9; } };

static int g(char) { return 30; }
static int g(int) { return 31; }
static int g(short) { return 32; }

template<int (X::*P)(int)> static int member(X &x) { return (x.*P)(0); }
template<int (*P)(int)> static int plain() { return P(0); }
template<int (*P)(char)> static int narrow() { return P(0) * 100 + (*P)(1); }
template<int (*P)(short)> struct Holds { static int call() { return P(0); } int (*kept)(short) = P; };
static int call(X &x, int (X::*p)(char)) { return (x.*p)('a'); }

int main() {
    X x;
    const X cx;
    Y y;
    int (X::*a)(char) = &X::s;
    int (*b)(int) = &X::s;
    int (X::*c)(long) const = &X::s;
    int (*d)(double) = &X::s;
    int (X::*r)(char) = &X::r;
    printf("%d %d %d %d %d\n", (x.*a)(1), b(1), (cx.*c)(1), d(1), (x.*r)(1));
    int (X::*e)() = &X::f;
    int (X::*f)(int) = &X::f;
    int (X::*h)(char *) = &X::f;
    printf("%d %d %d\n", (x.*e)(), (x.*f)(1), (x.*h)(nullptr));
    int (X::*i)(char) = &X::t;
    int (X::*j)(double) = &X::t;
    int (*k)(short *) = &X::u;
    int (X::*l)(int) = &X::u;
    double (X::*m)(char, double) const = &X::w;
    printf("%d %d %d %d %g\n", (x.*i)(1), (x.*j)(1), k(nullptr), (x.*l)(1), (cx.*m)(1, 2.5));
    printf("%d %d %d %d\n", member<&X::u>(x), member<&X::f>(x), plain<&X::s>(), call(x, &X::s));
    printf("%d %d %d %d\n", plain<g>(), narrow<g>(), Holds<&g>::call(), Holds<g>().kept(0));
    int (Y::*n)(short) = &Y::s;
    int (Y::*o)(char) = &Y::s;
    printf("%d %d\n", (y.*n)(1), (y.*o)(1));
}

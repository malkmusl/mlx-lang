// A member of a virtual base is hidden by the one of a class deriving from
// it, whichever base of the object is looked at first
// ([class.member.lookup]): data, static members, functions, types,
// enumerators.
#include <cstdio>

struct Top {
    int x = 1;
    static int s;
    enum E { e = 5 };
    typedef char T;
    int f() { return 1; }
    int g(int) { return 11; }
    virtual int v() { return 100; }
};
int Top::s = 3;
struct Hides : virtual Top {
    int x = 2;
    static int s;
    enum F { e = 6 };
    typedef long T;
    int f() { return 2; }
    int g(int) { return 22; }
    int v() override { return 200; }
};
int Hides::s = 4;
struct Plain : virtual Top { int r = 7; };
struct Mid : Plain {};

struct First : Hides, Plain { int all() { return x * 100000 + f() * 10000 + s * 1000 + e * 100 + g(0) + (int)sizeof(T) + v(); } };
struct Second : Plain, Hides { int all() { return x * 100000 + f() * 10000 + s * 1000 + e * 100 + g(0) + (int)sizeof(T) + v(); } };
struct Deep : Mid, Hides { int all() { return x * 100000 + f() * 10000 + s * 1000 + e * 100 + g(0) + (int)sizeof(T) + v(); } };
struct Below : virtual Deep { int all() { return x * 100000 + f() * 10000 + s * 1000 + e * 100 + g(0) + (int)sizeof(T) + v(); } };
template<class A, class B> struct Both : A, B { int all() { return this->x * 10 + this->f(); } };

int main() {
    First a;
    Second b;
    Deep c;
    Below d;
    Both<Plain, Hides> t;
    printf("%d %d %d %d %d\n", a.all(), b.all(), c.all(), d.all(), t.all());
    b.x = 9;
    printf("%d %d %d %d\n", b.x, b.Top::x, b.Hides::x, static_cast<Plain &>(b).x);
    printf("%d %d %d %d\n", Second::s, Deep::e, d.f(), d.Top::f());
}

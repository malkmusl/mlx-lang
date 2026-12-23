// A class that declares its destructor or a copy operation has no implicit
// move constructor or move assignment ([class.copy.ctor]/8): an rvalue of
// it is copied. It was moved member by member, and the source emptied.
#include <cstdio>
#include <memory>
#include <utility>
struct S {
    int v;
    S(int x) : v(x) { }
    S(const S& o) : v(o.v) { }
    S(S&& o) : v(o.v) { o.v = -1; }
    S& operator=(const S&) = default;
    S& operator=(S&& o) {
        v = o.v;
        o.v = -1;
        return *this;
    }
};
struct C {
    S s;
    C(int x) : s(x) { }
    C(const C&) = default;
    C& operator=(const C&) = default;
};
struct E {
    S s;
    E(int x) : s(x) { }
    ~E() { }
};
struct Base {
    S s;
    Base(int x) : s(x) { }
    virtual ~Base() { }
};
struct Derived : Base {
    S t;
    Derived(int x) : Base(x), t(x) { }
};
template <class T> struct Tpl {
    T t;
    Tpl(int x) : t(x) { }
    ~Tpl() { }
};
struct Def {
    S s;
    Def(int x) : s(x) { }
    Def(Def&&) = default;
    Def& operator=(Def&&) = default;
    ~Def() { }
};
struct Has {
    E e;
    S s;
};
template <class T> static void both(T a) {
    T b = std::move(a), c(9);
    c = std::move(b);
    printf("%d %d %d\n", a.s.v, b.s.v, c.s.v);
}
int main() {
    both(E(5));
    both(Base(6));
    both(Derived(7));
    both(Def(8));
    {
        Tpl<S> a(1);
        Tpl<S> b = std::move(a);
        printf("%d %d\n", a.t.v, b.t.v);
    }
    {
        Derived a(2);
        Derived b = std::move(a);
        printf("%d %d\n", a.s.v, a.t.v);
        Has h { E(3), S(4) };
        Has i = std::move(h);
        printf("%d %d %d\n", h.e.s.v, h.s.v, i.s.v);
    }
    C a(1);
    C b = static_cast<C&&>(a);
    C c(2);
    b = static_cast<C&&>(c);
    E d(3);
    E e = static_cast<E&&>(d);
    E f(4);
    e = static_cast<E&&>(f);
    printf("%d %d %d %d (1 2 3 4)\n", a.s.v, c.s.v, d.s.v, f.s.v);
}

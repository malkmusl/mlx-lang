// Copy-initialization (`T x = v`, an argument, a returned value, an element
// of a braced list, a member's default) takes no explicit constructor or
// conversion function: `EX e = std::move(a)` of a class with an explicit
// EX(A &&) beside EX(const A &) copies. Direct initialization takes either.
#include <cstdio>
#include <initializer_list>
#include <utility>

struct A {
    int v;
    A(int x) : v(x) {}
    A(const A &o) : v(o.v) { printf(" copy%d", v); }
    A(A &&o) : v(o.v) {
        printf(" move%d", v);
        o.v = 0;
    }
    A &operator=(const A &o) {
        v = o.v;
        printf(" =copy%d", v);
        return *this;
    }
    A &operator=(A &&o) {
        v = o.v;
        o.v = 0;
        printf(" =move%d", v);
        return *this;
    }
    ~A() {
        if (v) printf(" ~%d", v);
        v = 0;
    }
};

struct EX {
    A a;
    explicit EX(A &&x) : a(std::move(x)) {}
    EX(const A &x) : a(x) {}
};

int take(EX e) { return e.a.v; }
int refer(const EX &e) { return e.a.v; }
EX returned(int k) {
    A a(1);
    if (k) return A(2);
    return a;
}
struct Hold {
    EX e;
};
struct Default {
    A a{ 6 };
    EX e = std::move(a);
    EX f{ std::move(a) };
};
int defaulted(EX e = A(3)) { return e.a.v; }
void listed(std::initializer_list<EX> l) {
    for (auto &e : l) printf(" [%d]", e.a.v);
}

template <class U> struct ET {
    U u;
    template <class V> explicit ET(V &&v) : u(std::forward<V>(v)) { printf(" template"); }
    ET(const U &v) : u(v) { printf(" plain"); }
    ET(const ET &) = default;
    ET(ET &&) = default;
};
void takeTemplate(ET<A>) {}

struct Converts {
    A a{ 5 };
    explicit operator A() && {
        printf(" explicit");
        return std::move(a);
    }
    operator A() const & {
        printf(" implicit");
        return a;
    }
};
A converted() {
    Converts c;
    return c;
}
int use(A a) { return a.v; }

// An explicit constructor alone still serves direct initialization, and
// one through a base's or a template's.
struct Only {
    int v;
    explicit Only(int x) : v(x) {}
};
struct Derived : Only {
    using Only::Only;
};

#define CASE(...)                        \
    {                                    \
        printf("%s:", #__VA_ARGS__);     \
        { __VA_ARGS__; }                 \
        puts("");                        \
    }

int main() {
    CASE(A a(1); take(std::move(a)); take(A(2)))
    CASE(A a(1); refer(std::move(a)); refer(a); refer(A(3)))
    CASE(A a(1); EX e = std::move(a); EX f(std::move(a)); EX g = A(2))
    CASE(EX e = returned(0); EX f = returned(1))
    CASE(A a(1); Hold h{ std::move(a) }; Hold i = { A(2) })
    CASE(Default d)
    CASE(defaulted(); defaulted(A(4)))
    CASE(A a(1); EX e[2] = { std::move(a), A(3) })
    CASE(A a(1); EX e = a.v == 1 ? std::move(a) : A(3))
    CASE(A a(1); EX e(A(7)); e = std::move(a); e = A(2))
    CASE(A a(1); static EX e = std::move(a); static EX f(std::move(a)); e.a.v = f.a.v = 0)
    CASE(A a(1); listed({ std::move(a), A(2) }))
    CASE(A a(1); takeTemplate(a); takeTemplate(std::move(a)); ET<A> e = std::move(a); ET<A> f(std::move(a)))
    CASE(A a = converted(); use(Converts()); A b = Converts(); A c(Converts{}))
    CASE(Converts v; A d = v; A e = std::move(v); A f(std::move(v)))
    CASE(Only o(1); Only p{ 2 }; Derived q(3); Only *r = new Only(4); printf(" %d %d %d %d", o.v, p.v, q.v, r->v); delete r)
}

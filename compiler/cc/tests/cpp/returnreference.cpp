// `return p;` of a parameter or a local that is an rvalue reference moves
// from what it names, as it does of an object ([class.copy.elision]/3 since
// C++20); so does a local or a parameter whose class has a trivial
// destructor. Both were copied, and a class that can only be moved was
// taken by its bytes.
#include <cstdio>
#include <utility>
struct V {
    int n;
    V(int n = 0) : n(n) { }
    V(const V& o) : n(o.n) { printf("copy "); }
    V(V&& o) : n(o.n) {
        printf("move ");
        o.n = -1;
    }
    ~V() { }
};
struct P {
    V a, b;
};
struct B {
    V v;
    B(V&& v) : v(std::move(v)) { printf("B&& "); }
    B(const V& v) : v(v) { printf("Bconst "); }
};
struct BV {
    V v;
    BV(V v) : v(std::move(v)) { printf("BV "); }
};
V r1(V&& p) { return p; }
V r2(V p) { return p; }
V r3(V& p) { return p; }
V r4(const V&& p) { return p; }
B r5(V&& p) { return p; }
B r6(V p) { return p; }
BV r7(V p) { return p; }
BV r8(V&& p) { return p; }
V r9() {
    auto&& [a, b] = P { 1, 2 };
    return a;
}
V r10() {
    auto [a, b] = P { 1, 2 };
    return b;
}
V r11(P&& p) { return p.a; }
V r12(V&& p) { return (p); }
V r13(V&& p) {
    V&& q = std::move(p);
    return q;
}
V r14(V&& p, bool c) {
    V l(8);
    return c ? p : l;
}
V r15() {
    static V s(4);
    return s;
}
V r16(V p) {
    V& q = p;
    return q;
}
V r17() {
    const V c(5);
    return c;
}
V r18(V&& p) {
    auto f = [&p] { return p; };
    return f();
}
V r19(V p) {
    return [p = std::move(p)]() mutable { return p; }();
}
template <class T> T r20(T&& p) { return p; }
template <class T> auto r21(T p) { return p; }
template <class T> std::decay_t<T> r22(T&& p) { return p; }

struct U {
    int* p;
    explicit U(int* q) : p(q) { }
    U(U&& o) : p(o.p) { o.p = nullptr; }
    ~U() {
        if (p) printf("free %d\n", *p);
    }
};
U pass(U&& a) { return a; }
struct Self {
    void* me;
    int v;
    Self(int x) : me(this), v(x) { }
    Self(const Self& o) : me(this), v(o.v) { printf("copy "); }
    Self(Self&& o) : me(this), v(o.v) { printf("move "); }
    bool ok() const { return me == this; }
};
struct Only {
    void* me;
    int v;
    Only(int x) : me(this), v(x) { }
    Only(Only&& o) : me(this), v(o.v) { printf("move "); }
    bool ok() const { return me == this; }
};
struct Holder {
    Only o;
    int k;
};
Self par(Self a) { return a; }
Self two(bool b) {
    Self a(1), c(2);
    if (b) return a;
    return c;
}
Only onlyPar(Only a) { return a; }
Only onlyTwo(bool b) {
    Only a(1), c(2);
    if (b) return a;
    return c;
}
Holder holdPar(Holder h) { return h; }
void trivially() {
    {
        int x = 5;
        U a(&x);
        U b = pass(static_cast<U&&>(a));
        printf("%d %d\n", a.p != nullptr, b.p != nullptr);
    }
    Self b = par(Self(2));
    printf("%d ", b.ok());
    Self c = two(true);
    printf("%d ", c.ok());
    Only d = onlyPar(Only(2));
    printf("%d ", d.ok());
    Only e = onlyTwo(false);
    printf("%d ", e.ok());
    Holder g = holdPar(Holder { Only(4), 1 });
    printf("%d\n", g.o.ok());
}
int main() {
    trivially();
    V v(1);
    r1(std::move(v));
    printf("1\n");
    r2(v);
    printf("2\n");
    r3(v);
    printf("3\n");
    r4(std::move(v));
    printf("4\n");
    r5(std::move(v));
    printf("5\n");
    r6(v);
    printf("6\n");
    r7(v);
    printf("7\n");
    r8(std::move(v));
    printf("8\n");
    r9();
    printf("9\n");
    r10();
    printf("10\n");
    r11(P { 1, 2 });
    printf("11\n");
    r12(std::move(v));
    printf("12\n");
    r13(std::move(v));
    printf("13\n");
    r14(std::move(v), true);
    printf("14\n");
    r14(std::move(v), false);
    printf("14\n");
    r15();
    printf("15\n");
    r16(v);
    printf("16\n");
    r17();
    printf("17\n");
    r18(std::move(v));
    printf("18\n");
    r19(v);
    printf("19\n");
    r20(V(1));
    printf("20\n");
    r21(v);
    printf("21\n");
    r22(v);
    printf("22\n");
    r22(V(2));
    printf("22\n");
}

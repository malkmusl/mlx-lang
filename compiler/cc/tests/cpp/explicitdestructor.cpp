// `(--p)->~T()`: the object is worked out once ([expr.call]), not once for
// each member that is destroyed. Skia's AutoSTArray does so, and went two
// steps back at a time.
#include <cstdio>
#include <memory>
#include <new>
static int ids, live;
struct V {
    int id;
    int n;
    V(int n = 0) : id(++ids), n(n) {
        ++live;
        printf("V%d(%d) ", id, n);
    }
    ~V() {
        --live;
        printf("~V%d(%d) ", id, n);
    }
};
struct S {
    V a { 1 };
    V b { 2 };
};
struct D : V {
    V b { 3 };
};
template <typename T> struct H {
    T t;
};
static S* make() {
    printf(" make\n");
    return new S;
}
static S& mref() { return *make(); }
static void a() { make()->~S(); }
static void b() { mref().~S(); }
static void c() {
    S* arr = static_cast<S*>(::operator new(sizeof(S) * 3));
    int n = 0;
    while (n < 3) new (&arr[n++]) S;
    while (n) arr[--n].~S();
}
static void d() {
    D* p = new D;
    D** q = &p;
    (*q++)->~D();
}
static void e() {
    auto* p = new H<V>;
    H<V>* q[2] = { p, nullptr };
    int i = 0;
    q[i++]->~H<V>();
    printf(" %d\n", i);
}
static void f() {
    using X = H<V>;
    X* p = new X;
    X** q = &p;
    (*q++)->~X();
}
static void g() {
    V* p = new V[2];
    p++->~V();
    p->~V();
}
template <typename T> void kill(T* p, int& n) { p[--n].~T(); }
static void h() {
    S* p = static_cast<S*>(::operator new(sizeof(S) * 2));
    new (p) S;
    new (p + 1) S;
    int n = 2;
    kill(p, n);
    kill(p, n);
    printf(" %d\n", n);
}
struct Virtual {
    V v { 7 };
    virtual ~Virtual() { printf("~Virtual "); }
};
struct Derived : Virtual {
    V w { 8 };
    ~Derived() { printf("~Derived "); }
};
static void i() {
    Virtual* p = new Derived;
    Virtual** q = &p;
    (*q++)->~Virtual();
    printf("%d ", int(q - &p));
}
static void j() {
    S* p = static_cast<S*>(::operator new(sizeof(S) * 3));
    for (int k = 0; k < 3; k++) new (p + k) S;
    S* end = p + 3;
    while (end > p) (--end)->~S();
    printf("%d ", end == p);
    std::destroy_at(new S);
}
#define RUN(f) (printf(#f ": "), f(), printf("live %d\n", live))
int main() {
    RUN(a);
    RUN(b);
    RUN(c);
    RUN(d);
    RUN(e);
    RUN(f);
    RUN(g);
    RUN(h);
    RUN(i);
    RUN(j);
}

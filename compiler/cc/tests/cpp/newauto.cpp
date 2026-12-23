// `new auto(v)` makes an object of v's type and C++23's `auto(v)` a copy of
// it; eight bytes were allocated and nothing constructed. `new Row` of an
// array type is a new array ([expr.new]/6): its delete[] read a count that
// was never written. `static_cast<V&&>(V(1))` as an initializer moves from
// the temporary, it is not the object itself ([dcl.init.general]).
#include <cstdio>
#include <utility>
#include <new>
struct V {
    int n;
    int pad[7];
    V(int n = 0) : n(n) { printf("V%d ", n); }
    V(const V& o) : n(o.n + 10) { printf("copy%d ", n); }
    V(V&& o) : n(o.n + 100) { printf("move%d ", n); }
    ~V() { printf("~V%d ", n); }
};
typedef V Row[3];
using Two = Row[2];
typedef int Ints[4];
template <class T> struct Al {
    typedef T Arr[2];
    static T* make() { return new Arr; }
    static T* make2() { return new Arr(); }
};
V mk(int n) { return V(n); }
int fn(int x) { return x + 1; }
int main() {

    {
        V v(1);
        auto* p = new auto(v);
        printf("new %zu\n", sizeof(*p));
        delete p;
    }
    printf("\n");
    {
        auto* p = new auto(mk(2));
        printf("%d\n", p->n);
        delete p;
        printf("\n");
        auto* q = new auto { V(3) };
        printf("%d\n", q->n);
        delete q;
    }
    printf("\n");
    {
        const V c(4);
        auto* p = new auto(c);
        p->n = 5;
        delete p;
        auto* q = new const auto(c);
        delete q;
    }
    printf("\n");
    {
        int i = 7;
        const int& r = i;
        auto* p = new auto(r);
        ++*p;
        printf("%d %d\n", i, *p);
        delete p;
        auto** q = new auto*(&i);
        printf("%d\n", **q);
        delete q;
        auto* f = new auto(fn);
        printf("%d\n", (*f)(1));
        delete f;
        auto* s = new auto("text");
        printf("%s\n", *s);
        delete s;
        auto* d = new auto(1.5f);
        printf("%zu\n", sizeof *d);
        delete d;
    }
    {
        alignas(V) char room[sizeof(V)];
        V v(6);
        auto* p = new (room) auto(std::move(v));
        printf("%d\n", p->n);
        p->~V();
    }
    printf("\n");
    {
        V v(1);
        {
            auto w = auto(v);
            printf("w%d\n", w.n);
        }
        {
            auto w = auto { v };
            printf("w%d\n", w.n);
        }
        {
            const V& r = auto(v);
            printf("r%d\n", r.n);
        }
        printf("%d\n", auto(v).n);
        int a[2] = { 1, 2 };
        auto t = auto(a);
        printf("%d\n", t[1]);
        int k = 1;
        printf("%d\n", fn(auto(k)));
    }
    printf("\n");
    {
        V* p = new Row;
        printf("\n");
        delete[] p;
        printf("\n");
        V(*q)[3] = new Two;
        printf("\n");
        delete[] q;
        printf("\n");
        V* r = new Row { 1, 2 };
        printf("\n");
        delete[] r;
        printf("\n");
        int* i = new Ints();
        printf("%d%d\n", i[0], i[3]);
        delete[] i;
        int* j = new Ints { 1, 2 };
        printf("%d%d%d\n", j[0], j[1], j[3]);
        delete[] j;
        V(*m)[3] = new Row[2];
        printf("\n");
        delete[] m;
        printf("\n");
    }
    {
        V* p = Al<V>::make();
        delete[] p;
        p = Al<V>::make2();
        delete[] p;
        int* i = Al<int>::make2();
        printf("%d%d\n", i[0], i[1]);
        delete[] i;
    }
    {
        alignas(V) char room[sizeof(Row)];
        V* p = new (room) Row;
        printf("%d\n", (void*)p == (void*)room);
        for (int i = 3; i--;) p[i].~V();
        printf("\n");
    }
    {
        V y = static_cast<V&&>(V(1));
        printf("y\n");
    }
    printf("\n");
    {
        V y = std::move(V(1));
        printf("y\n");
        V z = (0, static_cast<V&&>(V(2)));
        printf("z\n");
        V w = (0, V(3));
        printf("w\n");
        V& l = y;
        V u = static_cast<V&&>(mk(4));
        printf("u\n");
        V t = true ? static_cast<V&&>(V(5)) : V(6);
        printf("t\n");
    }
    printf("\n");
    {
        auto take = [](V v) { return v.n; };
        int a = take(static_cast<V&&>(V(1))), b = take(static_cast<const V&&>(V(2)));
        printf("%d %d\n", a, b);
    }
    fflush(stdout);
}
V rm() { return static_cast<V&&>(V(9)); }
struct S {
    V v { static_cast<V&&>(V(8)) };
};

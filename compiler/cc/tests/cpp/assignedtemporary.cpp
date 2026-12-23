// `a = make();` of a class with nothing but a destructor: the temporary is
// destroyed at the statement's end. It never was.
#include <cstdio>
#include <utility>
struct S {
    int v;
    ~S() { printf("~S%d ", v); }
};
struct Two {
    S a, b;
};
struct Derived : S {
    int w;
};
S make(int x) { return S { x }; }
S& ref(S& s) { return s; }
int main() {
    {
        S a { 1 };
        a = make(2);
        printf("| ");
        a = S { 3 };
        printf("| ");
        ref(a) = make(4);
        printf("| ");
        a = std::move(a);
        printf("| ");
    }
    printf("\n");
    {
        S a[2] = { { 1 }, { 2 } };
        int i = 0;
        a[i++] = make(3);
        a[i] = a[0];
        printf("| %d %d %d ", a[0].v, a[1].v, i);
    }
    printf("\n");
    {
        Two t { { 1 }, { 2 } };
        t = Two { { 3 }, { 4 } };
        printf("| ");
        t.b = make(5);
        printf("| ");
    }
    printf("\n");
    {
        S a { 1 }, b { 2 };
        (a = b) = make(3);
        printf("| %d %d ", a.v, b.v);
        int n = (a = make(4)).v;
        printf("%d ", n);
    }
    printf("\n");
    {
        Derived d { { 1 }, 2 };
        d = Derived { { 3 }, 4 };
        printf("| %d %d ", d.v, d.w);
    }
    printf("\n");
    {
        S a { 1 };
        bool on = a.v == 1;
        a = on ? make(2) : S { 3 };
        printf("| ");
        if (on) a = make(5);
        printf("| ");
    }
    printf("\n");
}

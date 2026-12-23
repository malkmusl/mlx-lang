// `object.*member` is const and volatile as the object is, and an rvalue
// of an rvalue object ([expr.mptr.oper]/5, 6).
#include <cstdio>
#include <type_traits>
#define SAME(e, T) static_assert(std::is_same<decltype(e), T>::value, #e)

struct B { int b; };
struct S : B { int m; int list[3]; B in; int *p; };
static int kind(int &) { return 1; }
static int kind(const int &) { return 2; }
static int kind(int &&) { return 3; }
static S make() { return S{{1}, 2, {1, 2, 3}, {4}, nullptr}; }
template<class C, class T> static int through(const C &c, T C::*member) { return kind(c.*member); }
struct Holder {
    S s = make();
    int S::*member = &S::m;
    int get() const { return kind(s.*member); }
    int get() { return kind(s.*member); }
};

int main() {
    S s = make();
    const S fixed = make();
    const S *constant = &s;
    volatile S changing = {};
    int S::*pm = &S::m;
    int S::*pb = &B::b;
    int (S::*pl)[3] = &S::list;
    B S::*pi = &S::in;
    int *S::*pp = &S::p;
    const int S::*pc = &S::m;
    SAME(s.*pm, int &); SAME(fixed.*pm, const int &); SAME(constant->*pb, const int &); SAME(make().*pm, int &&);
    SAME(fixed.*pl, const int(&)[3]); SAME(s.*pl, int(&)[3]); SAME(((fixed.*pi).b), const int &);
    SAME(fixed.*pp, int *const &); SAME(s.*pc, const int &); SAME(changing.*pm, volatile int &);
    printf("%d%d%d%d\n", kind(s.*pm), kind(fixed.*pm), kind(constant->*pb), kind(make().*pm));
    Holder h;
    const Holder c;
    printf("%d%d%d\n", h.get(), c.get(), through(s, &S::m));
    s.*pm = 9;
    (s.*pl)[1] = 8;
    changing.*pm = 3;
    printf("%d %d %d\n", s.m, s.list[1], (int)changing.m);
    return 0;
}

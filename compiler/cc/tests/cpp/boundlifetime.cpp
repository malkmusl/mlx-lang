// A temporary a reference is bound to lives as long as the reference
// ([class.temporary]/6): also when it is bound to a member or an element
// of the temporary, when the reference is a member of an aggregate made by
// braces, and when it is static (until the program ends).
#include <cstdio>
#include <cstdlib>
struct T {
    const char *name;
    int value = 42;
    int array[2] = { 7, 8 };
    T(const char *name) : name(name) { std::printf("+%s ", name); }
    T(const T &) = delete;
    ~T() { value = -1; array[1] = -1; std::printf("-%s ", name); }
};
struct D : T { D() : T("derived") {} };
struct Pair { T first; T second; };
struct Holder { const T &reference; int k; };
struct Number { const int &n; int k; };
struct Outer { Holder held; const T &second; };
T make(const char *name) { return T(name); }
// Members bound to members of the object around them.
struct Inner { const int &r; ~Inner() { std::printf("-inner%d ", r); } };
struct Around { int x; const Inner &inner = Inner{ x }; };
struct Itself { int a; const int &r = a; };
int through(const Around &a) { return a.inner.r; }

// Static references, and reference members of static objects.
const int &five() { static const int &r = 5; return r; }
const Number &number() { static Number n = { 6, 7 }; return n; }
const Number &braced() { static Number n{ 16, 17 }; return n; }
const Number &referred() { static const Number &n = Number{ 26, 27 }; return n; }
const T &named() { static const T &r = T("static"); return r; }
const Holder &held() { static Holder r = { T("static held"), 3 }; return r; }
inline const T &once() { static const T &r = make("inline"); return r; }
const int global = 8;
const int &g = 9;
const Number gn = { 10, 11 };
const Number gm{ 12, 13 };
const Number gv = { global, 14 };
const T &gt = T("global");
Holder gh = { T("global held"), 5 };

__attribute__((noinline)) int scribble() {
    volatile char used[4096];
    for (int i = 0; i < 4096; i++) used[i] = 77;
    return used[100];
}

template <class F> void line(F f) { f(); std::printf("\n"); }

int main() {
    std::printf("\n");
    named(); held(); once();
    five(); number(); braced(); referred();
    scribble();
    std::printf("| %d %d %d %d %d ", five(), number().n, braced().n, referred().n, referred().k);
    std::printf("%d %d %d %d %d %d\n", g, gn.n, gn.k, gm.n, gm.k, gv.n);
    std::printf("%d %s %d %s %d\n", gt.value, gt.name, gh.reference.value, gh.reference.name, gh.k);
    std::printf("%d %d %d\n", named().value, held().reference.value, once().value);

    line([] { const T &r = T("whole"); std::printf("| %d ", r.value); });
    line([] { const T &r = D(); std::printf("| %d ", r.value); });
    line([] { const int &r = T("member").value; std::printf("| %d ", r); });
    line([] { int &&r = make("call").value; std::printf("| %d ", r); });
    line([] { const int &r = make("element").array[1]; std::printf("| %d ", r); });
    line([] { const int (&r)[2] = T("array").array; std::printf("| %d ", r[1]); });
    line([] { const T &r = Pair{ T("first"), T("second") }.second; std::printf("| %d ", r.value); });
    line([] { const int &r = Pair{ T("first"), T("second") }.second.array[0]; std::printf("| %d ", r); });
    line([] { const T &r = static_cast<T &&>(T("cast")); std::printf("| "); (void)r; });
    line([] { const char *const &r = T("name").name; std::printf("| %s ", r); });
    line([] { Holder h{ T("braces"), 1 }; std::printf("| %d ", h.reference.value); });
    line([] { Holder h = { make("equals"), 1 }; std::printf("| %d ", h.reference.value); });
    line([] { const Holder &h = Holder{ T("referred"), 1 }; std::printf("| %d ", h.reference.value); });
    line([] { Outer o{ { T("a"), 1 }, T("b") }; std::printf("| %d %d ", o.held.reference.value, o.second.value); });
    line([] { Outer o = { { T("a"), 1 }, T("b") }; std::printf("| %d %d ", o.held.reference.value, o.second.value); });
    line([] { Holder a[2] = { { T("0"), 0 }, { T("1"), 1 } }; std::printf("| %d %d ", a[0].reference.value, a[1].reference.value); });
    line([] { const Around &a = Around{ 2 }; std::printf("| %d ", a.inner.r); });
    line([] { Around a{ 3 }; std::printf("| %d %d ", a.inner.r, through(Around{ 4 })); });
    line([] { const Itself &i = Itself{ 5 }; std::printf("| %d ", i.r); });
    // Not kept: a new object's, and a pointer's target.
    line([] { Holder *p = new Holder{ T("new"), 2 }; std::printf("| %d ", p->k); delete p; });
    line([] { const int &r = *&(const int &)T("gone").value; (void)r; std::printf("| "); });
    // In a loop, made and ended each time around.
    for (int i = 0; i < 2; i++) { const T &r = T(i ? "one" : "zero"); std::printf("| %s ", r.name); if (!i) continue; std::printf("last "); }
    std::printf("\n");
    std::fflush(stdout);
    std::_Exit(0);
}

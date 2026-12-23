// GNU C++'s statement expression is a prvalue: the value of its last
// expression, taken before that expression's temporaries and the block's
// objects are destroyed.
#include <cstdio>

static int live, made;

struct Guard {
    int id;
    Guard(int i) : id(i) { live++; std::printf("+%d ", i); }
    ~Guard() { std::printf("-%d ", id); id = -1; live--; }
    long twice() const { return id * 2L; }
};
struct Value {
    long v;
    explicit Value(long v) : v(v) { live++; made++; }
    Value(const Value &o) : v(o.v) { live++; made++; }
    ~Value() { v = -1; live--; }
};
struct Plain { int a, b, c, d, e, f; };

static int number(int n) { return ({ Guard g(n); g.id + 1; }); }
static double real(int n) { return ({ Guard g(n); g.id + 0.5; }); }
static Value returned() { return ({ Value inner(16); inner; }); }
static Plain plain(int n) { return ({ Guard g(n); Plain p = {g.id, 2, 3, 4, 5, g.id + 1}; p; }); }
template <class T> static long deduce(T &&t) { return t.v; }
static int leaves(int n) {
    int r = ({ Guard g(n); if (n > 5) return g.id * 100; g.id; });
    return r + 1;
}
static int global = 5;
static int &reference() { return global; }

int main() {
    std::printf("| %d\n", number(1));
    std::printf("| %.1f\n", real(2));
    { long v = returned().v; std::printf("%ld %d\n", v, live); }
    { long v = deduce(({ Value inner(17); inner; })); std::printf("%ld %d\n", v, live); }
    { long v = deduce(({ Value(18); })); std::printf("%ld %d\n", v, live); }
    { Plain p = plain(3); std::printf("| %d %d\n", p.a, p.f); }
    { auto v = ({ Guard g(4); g.id + 1L; }); std::printf("| %ld %zu\n", v, sizeof v); }
    { long v = ({ Guard(5).twice(); }); std::printf("| %ld\n", v); }
    std::printf("| %d\n", leaves(1));
    std::printf("| %d\n", leaves(6));
    { int v = ({ Guard a(1); int k = ({ Guard b(2); a.id + b.id; }); Guard c(k); a.id + c.id; }); std::printf("| %d\n", v); }
    { Value v = ({ Value a(7); a.v++; a; }); std::printf("%ld %d\n", v.v, live); }
    std::printf("%d\n", live);
    ({ Guard g(8); (void)g; });
    std::printf("| %d\n", live);
    { int k = ({ int n = 0; for (int i = 0; i < 3; i++) { Guard g(i); if (i == 1) continue; n += g.id; } n; }); std::printf("| %d\n", k); }
    { const char *s = ({ static char text[] = "text"; Guard g(1); text; }); std::printf("| %s\n", s); }
    { int x = ({ reference(); }); x++; std::printf("%d %d\n", x, global); }
    { bool b = ({ Guard g(0); g.id == 0; }) && !({ Guard g(0); g.id; }); std::printf("| %d\n", b); }
    { int n = 0; while (({ Guard g(n); n++; g.id < 2; })) std::printf(". "); std::printf("| %d\n", n); }
    { auto f = [](int a) { return ({ Guard g(a); g.twice(); }); }; std::printf("| %ld\n", f(9)); }
    std::printf("%ld\n", ({ Guard g(2); g; }).twice());
    std::printf("%d\n", ({ 1; 2; 3; }) + ({ int a = 4; a; }));
    return live;
}

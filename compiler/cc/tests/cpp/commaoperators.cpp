// An overloaded `operator,`: a member, a free one, a template, an enum's,
// a void one, in a fold, and beside the built-in comma.
#include <cstdio>

struct V {
    int a[4];
    int n = 0;
    V &operator<<(int x) { n = 0; a[n++] = x; return *this; }
    V &operator,(int x) { a[n++] = x; return *this; }
};
enum E { e1 = 1, e2 };
static int operator,(E a, E b) { return a * 10 + b; }
struct F { int k; };
static F operator,(const F &a, const F &b) { return {a.k * 10 + b.k}; }
static F operator,(int a, const F &b) { return {a * 100 + b.k}; }
template<class... T> static F right(T... t) { return (t, ...); }
template<class... T> static F left(T... t) { return (..., t); }
struct Q { template<class T> int operator,(T t) const { return sizeof(t) + (int)t; } };
struct None {};
template<class T, class U> static auto both(T t, U u) { return t, u; }
struct Void {};
static int count;
static void operator,(Void, int x) { count += x; }
static int say(const char *s) { printf("%s ", s); return 0; }

int main() {
    V v;
    (v << 1, 2, 3, 4);
    printf("%d %d %d %d %d\n", v.n, v.a[0], v.a[1], v.a[2], v.a[3]);
    printf("%d %d\n", (e1, e2), (e1, 5));
    F f = (F{1}, F{2}, F{3});
    printf("%d\n", f.k);
    f = (say("x"), F{1}, 7, F{2});
    printf("%d\n", f.k);
    printf("%d %d\n", right(F{1}, F{2}, F{3}).k, left(F{1}, F{2}, F{3}).k);
    printf("%d %d\n", (Q(), 'a'), (Q(), 3L));
    printf("%d %d %d\n", (None(), 4), both(e2, e1), both(None(), 9));
    Void w;
    w, 5;
    ((void)0, w, 6), 7;
    (void)w, 9;
    printf("%d\n", count);
    for (int i = 0, j = 5; i < j; i++, j--) printf("%d%d ", i, j);
    int i = 0;
    i = 1, i += 2, i++;
    printf("%d\n", i);
}

// The returns of a function share the ends of its objects with the fast
// back end (cpp.finishEnds): every object is destroyed once, in the same
// order, and the value returned is the one made before. tools/check_fx.sh
// counts the destructor calls of `picks` and `walks`.
#include <stdio.h>

static int depth;
static char order[4096];
static int length;
static void say(char kind, int name)
{
    order[length++] = kind;
    order[length++] = (char)('a' + name);
}
static void show(const char *what)
{
    order[length] = 0;
    printf("%s: %s (%d)\n", what, order, depth);
    length = 0;
}

struct Noisy {
    int name;
    __attribute__((noinline)) Noisy(int n) : name(n) { depth++; say('+', n); }
    __attribute__((noinline)) ~Noisy() { depth--; say('-', name); }
    Noisy(const Noisy &) = delete;
    int twice() const { return name * 2; }
};

// A class returned in the caller's memory, that knows where it lies.
struct Held {
    Held *self;
    int value;
    Held() : self(this), value(0) { depth++; }
    Held(int v) : self(this), value(v) { depth++; }
    Held(Held &&o) : self(this), value(o.value) { o.value = -1; depth++; say('>', 0); }
    Held(const Held &o) : self(this), value(o.value) { depth++; say('=', 0); }
    ~Held() { depth--; if (self != this) say('!', 1); }
};
struct Pair { long a; int b; };
struct Mixed { double x; int n; };

__attribute__((noinline)) int picks(int x)
{
    Noisy a(0);
    if (x == 0) return 10;
    if (x == 1) return a.twice() + 11;
    Noisy b(1);
    if (x == 2) return b.twice();
    for (int i = 0; i < 3; i++) {
        Noisy c(2);
        if (x == 3 + i) return c.twice() * 100 + i;
        if (x == 20 + i) continue;
        if (x == 30 + i) break;
    }
    {
        Noisy d(3);
        if (x == 6) return -1;
        if (x == 7) goto end;
    }
    if (x == 8) return a.name + b.name;
end:
    return 99;
}

__attribute__((noinline)) void walks(int x, int *out)
{
    Noisy a(0);
    *out = 1;
    if (x == 0) return;
    Noisy b(1);
    *out = 2;
    if (x == 1) return;
    {
        Noisy c(2);
        *out = 3;
        if (x == 2) return;
    }
    *out = 4;
}

// Falls off its end after a loop, the parameters objects too.
__attribute__((noinline)) void falls(Noisy *p, int x, Held h)
{
    if (x == 0) return;
    Noisy a(4);
    while (x > 0) {
        Noisy b(5);
        x--;
        if (x == 5) return;
    }
    p->name += h.value;
}

__attribute__((noinline)) const int &refers(int x, const int &a, const int &b)
{
    Noisy n(6);
    if (x) return a;
    Noisy m(7);
    return b;
}

__attribute__((noinline)) Pair pairs(int x)
{
    Noisy n(6);
    if (x == 0) return { 1, 2 };
    Noisy m(7);
    if (x == 1) return { 3, m.name };
    Pair p = { n.name, 5 };
    return p;
}
__attribute__((noinline)) Mixed mixes(int x)
{
    Noisy n(6);
    if (x == 0) return { 1.5, 2 };
    Noisy m(7);
    return { n.name * 0.5, m.name };
}
__attribute__((noinline)) float floats(int x)
{
    Noisy n(6);
    if (x == 0) return 0.25f;
    Noisy m(7);
    if (x == 1) return m.name;
    return n.name / 4.0f;
}

// In the caller's memory: made there, a local made there, one moved out.
__attribute__((noinline)) Held made(int x)
{
    Noisy n(0);
    if (x == 0) return Held(5);
    Noisy m(1);
    if (x == 1) return { };
    if (x == 2) return m.name + 7;
    return Held(n.name + 9);
}
__attribute__((noinline)) Held named(int x)
{
    Noisy n(0);
    Held h(3);
    if (x == 0) return h;
    Noisy m(1);
    h.value = 4;
    if (x == 1) return h;
    Noisy o(2);
    h.value += o.name;
    return h;
}
__attribute__((noinline)) Held either(int x)
{
    Noisy n(0);
    Held h(3);
    if (x == 0) return h;
    Noisy m(1);
    if (x == 1) return Held(8);
    Held k(6);
    Noisy o(2);
    if (x == 2) return k;
    if (x == 3) return h;
    return { };
}

// Temporaries of the returned expression, a flag for one made in a branch.
__attribute__((noinline)) int temporaries(int x)
{
    Noisy n(0);
    if (x == 0) return Noisy(1).twice();
    if (x == 1) return x && Noisy(2).twice() ? 5 : 6;
    Noisy m(3);
    return x > 2 ? Noisy(4).name : m.name;
}

// A return out of a statement expression, with temporaries made before it.
__attribute__((noinline)) int inside(int x)
{
    Noisy n(0);
    int sum = Noisy(1).twice() && ({
        Noisy m(2);
        if (x == 0) return -7;
        if (x == 1) return m.name;
        m.twice();
    });
    if (x == 2) return sum + 1;
    return sum;
}

struct Closes {
    int x;
    Noisy member;
    Closes(int v) : x(v), member(8)
    {
        Noisy a(0);
        if (v == 0) return;
        Noisy b(1);
        if (v == 1) return;
        x = 50;
    }
    ~Closes()
    {
        Noisy a(2);
        if (x == 0) return;
        Noisy b(3);
        if (x == 1) return;
        say('x', 0);
    }
};

template<class T> __attribute__((noinline)) auto deduced(T x)
{
    Noisy a(0);
    auto inner = [&](int y) {
        Noisy b(1);
        if (y == 0) return 1;
        Noisy c(2);
        if (y == 1) return 2;
        return a.name + 3;
    };
    if (x == 0) return inner(0);
    Noisy d(3);
    if (x == 1) return inner(1);
    return inner(2) * 10;
}

// At compile time too.
struct Counter {
    int *count;
    constexpr Counter(int *c) : count(c) { *count += 1; }
    constexpr ~Counter() { *count *= 2; }
};
constexpr int counted(int x, int *out)
{
    Counter a(out);
    if (x == 0) return 1;
    for (int i = 0; i < 4; i++) {
        Counter b(out);
        if (x == i + 1) return i;
    }
    Counter c(out);
    if (x == 9) return 9;
    return 10;
}
constexpr void settles(int x, int *out)
{
    Counter a(out);
    if (x == 0) return;
    Counter b(out);
    if (x == 1) return;
    *out += 5;
}
constexpr int both(int x)
{
    int n = 0;
    int r = counted(x, &n);
    settles(x, &n);
    return r * 1000 + n;
}
static_assert(both(0) == 1006);
static_assert(both(1) == 40);
static_assert(both(3) == 2000 + both(3) % 1000);

int main()
{
    static const int picked[] = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 20, 31 };
    for (int x : picked) {
        printf("%d ", picks(x));
        show("picks");
    }
    for (int x = 0; x < 4; x++) {
        int out = 0;
        walks(x, &out);
        printf("%d ", out);
        show("walks");
    }
    {
        Noisy p(9);
        for (int x = 0; x < 9; x += 4) falls(&p, x, Held(1));
        printf("%d ", p.name);
        p.name = 9;
    }
    show("falls");
    int one = 1, two = 2;
    const int *first = &refers(1, one, two), *second = &refers(0, one, two);
    printf("%d %d %d ", first == &one, second == &two, depth);
    show("refers");
    for (int x = 0; x < 3; x++) {
        Pair p = pairs(x);
        Mixed m = mixes(x);
        float f = floats(x);
        printf("%ld %d %.2f %d %.2f ", p.a, p.b, m.x, m.n, f);
        show("values");
    }
    for (int x = 0; x < 5; x++) {
        Held a = made(x), b = named(x), c = either(x);
        printf("%d %d %d %d %d ", a.value, b.value, c.value, a.self == &a && b.self == &b && c.self == &c, depth);
        show("held");
    }
    for (int x = 0; x < 4; x++) {
        int t = temporaries(x);
        show("temporaries");
        int i = inside(x);
        printf("%d %d ", t, i);
        show("inside");
    }
    for (int x = 0; x < 3; x++) {
        { Closes c(x); }
        int d = deduced(x);
        long e = deduced((long)x);
        printf("%d %ld ", d, e);
        show("closes");
    }
    volatile int none = 0;
    constexpr int known[] = { both(0), both(1), both(2), both(3), both(4), both(5), both(9) };
    for (int x = 0; x < 7; x++) printf("%d %d ", known[x], both((x == 6 ? 9 : x) + none));
    printf("\n%d\n", depth);
    return 0;
}

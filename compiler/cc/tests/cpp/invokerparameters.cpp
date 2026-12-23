// A captureless lambda called through a pointer to a function: "the same
// effect as invoking the closure type's function call operator"
// ([expr.prim.lambda.closure]/8). A class parameter is the object the
// caller made: not moved again, not made at another address, destroyed once.
#include <cstdio>
#include <memory>
#include <string>
#include <utility>

static int copies, moves, destroyed;
struct Counted {
    int value;
    explicit Counted(int v) : value(v) {}
    Counted(const Counted &o) : value(o.value) { copies++; }
    Counted(Counted &&o) : value(o.value) { o.value = -1; moves++; }
    ~Counted() { destroyed++; }
};
struct Fixed {
    int value;
    Fixed *self;
    explicit Fixed(int v) : value(v), self(this) {}
    Fixed(const Fixed &) = delete;
    Fixed(Fixed &&) = delete;
    ~Fixed() { destroyed++; if (self != this) std::printf("destroyed at another address\n"); }
};
struct Small { int a, b; };

static void report() {
    std::printf(", copies %d moves %d destroyed %d\n", copies, moves, destroyed);
    copies = moves = destroyed = 0;
}

template <class F> static int through(F f, int v) { return f(Fixed(v), Counted(v)); }

int main() {
    int (*byValue)(Counted) = [](Counted c) { return c.value; };
    Counted c(5);
    std::printf("%d", byValue(c)); report();
    std::printf("%d", byValue(Counted(6))); report();
    std::printf("%d", byValue(std::move(c))); report();
    int (*pinned)(Fixed) = [](Fixed f) { return f.self == &f ? f.value : -f.value; };
    std::printf("%d", pinned(Fixed(7))); report();
    int (*mixed)(int, Fixed, double, Small, Counted &&, Fixed) = [](int i, Fixed f, double d, Small s, Counted &&r, Fixed g) {
        return (f.self == &f && g.self == &g) ? i + f.value + int(d) + s.a * s.b + r.value + g.value : -1;
    };
    std::printf("%d", mixed(1, Fixed(20), 300.5, Small{40, 100}, Counted(50000), Fixed(600000))); report();
    // (Unnamed parameters, and a result made in the caller's buffer.)
    Fixed (*result)(Counted, Fixed) = [](Counted, Fixed f) { return Fixed(f.value + 1); };
    { Fixed r = result(Counted(1), Fixed(8)); std::printf("%d %d", r.value, r.self == &r); }
    report();
    std::unique_ptr<int> (*owner)(std::unique_ptr<int>, std::string) = [](std::unique_ptr<int> p, std::string s) { *p += int(s.size()); return p; };
    std::printf("%d\n", *owner(std::make_unique<int>(10), "a string longer than the buffer in the object"));
    std::printf("%d", through(+[](Fixed f, Counted n) { return (f.self == &f) * 10 + n.value; }, 9)); report();
    return 0;
}

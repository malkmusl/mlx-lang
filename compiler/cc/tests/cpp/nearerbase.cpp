// An object copied from one of a class derived from its own, where the class
// has a constructor taking its own base too: the copy takes the nearer base,
// this class, and nothing is made anew from the farther one. (WebCore's
// ThreadableLoaderOptions -> ResourceLoaderOptions -> FetchOptions.)
#include <cstdio>
#include <utility>

struct Far {
    int far = 1;
};

struct Near : Far {
    Near() = default;
    Near(Far f) : Far(f), near(-1) { }
    Near(int a, int b) : near(a + b) { }
    int near = 2;
    unsigned bit : 1 = 1;
};

struct Own : Near {
    int own = 3;
};

struct Holder {
    Holder(Own& o) : near { o } { }
    Near near;
};

// Taking the derived class itself, or a base nearer than this one: these are
// the better conversions.
struct Middle;
struct Base {
    Base() = default;
    Base(const Middle&);
    int value = 4;
};
struct Middle : Base { };
struct Last : Middle { };
Base::Base(const Middle&) : value(5) { }

// Braces around one object of a derived class copy it, also where the class
// is an aggregate and its first base would take the object, and where the
// object converts to what a constructor takes.
struct Number {
    int value;
};

struct Plain : Far {
    int plain = 6;
};

struct Counted : Far {
    Counted() = default;
    template<class... A> Counted(int first, A...) : counted(first) { }
    int counted = 7;
};

struct Converts : Plain {
    operator int() const { return 70; }
    operator Number() const { return { 71 }; }
};

struct CountedConverts : Counted {
    operator int() const { return 72; }
};

// A template that takes the derived class itself is the better match.
struct Any {
    Any() = default;
    template<class T> Any(const T&) : any(9) { }
    int any = 8;
};
struct OfAny : Any { };

static int taken(Near n) { return n.near * 10 + n.bit; }

static Near given(Own& o) { return o; }

int main()
{
    Own own;
    own.far = 7;
    own.near = 8;
    own.bit = 0;
    Near a = own;
    Near b(own);
    Near c { own };
    Near d = std::move(own);
    Near e;
    e = own;
    printf("%d %d %d %d %d\n", a.near, b.near, c.near, d.near, e.near);
    printf("%d %d %d %d\n", a.far, a.bit, taken(own), given(own).near);
    printf("%d\n", Holder(own).near.near);
    Far far;
    Near f = far;
    printf("%d %d\n", f.near, f.far);
    Middle middle;
    Last last;
    Base g = middle;
    Base h = last;
    Base i = g;
    printf("%d %d %d\n", g.value, h.value, i.value);
    Converts converts;
    converts.plain = 60;
    Plain j { converts };
    Plain k = { converts };
    CountedConverts many;
    many.counted = 61;
    Counted l { many };
    Counted m = many;
    Counted n(many);
    OfAny of;
    of.any = 62;
    Any o { of };
    Any p = o;
    printf("%d %d %d %d %d %d %d\n", j.plain, k.plain, l.counted, m.counted, static_cast<Counted>(many).counted, o.any, p.any);
    (void)n;
}

// C++17's prvalues ([dcl.init.general]/16.6.1, [class.temporary]): an
// expression making an object of a class makes the object initialized from
// it, whatever is around it (casts, commas, conditions, parentheses): no
// copy, no move, the object at one address from its constructor to its
// destructor, and destroyed once.
#include <cstdio>
#include <cstdlib>
#include <string>
#include <utility>

static int made, copied, moved, destroyed, elsewhere;

struct Pin {
    Pin *self;
    int value;
    explicit Pin(int v = 0) : self(this), value(v) { made++; }
    Pin(const Pin &o) : self(this), value(o.value) { made++; copied++; }
    Pin(Pin &&o) : self(this), value(o.value) { o.value = -1; made++; moved++; }
    ~Pin() { destroyed++; if (self != this) elsewhere++; }
};

// Neither copied nor moved: every use of it below must elide.
struct Fixed {
    Fixed *self;
    int value;
    explicit Fixed(int v) : self(this), value(v) { made++; }
    Fixed(const Fixed &) = delete;
    Fixed(Fixed &&) = delete;
    ~Fixed() { destroyed++; if (self != this) elsewhere++; }
};

// Copied by a constructor, destroyed by nothing.
struct Plain {
    Plain *self;
    int value;
    explicit Plain(int v) : self(this), value(v) {}
    Plain(const Plain &o) : self(this), value(o.value) { copied++; }
    bool ok() const { return self == this; }
};

static void report(const char *what) {
    std::printf("%-24s made %d copied %d moved %d destroyed %d", what, made, copied, moved, destroyed);
    if (elsewhere) std::printf(" ELSEWHERE %d", elsewhere);
    std::printf("\n");
    made = copied = moved = destroyed = elsewhere = 0;
}

static Pin pin(int v) { return Pin(v); }
static Fixed fixed(int v) { return Fixed(v); }
static int take(Pin p) { return p.self == &p ? p.value : -p.value; }
static int takeFixed(Fixed p) { return p.self == &p ? p.value : -p.value; }
static int takePlain(Plain p) { return p.ok() ? p.value : -p.value; }
static int look(const Pin &p) { return p.self == &p ? p.value : -p.value; }

static void casts() {
    { Pin a = static_cast<Pin>(Pin(1)); std::printf("%d ", look(a)); }
    { Pin a = (Pin)pin(2); std::printf("%d ", look(a)); }
    { Pin a = Pin(Pin(Pin(3))); std::printf("%d ", look(a)); }
    { Pin a(Pin(pin(4))); std::printf("%d ", look(a)); }
    { Pin a{Pin{Pin(5)}}; std::printf("%d ", look(a)); }
    { const Pin a = static_cast<const Pin>(pin(6)); std::printf("%d ", look(a)); }
    { Fixed a = Fixed(static_cast<Fixed>(fixed(7))); std::printf("%d\n", a.self == &a ? a.value : -1); }
    report("casts");
}

static void uses() {
    std::printf("%d %d ", take(Pin(Pin(1))), take(Pin(pin(2))));
    std::printf("%d %d ", takeFixed(Fixed(fixed(3))), takeFixed((made++, made--, Fixed(4))));
    std::printf("%d ", (Pin(Pin(5))).value);
    Pin *p = new Pin(Pin(pin(6)));
    Fixed *q = new Fixed(static_cast<Fixed>(Fixed(7)));
    std::printf("%d %d ", look(*p), q->self == q ? q->value : -1);
    delete p;
    delete q;
    auto held = [c = Pin(Pin(8))] { return look(c); };
    std::printf("%d ", held());
    auto fixedHeld = [c = Fixed(fixed(9))] { return c.self == &c ? c.value : -1; };
    std::printf("%d ", fixedHeld());
    (void)Pin(Pin(10));
    (void)Pin(pin(11));
    std::printf("%d %d\n", takePlain(Plain(12)), takePlain(Plain(Plain(13))));
}

struct Members {
    Pin a;
    Fixed b;
    Pin c[2];
    Members(bool one) : a(one ? Pin(1) : pin(2)), b(one ? fixed(3) : Fixed(4)), c{Pin(Pin(5)), one ? pin(6) : pin(7)} {}
};

struct Braces { Pin a; Fixed b; int c; };

static void conditions(int i) {
    { Pin a = i ? Pin(1) : pin(2); std::printf("%d ", look(a)); }
    { Fixed a = i ? fixed(3) : Fixed(4); std::printf("%d ", a.self == &a ? a.value : -1); }
    { Fixed a = i ? i > 5 ? Fixed(5) : fixed(6) : (Fixed)fixed(7); std::printf("%d ", a.self == &a ? a.value : -1); }
    std::printf("%d ", take(i ? pin(8) : Pin(9)));
    std::printf("%d ", takeFixed(i ? fixed(10) : Fixed(11)));
    std::printf("%d ", look(i ? pin(12) : Pin(13)));
    std::printf("%d ", (i ? Pin(14) : Pin(15)).value);
    { const Pin &r = i ? Pin(16) : pin(17); std::printf("%d ", look(r)); }
    { Fixed *p = new Fixed(i ? Fixed(18) : fixed(19)); std::printf("%d ", p->self == p ? p->value : -1); delete p; }
    i ? Pin(20) : pin(21);
    { Plain a = i ? Plain(22) : Plain(23); std::printf("%d", a.ok() ? a.value : -1); }
    std::printf("\n");
    report("conditions");
}

static void objects(int i) {
    Pin x(100), y(200);
    { Pin a = i ? x : Pin(1); std::printf("%d ", look(a)); }
    { Pin a = i ? Pin(2) : y; std::printf("%d ", look(a)); }
    { Pin a = i ? std::move(x) : Pin(3); std::printf("%d ", look(a)); }
    { Pin a = i ? Pin(4) : std::move(y); std::printf("%d ", look(a)); }
    x.value = 100;
    { Pin a = i ? std::move(x) : std::move(y); std::printf("%d ", look(a)); }
    x.value = 100;
    { Pin a = i ? std::move(x) : y; std::printf("%d ", look(a)); }
    { Pin a = i ? x : y; std::printf("%d ", look(a)); }
    { const Pin &c = y; Pin &r = x; const Pin &e = i ? r : c; std::printf("%d %d %d\n", &e == &x, x.value, y.value); }
}

// The temporaries of a branch live to the end of the full expression.
struct Loud {
    const char *name;
    Loud(const char *n) : name(n) { std::printf("+%s ", n); }
    ~Loud() { std::printf("-%s ", name); }
    int size() const { return 3; }
};
struct Text {
    std::string text;
    Text(const Loud &l) : text(l.name) { std::printf("T(%s) ", l.name); }
    ~Text() { std::printf("~T(%s) ", text.c_str()); }
};
static const Text &same(const Text &t) { return t; }
static void branches(int i) {
    std::printf("%s ", same(i ? Text(Loud("one")) : Text(Loud("two"))).text.c_str());
    std::printf("end\n");
    { Text t = i ? Text("three") : Text(Loud("four")); std::printf("in "); }
    std::printf("end\n");
    { Text t = i > 9 ? Text("five") : i ? Text("six") : Text("seven"); std::printf("in "); }
    std::printf("end\n");
    std::string s = i ? "eight" : std::string("nine");
    std::string t = i ? std::string("a long string that is not kept in the object itself") : "ten";
    std::printf("%s %s\n", s.c_str(), t.c_str());
}

// Conversions: what the operator returns is the object made.
struct Source {
    int v;
    operator Pin() const { return Pin(v); }
    operator Fixed() const { return Fixed(v); }
};
static void conversions(int i) {
    Source s{1};
    Pin a = s;
    Pin b(s);
    Fixed c = s;
    Fixed d(static_cast<Fixed>(s));
    std::printf("%d %d %d %d ", look(a), look(b), c.self == &c, d.self == &d);
    std::printf("%d %d\n", take(s), takeFixed(s));
    Pin e = i ? static_cast<Pin>(s) : Pin(2);
    std::printf("%d\n", look(e));
}

static Pin chosen(int i) { return i ? Pin(1) : pin(2); }
static Fixed fixedChosen(int i) { return i ? static_cast<Fixed>(Fixed(1)) : (Fixed)fixed(2); }
static Fixed nested(int i) { return (i++, (i++, Fixed(fixed(i)))); }

struct Base { Base *self; int v; Base(int v) : self(this), v(v) {} Base(const Base &o) : self(this), v(o.v) {} virtual ~Base() {} virtual int kind() const { return 1; } };
struct More : Base { int w; More(int v) : Base(v), w(v * 2) {} int kind() const override { return 2; } };
static void slices(int i) {
    More m(4);
    Base b(5);
    Base c = i ? m : b;
    Base d = i ? More(6) : b;
    Base &e = i ? m : b;
    std::printf("%d %d, %d %d, %d %d\n", c.v, c.kind(), d.v, d.kind(), e.v, e.kind());
}

static Pin global = made >= 0 ? Pin(pin(31)) : Pin(32);
static Fixed globalFixed = Fixed(Fixed(33));

int main(int argc, char **) {
    std::printf("%d %d\n", look(global), globalFixed.self == &globalFixed);
    made = 0;
    casts();
    uses();
    report("uses");
    { Members m(argc == 1); std::printf("%d %d %d %d\n", look(m.a), m.b.self == &m.b, look(m.c[0]), look(m.c[1])); }
    report("members");
    { Braces b{Pin(Pin(5)), argc ? Fixed(6) : fixed(7), 8}; std::printf("%d %d\n", look(b.a), b.b.self == &b.b); }
    report("braces");
    conditions(argc);
    objects(argc);
    report("objects");
    branches(argc);
    conversions(argc);
    report("conversions");
    { Pin a = chosen(argc); Fixed b = fixedChosen(argc), c = fixedChosen(0), d = nested(1); std::printf("%d %d %d %d\n", look(a), b.self == &b, c.self == &c, d.self == &d ? d.value : -1); }
    report("returns");
    slices(argc);
    static Fixed kept = argc ? fixed(8) : Fixed(9);
    std::printf("%d\n", kept.self == &kept ? kept.value : -1);
    std::fflush(stdout);
    std::_Exit(0);
}

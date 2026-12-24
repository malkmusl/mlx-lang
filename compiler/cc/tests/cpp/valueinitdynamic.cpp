// Value-initialization (`T{}`, `T()`, `= {}`, an element or a member the
// braces leave out) of a class whose default constructor nobody wrote:
// its storage zeroed, then default-initialized, a polymorphic class's
// vtable pointers set after its bases are made.
#include <stdio.h>
#include <string.h>
#include <new>
#include <string>

static void line(const char *what) { printf("\n%s:", what); }

struct Shape { int id; virtual ~Shape() {} virtual const char *name() const { return "shape"; } };
struct Named { int tag; Named() : tag(7) {} virtual const char *title() const { return "named"; } virtual ~Named() {} };
struct Square : Shape { int side; const char *name() const override { return "square"; } };
struct Card : Square, Named { int value; const char *title() const override { return "card"; } const char *name() const override { return "card shape"; } };
struct Root { int root; virtual const char *who() const { return "root"; } virtual ~Root() {} };
struct Left : virtual Root { int left; const char *who() const override { return "left"; } };
struct Right : virtual Root { int right; };
struct Both : Left, Right { int both; const char *who() const override { return "both"; } };
struct Defaulted : Shape { int x; Defaulted() = default; const char *name() const override { return "defaulted"; } };
struct Plain { std::string text; int number; };
struct Holder { Plain plain; Square square; int last; };
struct Writes { int x; Writes() {} virtual const char *name() const { return "writes"; } };

static const char *nameOf(const Shape &s) { return s.name(); }
static const char *titleOf(const Named &n) { return n.title(); }
static const char *whoOf(const Root &r) { return r.who(); }

template <class T, class F> static void in(F make, void (*show)(const T &)) {
    alignas(16) static unsigned char room[sizeof(T) + 16];
    memset(room, 0x5a, sizeof room);
    T *t = make(room);
    show(*t);
    t->~T();
}
static void showSquare(const Square &s) { printf(" %s %d %d", nameOf(s), s.id, s.side); }
static void showCard(const Card &c) { printf(" %s %s %d %d %d %d", nameOf(c), titleOf(c), c.id, c.side, c.tag, c.value); }
static void showBoth(const Both &b) { printf(" %s %d %d %d %d", whoOf(b), b.root, b.left, b.right, b.both); }
static void showDefaulted(const Defaulted &d) { printf(" %s %d %d", nameOf(d), d.id, d.x); }
static void showHolder(const Holder &h) { printf(" [%s] %d %s %d %d %d", h.plain.text.c_str(), h.plain.number, nameOf(h.square), h.square.id, h.square.side, h.last); }

struct Member {
    Square square;
    Card card;
    Both both;
    Member() : square{}, card(), both{} {}
};
struct Child : Square { int own; Child() : Square{}, own(1) {} };
static void showMember(const Member &m) { showSquare(m.square); showCard(m.card); showBoth(m.both); }
static void showChild(const Child &c) { showSquare(c); }

static void dirty() { volatile unsigned char stack[600]; for (int i = 0; i < 600; i++) stack[i] = 0x5a; }
static void locals() {
    Square a{};
    Card b = {};
    Both c{};
    Square d[3] = {};
    Holder e{};
    Defaulted f{};
    Card g = Card();
    Both h = Both{};
    showSquare(a); showCard(b); showBoth(c); showSquare(d[2]); showHolder(e); showDefaulted(f); showCard(g); showBoth(h);
}
static Card global{};
static Both globalBoth = {};
static Square many[2] = {};

int main() {
    line("new T{}"); in<Square>([](void *p) { return new (p) Square{}; }, showSquare);
    in<Card>([](void *p) { return new (p) Card{}; }, showCard);
    in<Both>([](void *p) { return new (p) Both{}; }, showBoth);
    in<Defaulted>([](void *p) { return new (p) Defaulted{}; }, showDefaulted);
    in<Holder>([](void *p) { return new (p) Holder{}; }, showHolder);
    line("new T()"); in<Square>([](void *p) { return new (p) Square(); }, showSquare);
    in<Card>([](void *p) { return new (p) Card(); }, showCard);
    in<Both>([](void *p) { return new (p) Both(); }, showBoth);
    in<Defaulted>([](void *p) { return new (p) Defaulted(); }, showDefaulted);
    in<Holder>([](void *p) { return new (p) Holder(); }, showHolder);
    line("members"); in<Member>([](void *p) { return new (p) Member; }, showMember);
    in<Child>([](void *p) { return new (p) Child; }, showChild);
    line("locals"); dirty(); locals();
    line("statics"); showCard(global); showBoth(globalBoth); showSquare(many[1]);
    line("copied"); Square s{}; s.side = 5; Square t{s}; showSquare(t);
    Writes w{}; w.x = 3; Writes v{w}; printf(" %s %d", v.name(), v.x);
    printf("\n");
    return 0;
}

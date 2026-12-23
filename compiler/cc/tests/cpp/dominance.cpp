// The final overrider of a virtual base's function is the most derived
// class's that has one, on whatever path ([class.virtual]/2): a call
// through any base reaches it, and a pure function it overrides leaves the
// class abstract no more.
#include <cstdio>
#include <type_traits>

struct A { virtual int f() { return 1; } virtual int g() { return 10; } virtual ~A() {} };
struct B : virtual A { long b = 7; int f() override { return b == 7 ? 2 : -2; } };
struct C : virtual B {};
struct D : C { long d = 8; int g() override { return d == 8 ? 20 : -20; } };
struct Side : virtual A { long s = 9; };
struct Cross : Side, B {};
struct Crossed : B, Side { long c = 5; };
struct Virtually : virtual Side, virtual B { long v = 6; };
struct Deeper : virtual Virtually { long deeper = 1; };

struct Pure { virtual int value() = 0; virtual ~Pure() {} };
struct Gives : virtual Pure { long n = 30; int value() override { return n == 30 ? 3 : -3; } };
struct Takes : virtual Pure { int ask() { return value(); } };
struct Mixed : Takes, Gives {};
struct Only : virtual Gives {};
struct First { virtual int first() { return 1; } };
struct Leaves : First, Pure { };
struct Answers : First, Pure { int value() override { return 4; } };

static void show(const char *name, A *a) { std::printf("%s %d %d; ", name, a->f(), a->g()); }

int main() {
    A a; B b; C c; D d; Side side; Cross cross; Crossed crossed; Virtually virtually; Deeper deeper;
    show("a", &a); show("b", &b); show("c", &c); show("d", &d); show("side", &side);
    std::printf("\n");
    show("cross", &cross); show("crossed", &crossed); show("virtually", &virtually); show("deeper", &deeper);
    std::printf("\n");
    Side *s = &cross; std::printf("%d ", s->f()); s = &crossed; std::printf("%d ", s->f()); s = &virtually; std::printf("%d ", s->f()); s = &deeper; std::printf("%d\n", s->f());
    B *p = &c; std::printf("%d ", p->f() + p->g()); p = &d; std::printf("%d ", p->f() + p->g()); p = &deeper; std::printf("%d\n", p->f() + p->g());
    std::printf("%d %d %d\n", c.f(), d.f(), deeper.f());
    A *made = new Deeper; std::printf("%d\n", made->f()); delete made;

    Mixed mixed; Only only; Answers answers;
    Pure *pures[] = {&mixed, &only, &answers};
    for (Pure *pure : pures) std::printf("%d ", pure->value());
    std::printf("%d\n", mixed.ask());
    std::printf("%d%d%d%d%d%d%d\n", std::is_abstract<Pure>::value, std::is_abstract<Gives>::value, std::is_abstract<Takes>::value, std::is_abstract<Mixed>::value, std::is_abstract<Only>::value, std::is_abstract<Leaves>::value, std::is_abstract<Answers>::value);
    return 0;
}

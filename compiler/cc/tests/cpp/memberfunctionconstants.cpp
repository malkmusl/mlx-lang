// Constant pointers to member functions: in constexpr variables, results
// of constexpr functions, members of constant objects and template
// arguments, with the adjustment to the base's part of the object.
#include <cstdio>

struct A { long a = 5; long f(long x) const { return a * x; } };
struct B { long b = 6; long g(long x) const { return b + x; } virtual long v(long x) const { return b - x; } };
struct C : A, B { long c = 7; long h(long x) const { return c * x; } };
struct Front { long z = 9; };
struct D : Front, C {};

typedef long (C::*InC)(long) const;
typedef long (B::*InB)(long) const;

constexpr InB inB = &B::g;
constexpr InC converted = inB;
static const InC own = &C::h;
constexpr InC virtualOne = &B::v;
constexpr InC pick(int i) { return i == 0 ? static_cast<InC>(&A::f) : i == 1 ? &B::g : i == 2 ? &B::v : i == 3 ? &C::h : nullptr; }
static const InC picked = pick(1);
constexpr InC none = pick(9);

static_assert(inB != nullptr, "");
static_assert(pick(1) != nullptr, "");
static_assert(pick(9) == nullptr, "");
static_assert(!none, "");

struct Entry { const char *name; InB first; InC second; };
constexpr Entry entry = {"entry", &B::g, &B::g};
static_assert(entry.first != nullptr, "");
static_assert(entry.second != nullptr, "");
struct Made { InC member; constexpr Made(InC given) : member(given) {} };
constexpr Made made(&B::g);
constexpr Made table[] = {Made(&A::f), Made(&B::g), Made(&B::v), Made(none)};
struct Holder { static constexpr InC member = &B::g; static constexpr InB braced{&B::g}; };

template <InC function> long call(const C &c) { return (c.*function)(3); }
template <class T> struct Traits;
template <class R, class T, class... Args> struct Traits<R (T::*)(Args...) const> { typedef T Class; };
template <class T> const char *nameOf();
template <> const char *nameOf<A>() { return "A"; }
template <> const char *nameOf<B>() { return "B"; }
template <> const char *nameOf<C>() { return "C"; }

int main(int argc, char **) {
    C c;
    std::printf("%ld %ld %ld %ld\n", (c.*inB)(1), (c.*converted)(1), (c.*own)(1), (c.*virtualOne)(1));
    std::printf("%ld %d\n", (c.*picked)(1), none == nullptr);
    std::printf("%s %ld %ld\n", entry.name, (c.*entry.first)(1), (c.*entry.second)(1));
    std::printf("%ld\n", (c.*made.member)(2));
    for (const Made &each : table) std::printf("%ld ", each.member ? (c.*each.member)(2) : -1);
    std::printf("\n%ld %ld\n", (c.*Holder::member)(1), (c.*Holder::braced)(1));
    const InC local = entry.second;
    InC variable = inB;
    constexpr InC constant = pick(0);
    static const InC kept = local;
    std::printf("%ld %ld %ld %ld\n", (c.*local)(1), (c.*variable)(1), (c.*constant)(1), (c.*kept)(1));
    std::printf("%d %d %d\n", local == variable, local == own, converted == picked);
    D d;
    d.b = 60;
    long (D::*deep)(long) const = picked;
    const D *pointer = &d;
    std::printf("%ld %ld %d\n", (d.*deep)(1), (pointer->*deep)(2), deep == static_cast<long (D::*)(long) const>(&B::g));
    std::printf("%ld %ld\n", call<&C::h>(c), call<pick(3)>(c));
    std::printf("%s %s %s\n", nameOf<Traits<decltype(&C::f)>::Class>(), nameOf<Traits<decltype(&C::g)>::Class>(), nameOf<Traits<decltype(&C::h)>::Class>());
    auto lambda = [local](const C &x) { return (x.*local)(4); };
    InC both[2] = {&A::f, &B::g};
    std::printf("%ld %ld %ld\n", lambda(c), (c.*both[1])(1), (c.*(argc > 100 ? both[0] : both[1]))(5));
    return 0;
}

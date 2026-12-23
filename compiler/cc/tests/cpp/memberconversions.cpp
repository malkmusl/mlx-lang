// A pointer to a base's data member converted to one of a derived class
// ([conv.mem]/2) names the member in the base's part of the object,
// wherever the pointer comes from; the null one stays null, static_cast
// goes back.
#include <cstdio>

struct A { long a = 1; int x = 10; };
struct B { long b = 2; int y = 20; };
struct C : A, B { long c = 3; };
struct D : A, C { long d = 4; };

typedef long C::*InC;
static long B::*global = &B::b;
static long C::*fromGlobal = global;
static long C::*constant = &C::b;
constexpr long B::*known = &B::b;
constexpr long C::*knownInC = known;
static long C::*table[] = {&A::a, global, nullptr, &C::c, known};

static long read(const C &object, long C::*member) { return member ? object.*member : -1; }
static InC converted(long B::*member) { return member; }
static long C::*chosen(bool which, long B::*first, long C::*second) { return which ? static_cast<long C::*>(first) : second; }
template <class T, class M> static M get(T &object, M T::*member) { return object.*member; }
struct Constants {
    static constexpr long C::*inClass = known;
    static constexpr long C::*braced{&B::b};
};
struct Holder { long C::*member; Holder(long B::*m) : member(m) {} };

int main(int argc, char **) {
    C object;
    long B::*inB = argc > 100 ? nullptr : &B::b;
    long B::*none = argc > 100 ? inB : nullptr;
    long C::*implicit = inB;
    std::printf("%ld %ld %ld %ld\n", read(object, inB), read(object, implicit), read(object, static_cast<long C::*>(inB)), read(object, (long C::*)inB));
    std::printf("%ld %ld %d\n", read(object, none), read(object, converted(none)), converted(none) == nullptr);
    object.*implicit = 40;
    std::printf("%ld %ld\n", object.a, object.b);
    std::printf("%ld %ld %ld %ld\n", read(object, fromGlobal), read(object, constant), read(object, knownInC), read(object, converted(inB)));
    for (long C::*member : table) std::printf("%ld ", read(object, member));
    std::printf("\n%ld %ld\n", read(object, chosen(true, inB, &C::c)), read(object, chosen(false, inB, &C::c)));
    std::printf("%ld\n", object.*Holder(inB).member);
    implicit = &C::c;
    implicit = inB;
    std::printf("%d %d %d\n", implicit == inB, implicit == &C::b, implicit == &C::a);
    long B::*back = static_cast<long B::*>(implicit);
    B part;
    std::printf("%ld %d\n", part.*back, back == inB);
    D d;
    C &inner = d;
    long D::*deep = implicit;
    int B::*y = &B::y;
    int D::*deepY = y;
    d.*deep = 50;
    d.*deepY += 5;
    std::printf("%ld %d %ld\n", inner.b, inner.y, inner.a);
    std::printf("%d %d\n", get<B>(object, y), get(object, static_cast<int C::*>(y)));
    constexpr long C::*local = known;
    long C::*const constLocal = known;
    static long C::*kept = inB;
    std::printf("%ld %ld %ld %ld %ld\n", read(object, Constants::inClass), read(object, Constants::braced), read(object, local), read(object, constLocal), read(object, kept));
    return 0;
}

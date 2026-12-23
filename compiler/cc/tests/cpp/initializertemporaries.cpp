// Each mem-initializer of a constructor is a full expression
// ([class.base.init], [intro.execution]/5): the temporaries it makes are
// destroyed before the next member is made (a lock a temporary holds is
// released). So is a default member initializer used by a constructor, and
// the default arguments of an array element's constructor with each element
// ([class.temporary]/4).
#include <cstdio>
#include <memory>
#include <string>

struct Lock {
    static int held;
    const char *name;
    Lock(const char *n) : name(n) { held++; std::printf("+%s ", n); }
    ~Lock() { held--; std::printf("-%s ", name); }
    operator int() const { return held; }
};
int Lock::held;

static int held(const Lock &) { return Lock::held; }

struct Base { int v; Base(int n) : v(n) { std::printf("Base(%d) ", Lock::held); } };
struct Other { int v; Other(const Lock &l = Lock("default")) : v(l) { std::printf("Other(%d) ", Lock::held); } };
struct Pair { int a, b; };

struct Members : Base, Other {
    int first;
    int second = held(Lock("second"));
    int between = Lock::held;
    union { int inUnion; float f; };
    Pair pair;
    int array[2];
    Other other;
    std::string text;
    Members() : Base(held(Lock("base"))), first(held(Lock("first"))), inUnion(held(Lock("union"))),
        pair{held(Lock("pair")), held(Lock("of"))}, array{held(Lock("array")), Lock::held}, text(std::string("text of ") + "two strings") {
        std::printf("| %d\n", Lock::held);
    }
};

struct Virtual { int v; Virtual(int n) : v(n) { std::printf("Virtual(%d) ", Lock::held); } };
struct Left : virtual Virtual { int l; Left() : Virtual(held(Lock("left's virtual"))), l(held(Lock("left"))) {} };
struct Right : virtual Virtual { int r = held(Lock("right")); Right() : Virtual(1) {} };
struct Bottom : Left, Right { int b; Bottom() : Virtual(held(Lock("virtual"))), b(Lock::held) { std::printf("| %d\n", Lock::held); } };

// An implicit constructor and an inherited one.
struct Implicit { int a = held(Lock("a")); int b = Lock::held; Other o; int c = Lock::held; };
struct Inheriting : Base { using Base::Base; int a = held(Lock("inherited")); int b = Lock::held; };

struct Holder { Other elements[3]; int after = Lock::held; };

template <class... T> struct Many : T... { int last; template <class... A> Many(const A &...a) : T(a)..., last(Lock::held) {} };
struct One { int n; One(const Lock &l) : n(l) { std::printf("One "); } };
struct Two { int n; Two(const Lock &l) : n(l) { std::printf("Two "); } };

int main() {
    {
        Members m;
        std::printf("%d %d %d %d %d %d %d %d %d %d %s\n", m.Base::v, m.first, m.second, m.between, m.inUnion, m.pair.a, m.pair.b, m.array[0], m.array[1], m.other.v, m.text.c_str());
    }
    { Bottom b; std::printf("%d %d %d %d %d\n", b.v, b.l, b.r, b.b, Lock::held); }
    { Left l; std::printf("%d %d\n", l.v, l.l); }
    { Implicit i; std::printf("| %d %d %d\n", i.a, i.b, i.c); }
    { Inheriting i(3); std::printf("| %d %d\n", i.a, i.b); }
    { Holder h; std::printf("| %d %d %d\n", h.elements[0].v, h.elements[2].v, h.after); }
    { Other array[2]; std::printf("| %d %d\n", array[1].v, Lock::held); }
    { std::unique_ptr<Other[]> p(new Other[2]); std::printf("| %d %d\n", p[1].v, Lock::held); }
    { Many<One, Two> m("one", "two"); std::printf("| %d %d %d\n", m.One::n, m.Two::n, m.last); }
    return Lock::held;
}

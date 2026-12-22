// A function given to a constexpr function compares equal to the same
// function named in its body, at compile time as at run time.
#include <cstdio>

static int triple(int a) { return a * 3; }
static int later(int);
static constexpr int plus(int a) { return a + 7; }

static constexpr bool isTriple(int (*f)(int)) { return triple == f; }
static constexpr bool isLater(int (*f)(int)) { return f == later; }
static constexpr bool differs(int (*f)(int)) { return f != &triple; }
template<int (*P)(int)> struct Holds { static constexpr bool is(int (*f)(int)) { return P == f; } };
static constexpr int kind(int (*f)(int)) { return f == triple ? 1 : f == plus ? f(3) : 2; }

static_assert(isTriple(triple) && isTriple(&triple) && !isTriple(later));
static_assert(isLater(later) && !isLater(triple));
static_assert(!differs(triple) && differs(plus));
static_assert(Holds<triple>::is(triple) && !Holds<triple>::is(plus));

int main() {
    constexpr int a = kind(triple), b = kind(plus), c = kind(later);
    printf("%d %d %d %d\n", a, b, c, kind(plus));
    constexpr bool d = isTriple(triple), e = Holds<later>::is(later);
    printf("%d %d %d\n", d, e, isTriple(triple));
}

static int later(int a) { return a * 9; }

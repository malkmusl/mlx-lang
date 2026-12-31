// always_inline and noinline on members, constructors, members defined
// outside their class, templates and members of templates: the inliner
// of the fast back end does what each asks (tools/check_fx.sh reads its
// decisions about main's calls), whatever the body's size.
#define AI __attribute__((__always_inline__)) inline
#define NI __attribute__((__noinline__))
extern "C" int printf(const char*, ...);

// (Far above the size any other site takes; unsigned: it wraps.)
#define ROUND(r, x) r = r * (x) + 1; r ^= r >> 3; r = r * 7 + (x); r ^= r >> 5; r = r * 11; r ^= (x); r = r * 13 + 5; r ^= r >> 7; r = r * 17 + 3; r ^= r >> 9;
#define LARGE(r, x) ROUND(r, x) ROUND(r, x) ROUND(r, x) ROUND(r, x)

struct Plain {
    unsigned v;
    AI Plain(unsigned a) : v(a) { LARGE(v, a) }
    AI unsigned large(unsigned x) const { unsigned r = v; LARGE(r, x) return r; }
    AI unsigned later(unsigned x);
    unsigned laterCalled(unsigned x);
    NI unsigned small(unsigned x) const { return x + v; }
    NI static unsigned smallStatic(unsigned x) { return x + 1; }
};
unsigned Plain::later(unsigned x) { unsigned r = v; LARGE(r, x) return r; }
NI unsigned Plain::laterCalled(unsigned x) { return x ^ v; }

template<typename T> AI T largeOf(T x) { T r = x; LARGE(r, x) return r; }
template<typename T> NI T smallOf(T x) { return x + 2; }

template<typename T> struct Of {
    T v;
    AI T large(T x) { T r = x; LARGE(r, x) return r + v; }
    NI T small(T x) { return x + v; }
};

NI static unsigned smallHere(unsigned x) { return x + 5; }

unsigned given = 3;

int main() {
    Plain a(given), b(given + 1);
    unsigned r = a.large(given) + b.large(4) + a.small(given) + b.small(2);
    r += a.later(given) + b.later(4) + a.laterCalled(1) + b.laterCalled(given) + Plain::smallStatic(given) + Plain::smallStatic(4);
    r += largeOf<unsigned>(given) + largeOf<unsigned>(5) + largeOf<unsigned long>(given) + smallOf<unsigned>(given) + smallOf<unsigned>(4);
    Of<unsigned> q { given };
    r += q.large(given) + q.large(3) + q.small(1) + q.small(given) + smallHere(given) + smallHere(1);
    printf("%u\n", r);
}

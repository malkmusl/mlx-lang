// Leaves inlined at any depth (ir.inlineLeaf): a body with no call and no loop, member moves and arithmetic, is inlined where Skia's operators reach it, seven and more calls down; one marked noinline, one with a loop and one that is too big stay calls there. The values say the moves are the same either way.
#include <stdio.h>
#define NOINLINE __attribute__((noinline))

template<int N> struct Vec { Vec<N / 2> lo, hi; };
template<> struct Vec<1> { float val; };

// The leaf: two halves moved into one (skvx::join).
template<int N> static inline Vec<2 * N> join(const Vec<N>& lo, const Vec<N>& hi) { Vec<2 * N> v; v.lo = lo; v.hi = hi; return v; }
static inline Vec<1> add(const Vec<1>& a, const Vec<1>& b) { return { a.val + b.val }; }
template<int N> static inline Vec<N> add(const Vec<N>& a, const Vec<N>& b) { return join(add(a.lo, b.lo), add(a.hi, b.hi)); }

// Six bodies around the sum, each a call of the next: the leaves are eight and more calls below k_deep.
static inline Vec<4> level6(const Vec<4>& a, const Vec<4>& b) { return add(a, b); }
static inline Vec<4> level5(const Vec<4>& a, const Vec<4>& b) { return level6(a, b); }
static inline Vec<4> level4(const Vec<4>& a, const Vec<4>& b) { return level5(a, b); }
static inline Vec<4> level3(const Vec<4>& a, const Vec<4>& b) { return level4(a, b); }
static inline Vec<4> level2(const Vec<4>& a, const Vec<4>& b) { return level3(a, b); }
static inline Vec<4> level1(const Vec<4>& a, const Vec<4>& b) { return level2(a, b); }
extern "C" NOINLINE float k_deep(const float* p, const float* q) { Vec<4> a = { { { p[0] }, { p[1] } }, { { p[2] }, { p[3] } } }, b = { { { q[0] }, { q[1] } }, { { q[2] }, { q[3] } } }; Vec<4> s = level1(a, b); return s.lo.lo.val + s.lo.hi.val * 10 + s.hi.lo.val * 100 + s.hi.hi.val * 1000; }

// must NOT: a leaf marked noinline stays a call at any depth.
static NOINLINE int kept(int x) { return x * 3 + 1; }
static inline int k6(int x) { return kept(x) + 1; } static inline int k5(int x) { return k6(x) + 1; } static inline int k4(int x) { return k5(x) + 1; } static inline int k3(int x) { return k4(x) + 1; } static inline int k2(int x) { return k3(x) + 1; } static inline int k1(int x) { return k2(x) + 1; }
extern "C" NOINLINE int k_kept(int x) { return k1(x) + k1(x + 1); }

// must NOT (as a leaf): a body with a loop is no leaf; seven calls down it stays a call.
static inline int looped(int x) { int s = 0; for (int i = 0; i < x; ++i) { s += i * x; s ^= s >> 3; s += i; s *= 3; s -= x; s ^= i << 2; } return s; }
static inline int l6(int x) { return looped(x) + 1; } static inline int l5(int x) { return l6(x) + 1; } static inline int l4(int x) { return l5(x) + 1; } static inline int l3(int x) { return l4(x) + 1; } static inline int l2(int x) { return l3(x) + 1; } static inline int l1(int x) { return l2(x) + 1; }
extern "C" NOINLINE int k_looped(int x) { return l1(x) + l1(x + 2); }

// A leaf that reads and writes through its reference parameters, in order.
struct Acc { int sum; int count; };
static inline void note(Acc& a, int v) { a.sum += v; a.count += 1; if (a.sum > 1000) a.sum -= 1000; }
static inline void n6(Acc& a, int v) { note(a, v); note(a, v * 2); } static inline void n5(Acc& a, int v) { n6(a, v + 1); } static inline void n4(Acc& a, int v) { n5(a, v + 1); } static inline void n3(Acc& a, int v) { n4(a, v + 1); } static inline void n2(Acc& a, int v) { n3(a, v + 1); } static inline void n1(Acc& a, int v) { n2(a, v + 1); }
extern "C" NOINLINE int k_noted(int x) { Acc a = { 0, 0 }; for (int i = 0; i < x; ++i) n1(a, i * 37); return a.sum * 100 + a.count; }

int main() {
    float p[4] = { 1.5f, -2, 0.25f, 8 }, q[4] = { 0.5f, 3, 4, -1 };
    printf("deep %.2f\n", (double)k_deep(p, q));
    printf("kept %d\n", k_kept(5));
    printf("looped %d\n", k_looped(9));
    printf("noted %d\n", k_noted(40));
    return 0;
}

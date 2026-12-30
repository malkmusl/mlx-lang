// An object of a class with a conversion function to a GCC vector where a
// vector is wanted: converted, not its bytes taken for the lanes.
#include <cstdio>
#include <xmmintrin.h>
typedef float F4 __attribute__((vector_size(16))); typedef int I4 __attribute__((vector_size(16)));
static int calls;
struct Conv { float k; operator F4() const { calls++; return F4{k, k + 1, k + 2, k + 3}; } };
struct Two { int k; operator I4() const { return I4{k, k, k, k}; } operator float() const { return 9; } ~Two() { calls += 100; } };
static float s(F4 v) { return v[0] + v[1] * 10 + v[2] * 100 + v[3] * 1000; } static float sr(const F4& v) { return s(v); } static float srr(F4&& v) { return s(v); }
static const char* o(F4) { return "F4"; } static const char* o(I4) { return "I4"; } static const char* o(...) { return "..."; }
static F4 ret(const Conv& c) { return c; }
struct Mem { F4 v; int k; Mem(const Conv& c) : v(c), k(1) {} Mem(const Conv& c, int) : v(c), k(2) {} }; struct Agg { int a; F4 v; F4 w; };
static F4 dflt(F4 a = Conv{7}) { return a; }
static F4 glob = Conv{5}; static F4 garr[2] = {Conv{1}, Conv{2}};
template <class T> static float tm(const T& t) { F4 x = t; x = t; return s(x); }
int main() { Conv c{2}; printf("%g %g %g\n", s(c), sr(c), srr(c)); F4 x = c; printf("%g\n", s(x)); x = Conv{3}; printf("%g\n", s(x)); F4 y(c), z = c; printf("%g %g\n", s(y), s(z)); printf("%g\n", s(ret(c)));
  Mem m(c), m2(c, 1); printf("%g %g\n", s(m.v), s(m2.v)); Agg a = {1, c, Conv{4}}; printf("%g %g\n", s(a.v), s(a.w)); printf("%g\n", s(dflt())); printf("%g %g %g\n", s(glob), s(garr[0]), s(garr[1])); printf("%g\n", tm(c));
  printf("%s %s\n", o(c), o(Two{1})); F4 arr[2] = {c, Conv{6}}; printf("%g %g\n", s(arr[0]), s(arr[1])); I4 i = Two{3}; printf("%d %d\n", i[0] + i[3], calls); __m128 q = Two{3}.operator float() * _mm_set1_ps(1); printf("%g\n", s(q));
  auto l = [](const Conv& c) -> F4 { return c; }; printf("%g\n", s(l(c))); const F4& r = c; printf("%g\n", s(r)); F4* p = new F4(c); printf("%g\n", s(*p)); delete p; }

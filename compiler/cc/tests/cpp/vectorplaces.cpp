// vector_size in every place a declaration takes it: a member, a typedef, an
// alias, a parameter, a variable, a template's type.
#include <cstdio>
#include <cstddef>
#include <type_traits>
#include <emmintrin.h>
struct S1 { float v __attribute__((vector_size(16))); int k; };
struct S2 { char c; float __attribute__((vector_size(16))) v; };
using U1 = float __attribute__((vector_size(16)));
using U2 __attribute__((vector_size(16))) = float;
typedef float U3 __attribute__((vector_size(16)));
typedef __attribute__((vector_size(16))) float U4;
typedef float __attribute__((vector_size(16))) U5;
template <int N, class T> struct Vec { typedef T type __attribute__((vector_size(N * sizeof(T)))); };
template <int N, class T> using VecT = typename Vec<N, T>::type;
template <int N, class T> struct Vec2 { T __attribute__((vector_size(N * sizeof(T)))) v; };
int fp(float v __attribute__((vector_size(16)))) { return sizeof v; }
extern float ext __attribute__((vector_size(16)));
float ext __attribute__((vector_size(16))) = {1, 2, 3, 4};
static const U1 glob = {1.5f, 2.5f};
static U1 dyn = glob + ext;
#define P(...) printf("%s %d\n", #__VA_ARGS__, (int)(__VA_ARGS__))
int main() {
  P(sizeof(S1)); P(sizeof(S2)); P(offsetof(S2, v)); P(alignof(S2)); P(sizeof(U1)); P(sizeof(U2)); P(sizeof(U3)); P(sizeof(U4)); P(sizeof(U5));
  P(sizeof(Vec<4, float>::type)); P(sizeof(Vec<8, short>::type)); P(sizeof(VecT<4, int>)); P(sizeof(Vec2<4, int>)); P(fp(glob)); P(sizeof(ext));
  printf("%g %g %g %g\n", dyn[0], dyn[1], dyn[2], dyn[3]);
  P((std::is_same_v<U1, U3>)); P((std::is_same_v<U1, __m128>)); P((std::is_same_v<__m128i, __m128>));
  auto l = [v = dyn, &d = dyn](U1 k) mutable { v += k; d = v; return v[2]; }; printf("%g %g\n", l(ext), dyn[3]);
  float loc __attribute__((vector_size(16))) = {9, 8}; P(sizeof loc); printf("%g\n", loc[1] + loc[3]);
}

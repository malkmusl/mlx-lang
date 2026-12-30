// GCC vector types in C++ (compiler/cc/vector.mlx): what g++'s build prints.
#include <xmmintrin.h>
#include <stdio.h>
using F4 = __m128;
typedef int i4 __attribute__((vector_size(16)));
static float recip(float a) { F4 vA{a, a, a, a}; auto q = F4{255.0f} / vA; return _mm_and_ps((__m128)(vA != F4{0.0f}), q)[0]; }
int main() { i4 x = i4{1, 2, 3, 4} + i4{10}; F4 z = F4(); auto w = i4{}; printf("%g %g %d %d %g %d\n", recip(2), recip(0), x[0], x[1], z[2], w[3]); }

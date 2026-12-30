// GCC vector types in C++ (compiler/cc/vector.mlx): what g++'s build prints.
#include <stdio.h>
#include <stdint.h>
template <int N, typename T> struct VE { typedef T __attribute__((vector_size(N * sizeof(T)))) type; }; template <int N, typename T> using V = typename VE<N, T>::type;
template <typename D, typename S> static D conv(const S& v) { return __builtin_convertvector(v, D); }
int main() {
    V<4, float> f = {1.5f, -2.5f, 3e9f, 255.9f}; V<4, int32_t> i = conv<V<4, int32_t>>(f); V<4, uint16_t> h = {65535, 1, 300, 40000};
    V<4, uint32_t> w = __builtin_convertvector(h, V<4, uint32_t>); V<4, uint8_t> b = __builtin_convertvector(h, V<4, uint8_t>); V<4, float> g = conv<V<4, float>>(w);
    V<2, double> d = __builtin_convertvector((V<2, int32_t>){-7, 9}, V<2, double>); V<4, uint64_t> q = __builtin_convertvector(i, V<4, uint64_t>);
    printf("%d %d %d | %u %u | %d %d %d | %g %g | %g %g | %llx %zu\n", i[0], i[1], i[3], w[0], w[3], b[0], b[2], b[3], g[0], g[3], d[0], d[1], (unsigned long long)q[1], sizeof(q));
}

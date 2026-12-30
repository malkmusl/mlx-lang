// The types of expressions on GCC vectors (decltype), as g++ gives them.
#include <cstdio>
#include <type_traits>
typedef float F4 __attribute__((vector_size(16))); typedef int I4 __attribute__((vector_size(16))); typedef unsigned U4 __attribute__((vector_size(16))); typedef double D2 __attribute__((vector_size(16))); typedef long L2 __attribute__((vector_size(16)));
int main() { F4 fc = {1, 2}; const F4 cc = fc; I4 i = {1}; U4 u = {2}; D2 d = {1}; const F4& r = cc;
#define Q(T, ...) printf("%s %d\n", #__VA_ARGS__, (int)std::is_same_v<T, decltype(__VA_ARGS__)>)
 Q(F4, fc + fc); Q(I4, fc > fc); Q(float&, fc[0]); Q(const float&, cc[0]); Q(F4, fc + 1.0f); Q(F4&, fc += fc); Q(I4, i + i); Q(I4, i > i); Q(I4, u > u); Q(U4, u + u); Q(L2, d > d); Q(F4, -fc); Q(F4, cc + fc); Q(F4, fc++); Q(F4&, ++fc); Q(I4, ~i); Q(I4, i << 2); Q(I4, !i); Q(F4, +cc); Q(F4, r * r); Q(F4, i > i ? fc : fc); Q(F4&, (fc)); Q(const F4, cc); auto a = cc; Q(F4, a); auto b = r + r; Q(F4, b); Q(I4, (I4)fc); Q(F4, F4{1}); Q(F4, F4()); 
 auto& x = fc[1]; x = 7; printf("%g\n", fc[1]); }

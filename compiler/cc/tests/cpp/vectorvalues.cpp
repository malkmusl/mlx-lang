// The values C++ operators on GCC vectors make are prvalues: a deduced result
// (decltype(auto), decltype(a + b), std::plus<>) is the vector, not a
// reference to the operator's temporary; `a += b` is the object a.
#include <cstdio>
#include <functional>
#include <utility>
#include <optional>
#include <vector>
typedef float F4 __attribute__((vector_size(16))); typedef int I4 __attribute__((vector_size(16)));
static float s(const F4& v) { return v[0] + v[1] * 10 + v[2] * 100 + v[3] * 1000; }
__attribute__((noinline)) decltype(auto) add(F4 a, F4 b) { return a + b; }
__attribute__((noinline)) auto add2(const F4& a, const F4& b) -> decltype(a + b) { return a + b; }
template <class T> const char* k(T&&) { return std::is_lvalue_reference_v<T> ? "lvalue" : "rvalue"; }
const char* c(F4&) { return "F4&"; } const char* c(const F4&) { return "const F4&"; } const char* c(F4&&) { return "F4&&"; }
__attribute__((noinline)) int dirty(int n) { volatile float x[64]; for (int i = 0; i < 64; i++) x[i] = n + i; return (int)x[n & 63]; }
int main() { F4 a = {1, 2, 3, 4}, b = {5, 6, 7, 8}; const F4 cc = a;
  auto&& r = add(a, b); dirty(3); printf("%g\n", s(r)); auto&& r2 = add2(a, b); dirty(5); printf("%g\n", s(r2));
  F4 q = std::plus<>{}(a, b); printf("%g\n", s(q)); auto&& q2 = std::multiplies<>{}(a, b); dirty(9); printf("%g\n", s(q2));
  printf("%s %s %s %s %s %s %s\n", k(a + b), k(-a), k(a > b), k(a * 2.0f), k((I4)a), k(a > b ? a : b), k(a)); printf("%s %s %s %s %s %s %s\n", c(a + b), c(-a), c(+a), c(a += b), c(cc), c(F4{1}), c(F4()));
  auto l = [&](auto&& x) -> decltype(auto) { return x * x; }; auto&& lr = l(a); dirty(7); printf("%g\n", s(lr));
  std::optional<F4> o = a + b; printf("%g\n", s(*o)); std::vector<F4> v; for (int i = 0; i < 9; i++) v.push_back(a * (float)i); v.emplace_back(a - b); F4 t = {}; for (auto& x : v) t += x; printf("%g %d\n", s(t), (int)v.size());
  const F4& life = a + b; F4&& life2 = a * b; dirty(11); { F4 z = b - a; dirty((int)z[0]); } printf("%g %g\n", s(life), s(life2));
  std::function<F4(F4, F4)> f = [](F4 x, F4 y) { return x - y; }; printf("%g\n", s(f(a, b))); }

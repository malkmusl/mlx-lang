// GCC vector types in C++, the way Skia's SkVx.h uses them: a vector
// type whose size depends on template parameters, values moved in and
// out by memcpy, operators on them, overloads told apart by the vector
// type, references, lambdas, and unary !.
#include <cstdio>
#include <cstring>
#include <cstdint>
#include <type_traits>
#include <initializer_list>

template <int N, typename T> struct Vec;
template <int N, typename T> struct VExt { typedef T __attribute__((vector_size(N * sizeof(T)))) type; };
template <typename D, typename S> static inline D bit_cast(const S& s) { static_assert(sizeof(D) == sizeof(S), ""); D d; memcpy(&d, &s, sizeof(D)); return d; }

template <int N, typename T> struct Vec {
    T vals[N];
    Vec() = default;
    Vec(T s) { for (int i = 0; i < N; i++) vals[i] = s; }
    Vec(std::initializer_list<T> xs) { T v[N] = {}; int i = 0; for (T x : xs) if (i < N) v[i++] = x; memcpy(vals, v, sizeof(vals)); }
    T operator[](int i) const { return vals[i]; }
    T& operator[](int i) { return vals[i]; }
    static Vec Load(const void* p) { Vec v; memcpy(&v, p, sizeof(Vec)); return v; }
    void store(void* p) const { memcpy(p, this, sizeof(Vec)); }
};
template <int N, typename T> using V = typename VExt<N, T>::type;
template <int N, typename T> static inline V<N, T> to_vext(const Vec<N, T>& v) { return bit_cast<V<N, T>>(v); }
template <int N, typename T> static inline Vec<N, T> to_vec(const V<N, T>& v) { return bit_cast<Vec<N, T>>(v); }
template <typename T> struct Mask { using type = T; };
template <> struct Mask<float> { using type = int32_t; };
template <> struct Mask<double> { using type = int64_t; };
template <typename T> using M = typename Mask<T>::type;

#define OP(op) template <int N, typename T> static inline Vec<N, T> operator op(const Vec<N, T>& x, const Vec<N, T>& y) { return to_vec<N, T>(to_vext(x) op to_vext(y)); }
OP(+) OP(-) OP(*) OP(/) OP(^) OP(&) OP(|)
#undef OP
#define CMP(op) template <int N, typename T> static inline Vec<N, M<T>> operator op(const Vec<N, T>& x, const Vec<N, T>& y) { return bit_cast<Vec<N, M<T>>>(to_vext(x) op to_vext(y)); }
CMP(==) CMP(!=) CMP(<=) CMP(>=) CMP(<) CMP(>)
#undef CMP
template <int N, typename T> static inline Vec<N, T> operator!(const Vec<N, T>& x) { return to_vec<N, T>(!to_vext(x)); }
template <int N, typename T> static inline Vec<N, T> operator-(const Vec<N, T>& x) { return to_vec<N, T>(-to_vext(x)); }
template <int N, typename T> static inline Vec<N, T> operator~(const Vec<N, T>& x) { return to_vec<N, T>(~to_vext(x)); }
template <int N, typename T> static inline Vec<N, T> operator<<(const Vec<N, T>& x, int k) { return to_vec<N, T>(to_vext(x) << k); }
template <int N, typename T> static inline Vec<N, T> operator>>(const Vec<N, T>& x, int k) { return to_vec<N, T>(to_vext(x) >> k); }
template <int N, typename T> static inline Vec<N, T>& operator+=(Vec<N, T>& x, const Vec<N, T>& y) { return x = x + y; }
template <int N, typename T> static inline Vec<N, T> if_then_else(const Vec<N, M<T>>& c, const Vec<N, T>& t, const Vec<N, T>& e) {
    return bit_cast<Vec<N, T>>((c & bit_cast<Vec<N, M<T>>>(t)) | (~c & bit_cast<Vec<N, M<T>>>(e)));
}
template <int N, typename T> static void show(const char* name, const Vec<N, T>& v) {
    printf("%s:", name);
    for (int i = 0; i < N; i++) { if (std::is_floating_point<T>::value) printf(" %g", (double)v[i]); else printf(" %lld", (long long)v[i]); }
    printf("\n");
}

typedef float f4 __attribute__((vector_size(16)));
typedef int i4 __attribute__((vector_size(16)));
typedef unsigned u4 __attribute__((vector_size(16)));
typedef short s8 __attribute__((vector_size(16)));
__attribute__((noinline)) static const char* which(f4) { return "f4"; }
__attribute__((noinline)) static const char* which(i4) { return "i4"; }
__attribute__((noinline)) static const char* which(s8) { return "s8"; }
__attribute__((noinline)) static f4 scale(const f4& v, float k) { return v * k; }
__attribute__((noinline)) static void bump(i4& v) { v += 1; v = v << 1; }
struct Matrix { float m[16]; Matrix concat(const Matrix& b) const; };
__attribute__((noinline)) Matrix Matrix::concat(const Matrix& b) const {
    auto c0 = Vec<4, float>::Load(m + 0), c1 = Vec<4, float>::Load(m + 4), c2 = Vec<4, float>::Load(m + 8), c3 = Vec<4, float>::Load(m + 12);
    auto compute = [&](Vec<4, float> r) { return c0 * Vec<4, float>(r[0]) + (c1 * Vec<4, float>(r[1]) + (c2 * Vec<4, float>(r[2]) + c3 * Vec<4, float>(r[3]))); };
    Matrix out;
    for (int i = 0; i < 4; i++) compute(Vec<4, float>::Load(b.m + 4 * i)).store(out.m + 4 * i);
    return out;
}

int main() {
    static_assert(sizeof(V<4, float>) == 16 && sizeof(V<8, uint16_t>) == 16 && sizeof(V<2, double>) == 16 && sizeof(V<16, uint8_t>) == 16 && sizeof(V<8, float>) == 32 && sizeof(V<4, uint8_t>) == 4, "");
    static_assert(std::is_trivially_copyable<V<4, float>>::value, "");
    static_assert(!std::is_same<V<4, float>, V<4, int>>::value && std::is_same<V<4, float>, f4>::value, "");
    Vec<4, float> a{1, 2, 3, 4}, b{4, 3, 2, 1};
    show("add", a + b); show("mul", a * b); show("div", a / b); show("neg", -a); show("lt", a < b); show("ge", a >= b);
    show("select", if_then_else(a < b, a, b));
    Vec<4, int> i{1, -2, 0, 40}, j{5, 5, 0, -5};
    show("iadd", i + j); show("imul", i * j); show("not", !i); show("inv", ~i); show("shl", i << 3); show("shr", i >> 1); show("ieq", i == j); show("xor", i ^ j);
    Vec<8, uint16_t> w{65535, 2, 3, 4, 5, 6, 7, 40000}, x{2, 2, 2, 2, 2, 2, 2, 2};
    show("wmul", w * x); show("wdiv", w / x); show("wgt", w > x); show("wshr", w >> 4);
    Vec<16, uint8_t> p(200), q(100); p[3] = 7; show("badd", p + q); show("bgt", p > q);
    Vec<2, double> d{1.5, -2.5}, e{0.5, 2.0}; show("dmul", d * e); show("dle", d <= e);
    Vec<8, float> big{1, 2, 3, 4, 5, 6, 7, 8}; big += big; show("f8", big * big);
    Vec<4, uint8_t> small{250, 10, 128, 3}; show("b4", small + small); show("b4 shr", small >> 2);
    Vec<2, float> two{3, 4}; show("f2", two * two - two);
    f4 fv = {1, 2, 3, 4}; i4 iv = {1, 2, 3, 4}; s8 sv = {1, 2, 3, 4, 5, 6, 7, 8};
    printf("%s %s %s\n", which(fv), which(iv), which(sv));
    fv = scale(fv, 2.5f); bump(iv); u4 uv = (u4)iv; uv = uv >> 1;
    printf("%g %g %d %d %u\n", fv[0], fv[3], iv[0], iv[3], uv[2]);
    auto twice = [fv](f4 o) { return fv + o + fv; }; f4 t = twice(fv); printf("%g %g\n", t[1], t[2]);
    Matrix A, B; for (int k = 0; k < 16; k++) { A.m[k] = k * 0.5f + 1; B.m[k] = (k % 5) - 1.5f; }
    Matrix C = A.concat(B); for (int k = 0; k < 16; k++) printf("%g%c", C.m[k], k % 4 == 3 ? '\n' : ' ');
    return 0;
}

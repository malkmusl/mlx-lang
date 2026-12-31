// Every form of an empty asm operand (WebKit, bmalloc and libpas, Google Benchmark's
// DoNotOptimize): struct members, elements and bit-fields with side effects in
// their index, 128-bit, floating and class operands, the object chosen by ?:, in
// templates, lambdas, destructors and constexpr functions; as g++ and clang.
#include <stdio.h>
#include <stdint.h>
#include <string.h>
#include <atomic>
#define NI __attribute__((noinline))
int calls; long mem[8] = {1,2,3,4,5,6,7,8};
NI long *next() { return &mem[calls++ & 7]; }
NI int idx() { return calls++ & 7; }
struct In { long x; int y; float f; unsigned char c; }; struct Out { int pad; In in; In arr[3]; In *p; union { long l; double d; } u; bool flag; enum class K : uint8_t { A = 1, B = 200 } k; __int128 wide; };
template<typename T> NI T opq(T v) { asm volatile("" : "+r"(v) ::); return v; }
template<typename T> NI T opqm(T v) { asm volatile("" : "+m"(v) : : "memory"); return v; }
template<typename T> NI T opqg(T v) { asm volatile("" : "+g"(v) : : "memory"); return v; }
template<typename T> NI T opqrm(T v) { asm volatile("" : "+rm"(v)); return v; }
template<typename T> NI void dno(T const &v) { asm volatile("" : : "r,m"(v) : "memory"); }
template<typename T> NI void dnom(T &v) { asm volatile("" : "+m,r"(v) : : "memory"); }
template<typename T> inline T Opaque(T value) { asm volatile("" : "+r"(value) ::); return value; }
struct V { double a, b; };
struct Big { long q[6]; };
enum Plain { P1 = -5, P2 = 7 };
NI void one(Out *o) {
    asm volatile("" : "+r"(o->in.x), "+r"(o->in.y), "+x"(o->in.f), "+q"(o->in.c));
    asm volatile("" : "+r"(o->arr[idx()].y) : : "memory");
    asm volatile("" : "+r"(o->p->x), "=r"(o->p->y) : "1"(idx() + 100) : "memory");
    asm volatile("" : "+r"(o->u.l) : : "memory"); asm volatile("" : "+x"(o->u.d));
    asm volatile("" : "+r"(o->flag), "+r"(o->k));
    asm volatile("" : "+m"(o->wide) : : "memory");
    asm volatile("" : "+r"((*next())));
    asm volatile("" : "=&r"(*next()) : "0"(*next()), "r"(next()) : "memory", "cc");
    auto &ref = o->arr[2]; asm("" : "+r"(ref.x)); asm("" : "+m"(ref) : : );
}
NI int wides(__int128 w) {
    asm volatile("" : "+m"(w) : : "memory"); unsigned __int128 u = w; asm volatile("" : : "m"(u)); asm volatile("" : : "g"(w) : "memory");
    asm volatile("" : "+r"(w)); return (int)(w >> 64) + (int)u;
}
NI long volat() { static volatile int vi = 5; asm volatile("" : : "r"(vi)); volatile long vl = 9; asm volatile("" : "+r"(vl)); asm volatile("" : "+m"(vl)); return vi + vl; }
NI long swaps(long a, long b) { asm("" : "=r"(a), "=r"(b) : "0"(b), "1"(a)); return a * 10 + b; }
NI long swaps2(long a, long b) { asm("xchgq %0, %1" : "+r"(a), "+r"(b)); asm("" : "+r"(a), "+r"(b)); return a * 10 + b; }
NI long tern(bool c, long a, long b) { asm volatile("" : "+r"(c ? a : b)); long x, y; asm volatile("" : "=r"(x), "=r"(y) : "0"(a++), "1"(b--)); return x + 10 * y + 100 * a + 1000 * b; }
NI long commas(long a) { long z; asm volatile("" : "+r"((calls++, a))); asm volatile("" : "=r"(z) : "0"((calls++, a + 1))); return z; }
NI long arrays() { long a[4] = {1, 2, 3, 4}; asm volatile("" : : "r"(a) : "memory"); char s[] = "abc"; asm volatile("" : : "g"(&s[1]), "m"(*(const char (*)[4])s) : "memory"); asm volatile("" : : "r"("lit"), "r"(volat), "i"(4), "n"(sizeof a), "ri"(7)); asm volatile("" : "=m"(*(long (*)[4])a)); return a[2] + s[1]; }
template<int N> struct Rec { static inline long go(long *p) { long a = *p; asm volatile("" ::: "memory"); return a * 3 + *p + Rec<N - 1>::go(p + 1); } };
template<> struct Rec<0> { static long go(long *) { return 0; } };
NI long lambdas(long v) {
    auto l = [v](auto x) mutable { asm volatile("" : "+r"(v), "+r"(x)); return [=]() mutable { asm volatile("" : "+r"(v) : "r"(x) : "memory"); return v * x; }; };
    auto k = [&](auto x) { asm volatile("" : : "g"(x) : "memory"); v += x; }; auto m = [&](auto... xs) { (k(xs), ...); return v; };
    return l(3)() + l((short)4)() + m(1, 2l, 'c', true);
}
struct RAII { long *p; ~RAII() { asm volatile("" : : "r"(*p) : "memory"); (*p)++; } };
NI long raii(long *q, int n) { long s = 0; for (int i = 0; i < n; i++) { RAII r{q}; if (*q == 3) { s += 100; continue; } if (*q == 5) break; s += *q; } return s; }
constexpr int ce(int x) { if (!__builtin_is_constant_evaluated()) asm volatile("" : "+r"(x)); return x * 2; }
static_assert(ce(4) == 8);
static long gg = ce(5) + Opaque(3) + [] { long z = 4; asm("" : "+r"(z)); return z; }();
long bits() { struct { unsigned a : 3, b : 9; } s = {5, 300}; unsigned t = s.b; asm volatile("" : "+r"(t)); s.b = t + 1; asm volatile("" : : "r"(s.a), "r"(s.b)); asm volatile("" : "+m"(s)); return s.a * 1000 + s.b; }
template<typename F> NI void inl(F f) { f(); }
NI float floats(float f, double d, long double l) { asm volatile("" : "+x"(f), "+x"(d)); asm volatile("" : "+m"(l)); asm volatile("" : "+r"(f)); asm volatile("" : : "x"(d), "m"(f), "rm"(l)); asm volatile("" : "=x"(d) : "0"(d * 2)); return f + d + (float)l; }
NI V structs(V v, Big b) { asm volatile("" : "+m"(v), "+m"(b)); asm volatile("" : : "g"(v), "rm"(b) : "memory"); v.a += b.q[5]; asm volatile("" : "+x"(v.b)); return v; }
int8_t neg8(int x) { int8_t c = (int8_t)x; asm("" : "+r"(c)); return c; }
int main() {
    Out o; memset(&o, 0, sizeof o); o.in = {1, 2, 3, 4}; o.p = &o.arr[1]; o.u.d = 1.5; o.flag = true; o.k = Out::K::B; o.wide = ((__int128)5 << 64) + 6;
    one(&o); printf("%ld %d %g %d %d %ld %d %g %d %d %d %d\n", o.in.x, o.in.y, o.in.f, o.in.c, o.arr[0].y, o.arr[1].x, o.arr[1].y, o.u.d, o.flag, (int)o.k, (int)(o.wide >> 64), (int)o.wide); 
    printf("%d:", calls); for (long m : mem) printf(" %ld", m); puts("");
    printf("%d %ld %ld %ld %ld %ld %ld\n", wides(((__int128)5 << 64) + 6), volat(), swaps(1, 2), swaps2(1, 2), tern(true, 3, 4), tern(false, 3, 4), commas(5));
    printf("%d %ld %ld %ld %ld\n", calls, arrays(), Rec<6>::go(mem), lambdas(5), gg);
    long q = 0; printf("%ld ", raii(&q, 9)); printf("%ld\n", q);
    printf("%ld %g %d\n", bits(), floats(1, 2, 3), neg8(200));
    V v = structs({1, 2}, {{0, 0, 0, 0, 0, 7}}); printf("%g %g\n", v.a, v.b);
    printf("%d %d %d %g %g %d %d %d %d\n", opq((signed char)-3), opq((unsigned short)65535), opq(true), opqm(2.5), opqm(2.5f), opq(P1), (int)opq(Out::K::B), opqg((short)-9), opqrm((unsigned char)250));
    printf("%s %d %llu\n", opq("str"), opq(nullptr) == nullptr, opq(~0ull)); Big b = opqm(Big{{1, 2, 3, 4, 5, 6}}); printf("%ld\n", b.q[3]);
    int n = 3; dno(n); dno(2.5); dno("x"); dno(b); dno(v); dnom(n); dnom(b); inl([&] { asm volatile("" : "+r"(n) : : "memory"); n++; }); printf("%d\n", n);
    int *pp = &n; asm volatile("" : "+r"(*pp++)); printf("%ld\n", (long)(pp - &n)); void (*fp)(Out *) = one; asm("" : "+r"(fp)); printf("%d\n", fp == one);
}

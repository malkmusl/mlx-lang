// A switch whose cases past N are __builtin_unreachable() (mpark::variant's
// switch_at): no test for them; and __builtin_unreachable() still works as
// an expression and in a constexpr function.
#include <stdio.h>
template <int N> __attribute__((noinline)) int at(unsigned long i) {
#define C(I) case I: if constexpr (I < N) return I * 10 + 1; else __builtin_unreachable();
    switch (i) { C(0) C(1) C(2) C(3) C(4) C(5) C(6) C(7) C(8) C(9) C(10) C(11) C(12) C(13) C(14) C(15)
    default: __builtin_unreachable(); }
#undef C
    return -1;
}
constexpr int half(int x) { if (x % 2) __builtin_unreachable(); return x / 2; }
static_assert(half(8) == 4);
__attribute__((noinline)) int pick(int x) { return x > 0 ? x : (__builtin_unreachable(), 0); }
__attribute__((noinline)) int fall(int v) {
    int r = 0;
    switch (v) { case 1: r += 1; case 2: r += 2; break; case 3: __builtin_unreachable(); case 4: r += 4; break; case 5: case 6: case 7: case 8: case 9: r = 9; }
    return r;
}
int main() {
    int s = 0;
    for (unsigned long i = 0; i < 3; i++) s = s * 100 + at<3>(i);
    printf("%d %d %d %d\n", s, at<1>(0), at<16>(15), half(10));
    printf("%d %d %d %d %d\n", pick(5), fall(1), fall(2), fall(4), fall(7));
    return 0;
}

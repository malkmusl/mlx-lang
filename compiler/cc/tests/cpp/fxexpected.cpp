// What the program expects of a condition ([[likely]] and [[unlikely]]
// on the statements of an if and a while, __builtin_expect): the fast
// back end's inliner leaves a body that is larger than its call out of
// the way that is not expected (tools/check_fx.sh reads its decisions:
// rare<N> stays a call, often<N> goes in), and the values are the same.
extern "C" int printf(const char *, ...);

struct State { int v; int m; };
int log[4];
template<int N> inline int middle(State *s, int x) {
    int r = s->v;
    r = r * 3 + x; r ^= r >> 3; s->m = r;
    if (r > N) log[r & 3] += r;
    r += s->v * 7; s->v = r & 0xFFFF;
    return r + 9;
}
template<int N> inline int rare(State *s, int x) { int first = middle<N>(s, x); return first ^ middle<N>(s, x + 1); }
template<int N> inline int often(State *s, int x) { int first = middle<N>(s, x); return first ^ middle<N>(s, x + 2); }

__attribute__((noinline)) int sites(State *s, int x, bool (*ask)(int)) {
    int r = 0;
    if (x > 3) [[unlikely]] { r += rare<1>(s, x); }
    if (x > 4) [[unlikely]] r += rare<2>(s, x); else r += often<1>(s, x);
    if (x < 5) [[likely]] { r += often<2>(s, x); } else r += rare<3>(s, x);
    if (x < 6) r += often<3>(s, x); else [[unlikely]] { r += rare<4>(s, x); }
    if (__builtin_expect(x > 5, 0)) r += rare<5>(s, x);
    if (__builtin_expect(!!(x & 4), false)) r += rare<6>(s, x);
    if (!__builtin_expect(x < 7, 1)) r += rare<7>(s, x); else r += often<4>(s, x);
    if (x > 6 || r == 1234567) [[unlikely]] r += rare<8>(s, x);
    if (__builtin_expect(x > 2, 1) && __builtin_expect(r != 77, 1)) r += often<5>(s, x); else r += rare<9>(s, x);
    if (int y = x & 8) [[unlikely]] r += rare<10>(s, y);
    if (int y = x + 1; y > 9) [[unlikely]] r += rare<11>(s, y);
    // (Behind an unlikely way everything is.)
    if (ask(x)) [[unlikely]] {
        if (x > 1) r += rare<12>(s, x);
        for (int i = 0; i < x; ++i) r ^= i;
    }
    // (Nothing said: an equality is seldom; or said of the other
    // side, or of a value.)
    if (x == 2) r += often<6>(s, x);
    if (x != 9) [[likely]] r += often<7>(s, x);
    r += (int)__builtin_expect(x, 3) * 5;
    int turns = 0;
    while (turns < x) [[likely]] { ++turns; r += often<8>(s, turns); }
    return r;
}

static bool odd(int x) { return x & 1; }

int main() {
    State s { 5, 0 };
    unsigned sum = 0;
    for (int x = 0; x < 12; ++x) sum = sum * 31 + (unsigned)sites(&s, x, odd);
    printf("%u %d %d %d %d\n", sum, log[0], log[1], log[2], log[3]);
}

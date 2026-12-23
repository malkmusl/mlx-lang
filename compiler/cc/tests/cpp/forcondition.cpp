// `for (init; T x = e; inc)`: x is destroyed after inc, which may use it
// ([stmt.for]/1), on continue too; it was destroyed before. What is
// expected is clang++'s answer: g++ 13 destroys x first.
#include <cstdio>
struct T {
    int v;
    T(int v) : v(v) { printf("T%d ", v); }
    T(const T& o) : v(o.v) { printf("C%d ", v); }
    ~T() {
        printf("~T%d ", v);
        v = -1;
    }
    explicit operator bool() const { return v < 3; }
};
struct P {
    T t;
    bool ok;
    explicit operator bool() const { return ok; }
};
int run(int skip, int stop) {
    int sum = 0;
    T outer(9);
    for (int i = 0; T x = T(i); printf("inc%d ", x.v), T(50 + x.v), ++i) {
        T y(20 + i);
        if (i == skip) continue;
        if (i == stop) break;
        sum += x.v;
        for (int j = 0; const T& z = T(j); j += z.v + 1) {
            if (j == 1) continue;
            T w(30 + j);
            if (j == skip) break;
        }
    }
    return sum;
}
int leave(int k) {
    for (int i = 0; T x = T(i); i += x.v + 1) {
        if (i == k) return x.v;
        if (i == k + 1) goto out;
    }
out:
    return 7;
}
constexpr int sum(int n) {
    struct Q {
        int* left;
        int v;
        constexpr Q(int* l, int v) : left(l), v(v) { ++*l; }
        constexpr ~Q() {
            --*left;
            v = 100;
        }
        constexpr explicit operator bool() const { return v > 0; }
    };
    int alive = 0, s = 0;
    for (int i = n; Q q = Q(&alive, i); i -= q.v > 50 ? 100 : alive) {
        if (i == 3) continue;
        if (i == 1) break;
        s += q.v * 10 + alive;
    }
    return s * 10 + alive;
}
static_assert(sum(5) == (50 + 1 + 40 + 1 + 20 + 1) * 10);
int noinc() {
    int i = 0;
    for (; T x = T(i);) {
        ++i;
        if (i == 2) continue;
        printf("b%d ", x.v);
    }
    return i;
}
int main() {
    for (int a = 0; a < 4; a++)
        for (int b = 0; b < 4; b++) printf("= %d\n", run(a, b));
    for (int k = -1; k < 4; k++) printf("= %d\n", leave(k));
    printf("= %d %d\n", noinc(), sum(6));
}

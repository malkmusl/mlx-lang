// A jump out of a statement expression among the arguments of a call: the
// arguments already made (which the callee would have destroyed) end there,
// each object once and at its own place. (The order of the arguments is
// open, so only the balance is told.)
#include <cstdio>
static int live, made;
static bool wrong;
struct T {
    T* self = this;
    int v;
    T(int v) : v(v) {
        ++live;
        ++made;
    }
    T(const T& o) : v(o.v + 100) {
        ++live;
        ++made;
    }
    ~T() {
        if (self != this) wrong = true;
        self = nullptr;
        --live;
    }
};
int f(T t, int k) { return t.v + k; }
int g(int k, T t) { return t.v + k; }
int h(int a, T t, T u) { return a + t.v + u.v; }
T make(int k) { return T(k); }
int u(int k) {
    return f(T(1), ({
        if (k) return 5;
        3;
    }));
}
int w(int k) {
    return g(({
        if (k) return 5;
        3;
    }),
        T(1));
}
int c(int k) {
    T t(1);
    return g(({
        if (k) return 5;
        3;
    }),
        t);
}
int m(int k) {
    return g(({
        if (k) return 5;
        3;
    }),
        make(4));
}
int q(int k, int z) {
    T t(1);
    return g(({
        if (k) return 5;
        3;
    }),
        z ? t : make(4));
}
int q2(int k, int z) {
    T t(1);
    return g(({
        if (k) return 5;
        3;
    }),
        z & 1       ? (z & 2 ? T(7) : t)
            : z & 2 ? make(4)
                    : t);
}
int n(int k) {
    T t(1);
    int r = h(({
        if (k) return 5;
        3;
    }),
        t, make(4));
    return r
        + g(({
              if (r > 1) goto out;
              3;
          }),
            t);
out:
    return r + 9;
}
int n2(int k) {
    T t(1);
    return h(g(({
        if (k) return 5;
        3;
    }),
                 4),
        t, 5);
}
#define TELL(e)                                                                                    \
    do {                                                                                           \
        int r = e;                                                                                 \
        printf(#e " = %d live %d%s\n", r, live, wrong ? " wrong" : "");                            \
    } while (0)
int main() {
    for (int k = 0; k < 2; k++) {
        TELL(u(k));
        TELL(w(k));
        TELL(c(k));
        TELL(m(k));
        for (int z = 0; z < 4; z++) {
            TELL(q(k, z));
            TELL(q2(k, z));
        }
        TELL(n(k));
        TELL(n2(k));
    }
    printf("%s\n", made > 20 ? "made" : "none");
}

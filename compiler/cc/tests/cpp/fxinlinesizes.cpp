// How large a body a call takes in the fast back end (MLX_FX=2,
// tools/check_fx.sh reads the sites of `sites`): more in a loop, more of
// a function that says `inline` than of a template's instance that does
// not, less where the function has a copy of the body already, less on a
// way seldom come to. What the program prints is the same with every
// size.
extern "C" int printf(const char *, ...);

// A step is five operations.
#define STEP(x, k) x = (x ^ (x >> 3)) * (k) + n;
#define STEPS4(x, k) STEP(x, k) STEP(x, k + 2) STEP(x, k + 4) STEP(x, k + 6)

struct Log {
    unsigned entries[8];
    unsigned count;
};
static Log log;

// (A call in it: a leaf gets more.)
__attribute__((noinline)) void note(unsigned x) { log.entries[log.count++ & 7] += x; }

// Some 30: anywhere, but once.
inline unsigned declared(unsigned x, unsigned n) {
    STEPS4(x, 3) STEP(x, 13)
    note(x);
    return x;
}
template<int K> unsigned instance(unsigned x, unsigned n) {
    STEPS4(x, 3 + K) STEP(x, 13 + K)
    note(x);
    return x;
}
template<int K> inline unsigned declaredInstance(unsigned x, unsigned n) {
    STEPS4(x, 3 + K) STEP(x, 13 + K)
    note(x);
    return x;
}
template<class T> struct Holder {
    T value;
    unsigned inClass(unsigned x, unsigned n) {
        STEPS4(x, 5) STEP(x, 15)
        note(x + value);
        return x;
    }
    unsigned outside(unsigned x, unsigned n);
    template<class U> unsigned memberInClass(unsigned x, U n) {
        STEPS4(x, 7) STEP(x, 17)
        note(x + value);
        return x;
    }
};
template<class T> unsigned Holder<T>::outside(unsigned x, unsigned n) {
    STEPS4(x, 9) STEP(x, 19)
    note(x + value);
    return x;
}

// Some 90: in a loop only.
inline unsigned large(unsigned x, unsigned n) {
    STEPS4(x, 3) STEPS4(x, 13) STEPS4(x, 23) STEPS4(x, 33)
    note(x);
    return x;
}
// Some 50, and calls itself: more in a loop only where that is in another.
inline unsigned nested(unsigned x, unsigned n) {
    STEPS4(x, 43) STEPS4(x, 53)
    if (n & 3) x += nested(x >> 1, n - 1);
    return x;
}
// Some 14.
inline unsigned small(unsigned x, unsigned n) {
    STEP(x, 21) STEP(x, 23)
    note(x);
    return x;
}

// Some 30, called by a function that is put wherever it is called: a call
// there, a site like any other where that function goes.
inline unsigned middle(unsigned x, unsigned n) {
    STEPS4(x, 27) STEP(x, 37)
    note(x);
    return x;
}
__attribute__((always_inline)) inline unsigned carrier(unsigned x, unsigned n) { return middle(x ^ 1, n) + n; }
__attribute__((noinline)) unsigned carried(unsigned x, unsigned n) {
    x = carrier(x, n);
    if (x & 1) {
        if (x & 2) {
            if (x & 4) x = carrier(x, n + 1);
        }
    }
    return x;
}

__attribute__((noinline)) unsigned sites(unsigned x, unsigned n, Holder<unsigned> *h) {
    x = declared(x, n);
    x = declared(x, n + 1);
    x = instance<1>(x, n);
    x = declaredInstance<1>(x, n);
    x = h->inClass(x, n);
    x = h->outside(x, n);
    x = h->memberInClass<unsigned>(x, n);
    x = large(x, n);
    for (unsigned i = 0; i < n; ++i) {
        x += large(x + i, n) ^ nested(x, i);
        for (unsigned k = 0; k < (i & 3); ++k) x ^= nested(x, k);
    }
    x = small(x, n);
    x = small(x, n);
    if (x & 1) {
        if (x & 2) {
            if (x & 4) x = declaredInstance<2>(x, n);
        }
    }
    return x;
}

int main() {
    Holder<unsigned> h = { 7 };
    unsigned sum = 0;
    for (unsigned i = 0; i < 40; ++i) {
        sum = sum * 31 + sites(i * 2654435761u, i & 7, &h);
        sum ^= carried(i * 40503u, i & 3);
    }
    printf("%u\n", sum);
    for (unsigned i = 0; i < 8; ++i) printf("%u%c", log.entries[i], i == 7 ? '\n' : ' ');
    return 0;
}

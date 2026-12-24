// thread_local objects are made by each thread that uses them (at its first
// use of one of their file's) and destroyed as it ends, the last made
// first: at namespace scope, in classes, in blocks and in templates,
// scalars with a run-time initializer and references too. Other threads
// read zero bytes, and no destructor ran.
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <pthread.h>
static int serial;
struct T {
    int v;
    T(int v = 7) : v(v) { printf("T%d ", v); }
    T(T&& o) : v(o.v) {
        o.v = -1;
        printf("M%d ", v);
    }
    ~T() { printf("~T%d ", v); }
};
int next() { return ++serial; }
// namespace scope: dynamic scalar, class, array, const-made with a destructor, reference
thread_local int a = next();
static thread_local T b(a * 10);
thread_local T c[2] = { T(1), T(2) };
struct K {
    int v;
    constexpr K(int v) : v(v) { }
    ~K() { printf("~K%d ", v); }
};
thread_local K k(5);
thread_local const T& bound = T(66);
thread_local int plain = 3;
thread_local int zero;
namespace n {
thread_local T in(next() + 100);
extern thread_local int later;
int readLater() { return later; }
thread_local int later = next() * 1000;
}
// (Those of templates and the inline ones have no order: they only count.)
struct Quiet {
    int v;
    Quiet(int v) : v(v) { ++made; }
    ~Quiet() { --made; }
    static int made;
};
int Quiet::made;
struct S {
    static thread_local T m;
    static inline thread_local std::unique_ptr<Quiet> p;
    static thread_local int count;
};
thread_local T S::m { 8 };
thread_local int S::count = 4;
template <class X> struct P {
    static thread_local X x;
};
template <class X> thread_local X P<X>::x { 9 };
template <class X> thread_local X var = X(12);
struct Local {
    ~Local() { printf("~Local(b%d) ", b.v); }
};
template <class X> int inTemplate() {
    static thread_local X t(next());
    return t.v;
}
inline int inInline() {
    thread_local T t(next());
    return t.v;
}
thread_local __int128 wide = (__int128)next() << 64;
struct Agg {
    T x, y;
    const T& r;
};
int blocks() {
    thread_local T arr[2] = { T(21), 22 };
    static thread_local K q(23);
    thread_local Agg g { T(24), 25, T(26) };
    thread_local auto up = std::make_unique<T>(27);
    static thread_local const T& ref = T(28);
    thread_local auto lam = [t = std::make_unique<T>(29)] { return t->v; };
    thread_local int n = 0;
    return arr[0].v + arr[1].v + q.v + g.x.v + g.y.v + g.r.v + up->v + ref.v + lam() + ++n;
}
void* run(void* which) {
    long w = (long)which;
    printf("run%ld: ", w);
    if (w == 0) {
        printf("plain %d %d %d ", plain, zero, S::count);
        plain++;
        return 0;
    }
    if (w == 1) { printf("[k %d] ", k.v); }
    if (w == 2) {
        static thread_local Local l;
        printf("[a %d] ", a);
        printf("[b %d] ", b.v);
    }
    if (w == 3) {
        printf("[in %d] [p %d] ", n::in.v, P<Quiet>::x.v);
        printf("[var %d] ", var<Quiet>.v);
        S::p.reset(new Quiet(30));
        printf("[made %d] ", Quiet::made > 2);
    }
    if (w == 4) {
        printf("[later %d] [m %d] [bound %d] ", n::readLater() != 0, S::m.v, bound.v);
        T* q = &c[1];
        q->v = 77;
        printf("[wide %d] ", (long)(wide >> 64) != 0);
    }
    if (w == 5) {
        printf("[%d] ", inTemplate<T>());
        printf("[%d] ", inInline());
        printf("[%d] ", inTemplate<T>());
    }
    if (w == 6) {
        printf("[%d] ", blocks());
        printf("[%d] ", blocks());
    }
    if (w == 7) {
        printf("[%d] ", (int)sizeof(b));
        decltype(a) z = 1;
        printf("[%d] ", z);
    }
    return 0;
}
int main() {
    for (long w = 0; w < 8; w++)
        for (int i = 0; i < 2; i++) {
            pthread_t t;
            pthread_create(&t, 0, run, (void*)w);
            pthread_join(t, 0);
            printf("joined%d\n", Quiet::made);
        }
    for (long w = 0; w < 7; w++) {
        run((void*)w);
        printf("\n");
    }
    fflush(stdout);
    _Exit(0);
}

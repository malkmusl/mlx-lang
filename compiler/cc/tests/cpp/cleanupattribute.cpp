// __attribute__((cleanup(f))): f gets the variable's address when its scope
// is left, before the variable's own destructor, whatever leaves it. It was
// ignored without a word.
#include <cstdio>
struct T {
    int v;
    T(int v) : v(v) { printf("T%d ", v); }
    T(const T& o) : v(o.v) { printf("C%d ", v); }
    T(T&& o) : v(o.v) {
        printf("M%d ", v);
        o.v += 100;
    }
    ~T() { printf("~T%d ", v); }
};
void end(int* p) { printf("~%d ", *p); }
void endT(T* t) { printf("end%d ", t->v); }
void any(void* x) { printf("any%g ", *(double*)x); }
T made(int k) {
    __attribute__((cleanup(endT))) T t(k);
    return T(t.v + 1);
}
int run(int k) {
    T a(1);
    __attribute__((cleanup(end))) int i = 5;
    T b(2);
    T c __attribute__((cleanup(endT))) = 3;
    __attribute__((cleanup(any))) double d = 1;
    if (k) return i;
    T e(4);
    return 0;
}
struct D {
    ~D() {
        __attribute__((cleanup(end))) int z = 6;
        if (on) return;
        printf("D ");
    }
    bool on;
};
template <class X> int inside(X x) {
    __attribute__((cleanup(any))) double w = 2;
    X y = x;
    auto f = [&] {
        __attribute__((cleanup(end))) int l = 11;
        return y;
    };
    f();
    return 1;
}
int main() {
    for (int k = 0; k < 2; k++) {
        made(k);
        printf("\n");
        run(k);
        printf("\n");
        { D d { k == 1 }; }
        printf("\n");
    }
    inside(7);
    inside(T(8));
    printf("\n");
}

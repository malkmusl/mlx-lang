// A thread_local with a constant initializer: each thread's own bytes, with
// addresses of objects, functions and strings in them, and of a class with
// a virtual function.
#include <cstdio>
#include <cstdlib>
#include <pthread.h>
int g = 5;
int f() { return g; }
thread_local int* p = &g;
thread_local int (*q)() = f;
thread_local const char* s = "text";
static thread_local const char* names[] = { "a", "b" };
struct A {
    int* p;
    const char* s;
};
thread_local A a = { &g, "in" };
__thread int plain = 6;
struct V {
    virtual int v() { return 9; }
    int w = 1;
};
thread_local V v;
int* block() {
    static thread_local int* b = &g;
    thread_local V w;
    return w.v() == 9 ? b : 0;
}
void* run(void*) {
    printf("%d %d %s %s %s %d %s %d %d %d\n", *p, q(), s, names[0], names[1], *a.p, a.s, plain++,
        static_cast<V&>(v).v(), *block());
    return 0;
}
int main() {
    pthread_t t;
    for (int i = 0; i < 2; i++) {
        pthread_create(&t, 0, run, 0);
        pthread_join(t, 0);
    }
    run(0);
    run(0);
    fflush(stdout);
    _Exit(0);
}

#include "shared.h"

static void* first(void*) {
    printf("[%d]", shared.v);
    printf("[%d]", S<T>::m.v);
    printf("[%d %d %d]", dynamic, object.v, bound.v);
    printf("[%d %d]", C::number, C::member.v);
    printf("[%d %d %d]\n", plain, named, numbers[1]);
    other();
    printf("[%d]", local()->v);
    printf("[%d]\n", object.v);
    return nullptr;
}
static void* second(void*) {
    int n = C::number;
    printf("[%d] made %d\n", n, live > 1);
    return nullptr;
}
static int same(T* of) { return of == &shared; }
static void* third(void* mains) {
    printf("own %d %d\n", same((T*)mains), shared.v++);
    return nullptr;
}
int main() {
    pthread_t t;
    void* (*runs[])(void*) = { first, second, third, third };
    int before = live;
    for (auto run : runs) {
        pthread_create(&t, nullptr, run, nullptr);
        pthread_join(t, nullptr);
        printf("left %d\n", live - before);
    }
    first(nullptr);
    pthread_create(&t, nullptr, third, &shared);
    pthread_join(t, nullptr);
    printf("%d %d %d\n", (void*)&variable<T> == variableOfB(), (void*)&threaded<T> == threadedOfB(),
        (void*)&zero<T> == zeroOfB());
    fflush(stdout);
    _Exit(0);
}

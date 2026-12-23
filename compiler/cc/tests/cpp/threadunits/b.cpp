#include "shared.h"

thread_local int plain = 42;
thread_local int dynamic = by(3);
thread_local T object(dynamic + 10);
thread_local const T& bound = T(77);
thread_local int named = by(1000);
thread_local int C::number = by(2000);
thread_local T C::member(5);
thread_local int numbers[] = { 1, 2, 3 };

void other() {
    printf("{%d}", shared.v);
    printf("{%d}", S<T>::m.v);
    printf("{%d}", local()->v);
    printf("{%d %d %d}\n", dynamic, object.v, numbers[2]);
    object.v++;
}
void* variableOfB() { return &variable<T>; }
void* threadedOfB() { return &threaded<T>; }
void* zeroOfB() { return &zero<T>; }

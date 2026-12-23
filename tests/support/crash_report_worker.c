/* tools/check_brix_crash.sh: a C program on mlxlibc whose thread runs its
   stack out, which leaves the stack pointer in the guard below it: the
   report must not read there. */
#include <pthread.h>

static long deeper(long depth) {
    volatile long padding[64];
    padding[depth % 64] = depth;
    return deeper(depth + 1) + padding[depth % 64];
}

static void *worker(void *argument) { return (void *)deeper((long)argument); }

int main(void) {
    pthread_t thread;
    if (pthread_create(&thread, 0, worker, 0) != 0) return 3;
    pthread_join(thread, 0);
    return 4;
}

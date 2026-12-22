// pthread_rwlock_t: a reader that finds the lock taken by a writer and
// waits is woken by the writer's unlock, however the unlock falls
// between its look at the lock and its sleep (a lost wake left it asleep
// on a free lock).
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <time.h>

static pthread_rwlock_t lock = PTHREAD_RWLOCK_INITIALIZER;
static volatile int go, done, stop;

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec + t.tv_nsec / 1e9;
}

static void *reader(void *unused) {
    (void)unused;
    for (;;) {
        while (!__atomic_load_n(&go, __ATOMIC_ACQUIRE))
            if (__atomic_load_n(&stop, __ATOMIC_ACQUIRE)) return 0;
        __atomic_store_n(&go, 0, __ATOMIC_RELAXED);
        pthread_rwlock_rdlock(&lock);
        pthread_rwlock_unlock(&lock);
        __atomic_store_n(&done, 1, __ATOMIC_RELEASE);
    }
}

// The writer holds the lock, the reader comes to it, the writer lets go
// after a few moments of its own: for two seconds, or until a reader is
// left asleep for a second with the lock free.
static int lostWake(void) {
    pthread_t thread;
    pthread_create(&thread, 0, reader, 0);
    unsigned seed = 1;
    double start = now();
    int lost = 0;
    while (now() - start < 2.0) {
        pthread_rwlock_wrlock(&lock);
        done = 0;
        __atomic_store_n(&go, 1, __ATOMIC_RELEASE);
        seed = seed * 1103515245 + 12345;
        int spin = (seed >> 16) % 3000;
        for (volatile int s = 0; s < spin; s++) {}
        pthread_rwlock_unlock(&lock);
        double waiting = now();
        while (!__atomic_load_n(&done, __ATOMIC_ACQUIRE)) {
            if (now() - waiting > 1.0) { lost = 1; break; }
        }
        if (lost) break;
    }
    __atomic_store_n(&stop, 1, __ATOMIC_RELEASE);
    if (!lost) pthread_join(thread, 0);
    return lost;
}

int main(void) {
    setvbuf(stdout, 0, _IONBF, 0);
    printf("lost wake: %s\n", lostWake() ? "a reader slept on a free lock" : "none");
    return 0;
}

// pthread_rwlock_t: a reader that finds the lock taken by a writer and
// waits is woken by the writer's unlock, however the unlock falls
// between its look at the lock and its sleep (a lost wake left it asleep
// on a free lock); the timed locks give up at their deadline with
// ETIMEDOUT (and EINVAL for a deadline with a bad tv_nsec) instead of
// waiting for the lock.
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

static volatile int held, release;

static void *holder(void *unused) {
    (void)unused;
    pthread_rwlock_wrlock(&lock);
    __atomic_store_n(&held, 1, __ATOMIC_RELEASE);
    while (!__atomic_load_n(&release, __ATOMIC_ACQUIRE)) {
        struct timespec pause = {0, 1000000};
        nanosleep(&pause, 0);
    }
    pthread_rwlock_unlock(&lock);
    return 0;
}

static struct timespec in(long milliseconds) {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    t.tv_nsec += milliseconds * 1000000;
    while (t.tv_nsec >= 1000000000) { t.tv_sec++; t.tv_nsec -= 1000000000; }
    while (t.tv_nsec < 0) { t.tv_sec--; t.tv_nsec += 1000000000; }
    return t;
}

static const char *name(int status) {
    return status == 0 ? "0" : status == ETIMEDOUT ? "ETIMEDOUT" : status == EINVAL ? "EINVAL" : "other";
}

int main(void) {
    setvbuf(stdout, 0, _IONBF, 0);
    printf("lost wake: %s\n", lostWake() ? "a reader slept on a free lock" : "none");

    pthread_t thread;
    pthread_create(&thread, 0, holder, 0);
    while (!__atomic_load_n(&held, __ATOMIC_ACQUIRE)) {}
    struct timespec deadline = in(200);
    double before = now();
    int status = pthread_rwlock_timedrdlock(&lock, &deadline);
    double took = now() - before;
    printf("timedrdlock on a held lock: %s, %s\n", name(status), took >= 0.15 && took < 1.5 ? "at the deadline" : "not at the deadline");
    deadline = in(100);
    before = now();
    status = pthread_rwlock_timedwrlock(&lock, &deadline);
    took = now() - before;
    printf("timedwrlock on a held lock: %s, %s\n", name(status), took >= 0.05 && took < 1.5 ? "at the deadline" : "not at the deadline");
    deadline = in(-1000);
    printf("timedrdlock, deadline gone: %s\n", name(pthread_rwlock_timedrdlock(&lock, &deadline)));
    printf("timedwrlock, deadline gone: %s\n", name(pthread_rwlock_timedwrlock(&lock, &deadline)));
    deadline.tv_nsec = 1000000000;
    printf("timedrdlock, tv_nsec 1e9: %s\n", name(pthread_rwlock_timedrdlock(&lock, &deadline)));
    __atomic_store_n(&release, 1, __ATOMIC_RELEASE);
    pthread_join(thread, 0);

    deadline = in(-1000);
    status = pthread_rwlock_timedrdlock(&lock, &deadline);
    printf("timedrdlock on a free lock, deadline gone: %s\n", name(status));
    if (status == 0) pthread_rwlock_unlock(&lock);
    deadline = in(1000);
    status = pthread_rwlock_timedwrlock(&lock, &deadline);
    printf("timedwrlock on a free lock: %s\n", name(status));
    if (status == 0) pthread_rwlock_unlock(&lock);
    return 0;
}

// Mutexes, condition variables, read-write locks and keys between threads
// and, where the attributes say so, between processes; the environment and
// the clocks beside them. (The same on glibc and under libmlxc.so.1.)
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static void bad(const char *what, long a, long b) { printf("wrong: %s (%ld, %ld)\n", what, a, b); exit(1); }

enum { THREADS = 6, ROUNDS = 60000 };

// --- a mutex, its condition variable, a read-write lock: in memory that
// threads or processes share.
struct shared {
    pthread_mutex_t mutex; pthread_cond_t moved; pthread_rwlock_t lock;
    long count, turn; long left, right; volatile int torn, readers;
};

static void add(struct shared *s, int rounds) {
    for (int i = 0; i < rounds; i++) { pthread_mutex_lock(&s->mutex); s->count++; pthread_mutex_unlock(&s->mutex); }
}
// A ball between two: each waits for its turn.
static void play(struct shared *s, int side, int rounds) {
    for (int i = 0; i < rounds; i++) {
        pthread_mutex_lock(&s->mutex);
        while (s->turn != side) pthread_cond_wait(&s->moved, &s->mutex);
        s->turn = !side;
        pthread_cond_signal(&s->moved);
        pthread_mutex_unlock(&s->mutex);
    }
}
// Two numbers a writer keeps equal.
static void readwrite(struct shared *s, unsigned seed, int rounds) {
    for (int i = 0; i < rounds; i++) {
        seed = seed * 1103515245 + 12345;
        if ((seed >> 16) % 8 == 0) {
            if (pthread_rwlock_wrlock(&s->lock)) s->torn = 2;
            s->left++;
            if (s->readers) s->torn = 3;
            s->right++;
            pthread_rwlock_unlock(&s->lock);
        } else {
            if (pthread_rwlock_rdlock(&s->lock)) s->torn = 2;
            __atomic_add_fetch(&s->readers, 1, __ATOMIC_SEQ_CST);
            if (s->left != s->right) s->torn = 1;
            __atomic_sub_fetch(&s->readers, 1, __ATOMIC_SEQ_CST);
            pthread_rwlock_unlock(&s->lock);
        }
    }
}

struct job { struct shared *s; int number; };
static void *work(void *given) {
    struct job *j = given;
    add(j->s, ROUNDS);
    if (j->number < 2) play(j->s, j->number, 8000);
    readwrite(j->s, j->number + 7, ROUNDS);
    return 0;
}

static void both(struct shared *s, int processes) {
    memset(s, 0, sizeof *s);
    pthread_mutexattr_t ma; pthread_condattr_t ca; pthread_rwlockattr_t ra; int said = 7;
    pthread_mutexattr_init(&ma); pthread_condattr_init(&ca); pthread_rwlockattr_init(&ra);
    if (pthread_mutexattr_getpshared(&ma, &said) || said != PTHREAD_PROCESS_PRIVATE) bad("a new mutex attribute", said, 0);
    if (processes) {
        if (pthread_mutexattr_setpshared(&ma, 5) != EINVAL) bad("pthread_mutexattr_setpshared(5)", 0, 0);
        if (pthread_mutexattr_setpshared(&ma, PTHREAD_PROCESS_SHARED) || pthread_condattr_setpshared(&ca, PTHREAD_PROCESS_SHARED) || pthread_rwlockattr_setpshared(&ra, PTHREAD_PROCESS_SHARED)) bad("setpshared", 0, 0);
        if (pthread_mutexattr_getpshared(&ma, &said) || said != PTHREAD_PROCESS_SHARED) bad("a shared mutex attribute", said, 1);
        if (pthread_mutexattr_gettype(&ma, &said) || said != PTHREAD_MUTEX_NORMAL) bad("its type", said, 0);
    }
    pthread_mutex_init(&s->mutex, &ma); pthread_cond_init(&s->moved, &ca); pthread_rwlock_init(&s->lock, &ra);
    if (processes) {
        pid_t children[THREADS];
        for (int i = 0; i < THREADS; i++) if ((children[i] = fork()) == 0) { alarm(60); struct job j = { s, i }; work(&j); _exit(0); }
        for (int i = 0; i < THREADS; i++) { int status = 1; waitpid(children[i], &status, 0); if (status) bad("a process that shares the locks", i, status); }
    } else {
        pthread_t t[THREADS]; struct job j[THREADS];
        for (int i = 0; i < THREADS; i++) { j[i] = (struct job){ s, i }; pthread_create(&t[i], 0, work, &j[i]); }
        for (int i = 0; i < THREADS; i++) pthread_join(t[i], 0);
    }
    if (s->count != (long)THREADS * ROUNDS) bad("a mutex let two in", s->count, (long)THREADS * ROUNDS);
    if (s->torn || s->left != s->right) bad("a read-write lock let a writer in", s->torn, s->left - s->right);
    // Waits that end by the clock, and what they leave: free locks.
    struct timespec soon;
    clock_gettime(CLOCK_REALTIME, &soon);
    soon.tv_nsec += 30000000; if (soon.tv_nsec >= 1000000000) { soon.tv_nsec -= 1000000000; soon.tv_sec++; }
    pthread_mutex_lock(&s->mutex);
    int got = pthread_cond_timedwait(&s->moved, &s->mutex, &soon);
    if (got != ETIMEDOUT) bad("pthread_cond_timedwait", got, ETIMEDOUT);
    pthread_mutex_unlock(&s->mutex);
    if (pthread_rwlock_wrlock(&s->lock)) bad("wrlock", 0, 0);
    // (glibc knows its own writer: EDEADLK.)
    if ((got = pthread_rwlock_timedrdlock(&s->lock, &soon)) != ETIMEDOUT && got != EDEADLK) bad("pthread_rwlock_timedrdlock", got, ETIMEDOUT);
    if ((got = pthread_rwlock_tryrdlock(&s->lock)) != EBUSY) bad("pthread_rwlock_tryrdlock", got, EBUSY);
    pthread_rwlock_unlock(&s->lock);
    if (pthread_rwlock_rdlock(&s->lock) || pthread_rwlock_rdlock(&s->lock)) bad("two readers", 0, 0);
    if ((got = pthread_rwlock_timedwrlock(&s->lock, &soon)) != ETIMEDOUT) bad("pthread_rwlock_timedwrlock", got, ETIMEDOUT);
    pthread_rwlock_unlock(&s->lock); pthread_rwlock_unlock(&s->lock);
    if (pthread_rwlock_trywrlock(&s->lock)) bad("a lock all gave back", 0, 0);
    pthread_rwlock_unlock(&s->lock);
}

// --- everybody waits, one wakes them all.
static pthread_mutex_t gate_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t gate = PTHREAD_COND_INITIALIZER, arrived = PTHREAD_COND_INITIALIZER;
static int generation, waiting;
static void *wait_at_gate(void *rounds) {
    for (int i = 0; i < (int)(intptr_t)rounds; i++) {
        pthread_mutex_lock(&gate_mutex);
        int mine = generation;
        waiting++;
        pthread_cond_signal(&arrived);
        while (generation == mine) pthread_cond_wait(&gate, &gate_mutex);
        pthread_mutex_unlock(&gate_mutex);
    }
    return 0;
}

// --- keys.
static int destroyed;
static void destroy(void *value) { __atomic_add_fetch(&destroyed, (int)(intptr_t)value, __ATOMIC_SEQ_CST); }
static pthread_key_t keys[100];
static void *keyed(void *given) {
    intptr_t me = (intptr_t)given;
    for (int i = 0; i < 100; i++) if (pthread_getspecific(keys[i])) bad("a new thread's key", me, i);
    for (int round = 0; round < 50; round++)
        for (int i = 0; i < 100; i++) {
            if (pthread_setspecific(keys[i], (void *)(me * 1000 + i + round))) bad("pthread_setspecific", me, i);
            if (pthread_getspecific(keys[(i * 7) % 100]) != (void *)(me * 1000 + (i * 7) % 100 + round - ((i * 7) % 100 > i))) { if (round) bad("pthread_getspecific", me, i); }
        }
    for (int i = 0; i < 100; i++) pthread_setspecific(keys[i], i == 3 ? (void *)1 : 0);
    return 0;
}

int main(void) {
    struct shared *s = mmap(0, sizeof *s, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
    both(s, 0);
    both(s, 1);

    enum { GATE = 5, TIMES = 2000 };
    pthread_t t[GATE];
    for (int i = 0; i < GATE; i++) pthread_create(&t[i], 0, wait_at_gate, (void *)TIMES);
    for (int i = 0; i < TIMES; i++) {
        pthread_mutex_lock(&gate_mutex);
        while (waiting != GATE) pthread_cond_wait(&arrived, &gate_mutex);
        waiting = 0; generation++;
        // (Half of them woken with the mutex held, half without.)
        if (i & 1) pthread_cond_broadcast(&gate);
        pthread_mutex_unlock(&gate_mutex);
        if (!(i & 1)) pthread_cond_broadcast(&gate);
    }
    for (int i = 0; i < GATE; i++) pthread_join(t[i], 0);

    for (int i = 0; i < 100; i++) if (pthread_key_create(&keys[i], i == 3 ? destroy : 0)) bad("pthread_key_create", i, 0);
    for (intptr_t i = 0; i < GATE; i++) pthread_create(&t[i], 0, keyed, (void *)(i + 1));
    for (int i = 0; i < GATE; i++) pthread_join(t[i], 0);
    if (destroyed != GATE) bad("destructors", destroyed, GATE);
    pthread_setspecific(keys[50], s);
    if (pthread_getspecific(keys[50]) != s) bad("a key's value", 0, 0);
    pthread_key_delete(keys[50]);
    if (pthread_setspecific(keys[50], s) != EINVAL) bad("a deleted key", 0, 0);
    pthread_key_t again;
    if (pthread_key_create(&again, 0) || pthread_getspecific(again)) bad("a key made again holds nothing", again, 0);
    if (pthread_setspecific(100000, s) != EINVAL || pthread_getspecific(100000)) bad("no key", 0, 0);

    // The environment: names that begin alike, empty values, one not there.
    if (setenv("LOCKS_A", "1", 1) || setenv("LOCKS_AB", "2", 1) || setenv("LOCKS_", "", 1)) bad("setenv", 0, 0);
    if (strcmp(getenv("LOCKS_A"), "1") || strcmp(getenv("LOCKS_AB"), "2") || strcmp(getenv("LOCKS_"), "")) bad("getenv", 0, 0);
    if (getenv("LOCKS") || getenv("LOCKS_ABC") || getenv("LOCKS_A=1")) bad("getenv of what is not there", 0, 0);
    unsetenv("LOCKS_A");
    if (getenv("LOCKS_A") || strcmp(getenv("LOCKS_AB"), "2")) bad("unsetenv", 0, 0);
    static char entry[] = "LOCKS_P=put"; putenv(entry);
    if (strcmp(getenv("LOCKS_P"), "put")) bad("putenv", 0, 0);

    // The clocks agree with each other.
    for (int i = 0; i < 1000; i++) {
        struct timespec a, b; clock_gettime(CLOCK_REALTIME, &a); time_t now = time(0), kept; time(&kept); clock_gettime(CLOCK_REALTIME, &b);
        if (now < a.tv_sec - 1 || kept > b.tv_sec || kept < now) bad("time", now - a.tv_sec, kept - b.tv_sec);
        clock_gettime(CLOCK_MONOTONIC, &a); clock_gettime(CLOCK_MONOTONIC, &b);
        if (b.tv_sec < a.tv_sec || (b.tv_sec == a.tv_sec && b.tv_nsec < a.tv_nsec) || b.tv_nsec > 999999999) bad("the monotonic clock went back", b.tv_sec, b.tv_nsec);
    }
    errno = 0;
    struct timespec none;
    if (clock_gettime(77, &none) != -1 || errno != EINVAL) bad("a clock that is none", errno, EINVAL);
    printf("locks: threads, processes, keys, the environment and the clocks are right\n");
    return 0;
}

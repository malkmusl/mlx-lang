// Mutexes, condition variables, read-write locks and keys between threads
// and, where the attributes say so, between processes; the environment and
// the clocks beside them; each kind destroyed and its memory used for
// something else the moment that is allowed; the child of a fork beside
// threads in the middle of all this; and a program of one thread whose
// signal handler forks, whatever it interrupted. (The same on glibc and
// under libmlxc.so.1.)
#define _GNU_SOURCE
#include <errno.h>
#include <libintl.h>
#include <pthread.h>
#include <semaphore.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdio_ext.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <sys/time.h>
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

// --- a read-write lock's sleepers: a writer behind two readers, of which one
// goes first, and two readers behind the writer.
static pthread_rwlock_t line = PTHREAD_RWLOCK_INITIALIZER; static int in_line;
static void *in_the_line(void *writes) {
    if (writes ? pthread_rwlock_wrlock(&line) : pthread_rwlock_rdlock(&line)) bad("a sleeper's lock", !!writes, 0);
    if (writes) in_line++; else if (in_line % 2 == 0) bad("a reader before the writer", in_line, 0);
    usleep(20000); pthread_rwlock_unlock(&line);
    return 0;
}
static void lines(void) {
    for (int i = 0; i < 6; i++) {
        pthread_t t[3];
        pthread_rwlock_rdlock(&line); pthread_rwlock_rdlock(&line);
        pthread_create(&t[0], 0, in_the_line, &line); usleep(20000);
        pthread_rwlock_unlock(&line); usleep(i * 1000); pthread_rwlock_unlock(&line);
        pthread_join(t[0], 0);
        pthread_rwlock_wrlock(&line);
        for (int j = 1; j < 3; j++) pthread_create(&t[j], 0, in_the_line, 0);
        usleep(20000); in_line = i * 2 + 1;
        pthread_rwlock_unlock(&line);
        for (int j = 1; j < 3; j++) pthread_join(t[j], 0);
        in_line++;
    }
    // No wait ends by the processor's time.
    struct timespec at = { 0, 0 };
    if (pthread_mutex_clocklock(&(pthread_mutex_t)PTHREAD_MUTEX_INITIALIZER, CLOCK_PROCESS_CPUTIME_ID, &at) != EINVAL) bad("pthread_mutex_clocklock by the processor's time", 0, 0);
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

// --- destroyed the moment that is allowed. What was the object is filled
// then, and is to stay so: a thread still on its way out of a wait or an
// unlock may not write there, or sleep on it.
enum { SPOTS = 4, REST = 0x5a };
struct spot { pthread_cond_t moved; pthread_barrier_t meet; pthread_rwlock_t lock; sem_t left; };
static struct spot spot;
static pthread_mutex_t spot_mutex = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t spot_ready = PTHREAD_COND_INITIALIZER;
static pthread_barrier_t between;
static int at_spot, go_on, users;

static int same(const void *memory, size_t size) { const unsigned char *b = memory; for (size_t i = 0; i < size; i++) if (b[i] != REST) return 0; return 1; }

static void *on_spots(void *given) {
    long me = (intptr_t)given;
    for (int i = 0; i < 3000; i++) {
        // A condition: thread 0 wakes the others, and it is gone.
        if (me == 0) {
            pthread_mutex_lock(&spot_mutex);
            while (at_spot != SPOTS - 1) pthread_cond_wait(&spot_ready, &spot_mutex);
            at_spot = 0; go_on = i + 1;
            pthread_cond_broadcast(&spot.moved);
            if (i & 1) pthread_mutex_unlock(&spot_mutex);
            pthread_cond_destroy(&spot.moved);
            memset(&spot.moved, i & 2 ? REST : 0, sizeof spot.moved);
            if (!(i & 1)) pthread_mutex_unlock(&spot_mutex);
        } else {
            struct timespec late; clock_gettime(CLOCK_REALTIME, &late); late.tv_sec += 60;
            pthread_mutex_lock(&spot_mutex);
            if (++at_spot == SPOTS - 1) pthread_cond_signal(&spot_ready);
            while (go_on != i + 1) if (me == 1 ? pthread_cond_timedwait(&spot.moved, &spot_mutex, &late) : pthread_cond_wait(&spot.moved, &spot_mutex)) bad("a wait", i, me);
            pthread_mutex_unlock(&spot_mutex);
        }
        // The barrier, which its serial thread destroys.
        int serial = pthread_barrier_wait(&between);
        if (serial == PTHREAD_BARRIER_SERIAL_THREAD) {
            if (i & 2 && !same(&spot.moved, sizeof spot.moved)) bad("a condition's memory after its end", i, 0);
            pthread_cond_init(&spot.moved, 0); pthread_barrier_init(&spot.meet, 0, SPOTS); pthread_rwlock_init(&spot.lock, 0); sem_init(&spot.left, 0, 0);
            users = SPOTS;
        }
        pthread_barrier_wait(&between);
        if (pthread_barrier_wait(&spot.meet) == PTHREAD_BARRIER_SERIAL_THREAD) { pthread_barrier_destroy(&spot.meet); memset(&spot.meet, i & 1 ? REST : 0, sizeof spot.meet); }
        // The lock, which the last to use it destroys.
        if (i % 3 == me) { pthread_rwlock_rdlock(&spot.lock); pthread_rwlock_unlock(&spot.lock); }
        pthread_rwlock_wrlock(&spot.lock); int left = --users; pthread_rwlock_unlock(&spot.lock);
        if (left == 0) { pthread_rwlock_destroy(&spot.lock); memset(&spot.lock, REST, sizeof spot.lock); }
        // The semaphore, which the thread that waited for the others does.
        if (me) sem_post(&spot.left);
        else { for (int k = 1; k < SPOTS; k++) while (sem_wait(&spot.left)) {} sem_destroy(&spot.left); memset(&spot.left, REST, sizeof spot.left); }
        pthread_barrier_wait(&between);
        if (!same(&spot.lock, sizeof spot.lock)) bad("a read-write lock's memory after its end", i, 0);
        if (!same(&spot.left, sizeof spot.left)) bad("a semaphore's memory after its end", i, 0);
        if (i & 1 && !same(&spot.meet, sizeof spot.meet)) bad("a barrier's memory after its end", i, 0);
        pthread_barrier_wait(&between);
    }
    return 0;
}

extern const char *mlxlibc_version(void) __attribute__((weak));

// A barrier for two that six threads use, which lets nobody go whose round
// is not full, and a semaphore they hand numbers through.
static pthread_barrier_t pairs; static sem_t full; static long serials, turns, came, went, sent, taken;
static void *in_pairs(void *given) {
    long me = (intptr_t)given;
    while (__atomic_fetch_add(&turns, 1, __ATOMIC_RELAXED) < 120000) {
        __atomic_add_fetch(&came, 1, __ATOMIC_SEQ_CST);
        if (pthread_barrier_wait(&pairs) == PTHREAD_BARRIER_SERIAL_THREAD) __atomic_add_fetch(&serials, 1, __ATOMIC_RELAXED);
        long n = __atomic_add_fetch(&went, 1, __ATOMIC_SEQ_CST), all = __atomic_load_n(&came, __ATOMIC_SEQ_CST);
        if (n > all / 2 * 2) bad("a barrier let one go alone", n, all);
    }
    for (int i = 0; i < 20000; i++) {
        if (me & 1) { __atomic_add_fetch(&sent, 1, __ATOMIC_RELAXED); if (sem_post(&full)) bad("sem_post", errno, 0); continue; }
        if (i % 4) { while (sem_wait(&full)) {} }
        else for (;;) {
            struct timespec soon; clock_gettime(CLOCK_REALTIME, &soon); if ((soon.tv_nsec += 20000) > 999999999) { soon.tv_nsec -= 1000000000; soon.tv_sec++; }
            if (!sem_timedwait(&full, &soon)) break;
            if (errno != ETIMEDOUT) bad("sem_timedwait", errno, 0);
        }
        long n = __atomic_add_fetch(&taken, 1, __ATOMIC_SEQ_CST);
        if (n > __atomic_load_n(&sent, __ATOMIC_SEQ_CST)) bad("more taken than sent", n, sent);
    }
    return 0;
}

// A barrier of mlxlibc's for two where both came and the second has not said
// so yet, some instructions long: a third waits for a fourth.
static pthread_barrier_t third; static int through;
static void *comes_third(void *given) {
    long one = pthread_barrier_wait(&third) == PTHREAD_BARRIER_SERIAL_THREAD;
    __atomic_add_fetch(&through, 1, __ATOMIC_SEQ_CST);
    return one ? &third : given;
}
static void between_rounds(void) {
    pthread_t t; void *one = 0; unsigned long *words = (unsigned long *)&third;
    pthread_barrier_init(&third, 0, 2);
    words[1] = 2; pthread_create(&t, 0, comes_third, 0); usleep(20000);
    __atomic_add_fetch(&words[1], (1ul << 32) - 2, __ATOMIC_SEQ_CST);
    syscall(SYS_futex, (int *)&third + 3, 1, 1 << 30, 0, 0, 0); usleep(20000);
    if (__atomic_load_n(&through, __ATOMIC_SEQ_CST)) bad("a barrier let one go with the round before its own", 0, 0);
    if (pthread_barrier_wait(&third) != PTHREAD_BARRIER_SERIAL_THREAD || pthread_join(t, &one) || one) bad("a barrier's third and fourth", 0, 0);
    pthread_barrier_destroy(&third);
}

// --- the child of a fork, while other threads start and end, wait, print
// and are in the middle of an initializer.
static volatile int forking = 1, in_once; static int once_runs;
static pthread_once_t begun = PTHREAD_ONCE_INIT;
static pthread_cond_t never = PTHREAD_COND_INITIALIZER;
static void slowly(void) {
    __atomic_add_fetch(&once_runs, 1, __ATOMIC_SEQ_CST);
    if (!in_once) { in_once = 1; while (forking) usleep(1000); }
}
static void *does_nothing(void *given) { return given; }
// What a process has one of. (In glibc's child the lock of setenv stays as
// it was: there without it.)
static void surroundings(void) {
    char name[8] = "SEEN0"; time_t now = 1700000000; struct tm m;
    for (int i = 0; i < 8; i++) { name[4] = '0' + i; setenv(name, "x", 1); if (!getenv(name)) _exit(9); }
    tzset(); if (!localtime_r(&now, &m) || m.tm_year != 123) _exit(10);
    for (int i = 0; i < 40; i++) if (random() < 0 || !textdomain("seen") || !textdomain(0)) _exit(11);
}
static void *busy(void *given) {
    long me = (intptr_t)given;
    if (me == 0) pthread_once(&begun, slowly);
    else if (me == 1) { pthread_mutex_lock(&spot_mutex); while (forking) pthread_cond_wait(&never, &spot_mutex); pthread_mutex_unlock(&spot_mutex); }
    else while (forking) {
        if (me == 2) { pthread_t t; if (!pthread_create(&t, 0, does_nothing, 0)) pthread_join(t, 0); }
        else if (me == 3) { pthread_key_t k; if (!pthread_key_create(&k, 0)) pthread_key_delete(k); }
        else if (me == 5) { if (!mlxlibc_version) return 0; surroundings(); }
        else { FILE *f = fopen("/dev/null", "w"); if (f) { fprintf(f, "%d", 5); fclose(f); } fputs("", stdout); fflush(stdout); free(malloc(200000)); }
    }
    return 0;
}
static int out_of_child;
static void last_words(void) { if (write(out_of_child, "end", 3) != 3) _exit(7); }
static void the_child(int way) {
    void *result = 0; pthread_t t; pthread_key_t k;
    alarm(20);
    free(malloc(100)); free(malloc(100000));
    if (pthread_create(&t, 0, does_nothing, &k) || pthread_join(t, &result) || result != &k) _exit(2);
    if (pthread_key_create(&k, 0) || pthread_key_delete(k)) _exit(3);
    in_once = 1; forking = 0;
    if (pthread_once(&begun, slowly) || once_runs != 2) _exit(4);
    if (fflush(stdout) || printf("%s", "") < 0) _exit(5);
    if (mlxlibc_version) surroundings();
    FILE *f = fopen("/dev/null", "w"); if (!f || fprintf(f, "x") != 1 || fclose(f)) _exit(6);
    // (Who waits there is not in this process: its end waits for nobody.
    // glibc's stands still.)
    pthread_cond_signal(&never);
    if (mlxlibc_version && pthread_cond_destroy(&never)) _exit(8);
    if (way % 2) { atexit(last_words); pthread_exit(0); }
    last_words(); _exit(0);
}
// (glibc knows nothing of a fork by the system call: there only the real one.)
static void forks(void) {
    pthread_t t[6];
    for (intptr_t i = 0; i < 6; i++) pthread_create(&t[i], 0, busy, (void *)i);
    while (!in_once) usleep(100);
    for (int i = 0; i < 300; i++) {
        int ends[2], status = 0; char word[4] = ""; if (pipe(ends)) bad("pipe", errno, 0);
        out_of_child = ends[1];
        pid_t child = i % 4 < 2 || !mlxlibc_version ? fork() : (pid_t)syscall(SYS_clone, SIGCHLD, 0, 0, 0, 0);
        if (child == 0) the_child(i);
        close(ends[1]);
        long got = read(ends[0], word, 3); close(ends[0]);
        if (waitpid(child, &status, 0) != child || status || got != 3) bad("a child beside threads", i, status);
    }
    forking = 0;
    pthread_mutex_lock(&spot_mutex); pthread_cond_broadcast(&never); pthread_mutex_unlock(&spot_mutex);
    for (int i = 0; i < 6; i++) pthread_join(t[i], 0);
}

// A stream another thread is in the middle of changing when the process
// forks: the child's is whole, to write to, to close and at the exit.
// (glibc's is not, and with one thread its fclose fails after these too.)
static FILE *torn;
static void *changes(void *given) {
    while (forking) {
        for (int i = 0; i < 50; i++) { putc('x', torn); __fpurge(torn); ungetc('y', torn); __fpurge(torn); }
        setvbuf(torn, 0, _IONBF, 0); setvbuf(torn, 0, _IOFBF, 4096);
    }
    return given;
}
// The same by hand: the pointers as they are between two stores.
static void each_half(void) {
    for (int way = 0; way < 6; way++) {
        FILE *f = tmpfile(); int status = 0; if (!f) bad("tmpfile", errno, 0);
        int reads = way == 3 || way == 4;
        if (reads) ungetc('y', f); else putc('x', f);
        if (way == 5) __fpurge(f);
        FILE whole = *f;
        if (way == 0) f->_IO_write_ptr = f->_IO_write_end = 0;    // turning to writing
        if (way == 1) f->_IO_write_base = 0;                      // giving it up
        if (way == 2) f->_IO_write_base = f->_IO_write_ptr = 0;
        if (way == 3) f->_IO_read_ptr = f->_IO_read_end = 0;      // turning to reading
        if (way == 4) f->_IO_read_base = f->_IO_read_ptr = 0;
        if (way == 5) f->_IO_buf_end = 0;                         // getting a buffer
        pid_t child = fork();
        if (child == 0) {
            alarm(20);
            if ((reads ? getc(f) != EOF : putc('x', f) != 'x') || fflush(f) || fclose(f)) _exit(13);
            exit(0);
        }
        *f = whole;
        if (waitpid(child, &status, 0) != child || status) bad("a child's stream between two stores", way, status);
        fclose(f);
    }
}
static void half_changed(void) {
    pthread_t t; forking = 1; torn = fopen("/dev/null", "r+"); if (!torn) bad("/dev/null", errno, 0);
    pthread_create(&t, 0, changes, 0);
    each_half();
    for (int i = 0; i < 1000; i++) {
        int status = 0; pid_t child = fork();
        if (child == 0) {
            alarm(20);
            if (i % 3 == 0) exit(0);
            if (i % 3 == 1) ungetc('z', torn);
            if (putc('x', torn) != 'x' || fflush(torn) || fclose(torn)) _exit(12);
            exit(0);
        }
        if (waitpid(child, &status, 0) != child || status) bad("a child's half changed stream", i, status);
    }
    forking = 0; pthread_join(t, 0); fclose(torn);
}

// A signal's handler that forks, where the program was in the middle of
// malloc, of a stream or of the environment: with one thread it may.
static volatile sig_atomic_t branches, lost;
static void branch(int number) {
    int kept = errno, status = 0; (void)number;
    pid_t child = fork();
    if (child == 0) _exit(7);
    if (child < 0 || waitpid(child, &status, 0) != child || !WIFEXITED(status) || WEXITSTATUS(status) != 7) lost++;
    branches++; errno = kept;
}
static void in_handler(void) {
    struct sigaction action; memset(&action, 0, sizeof action); action.sa_handler = branch; action.sa_flags = SA_RESTART;
    sigaction(SIGALRM, &action, 0);
    struct itimerval often = { { 0, 1500 }, { 0, 1500 } }, never_more = { { 0, 0 }, { 0, 0 } };
    setitimer(ITIMER_REAL, &often, 0);
    char *some[600] = { 0 };
    for (uint64_t n = 1; branches < 500; n++) {
        char **place = &some[n * 7 % 600]; free(*place); *place = malloc((n * 2654435761u >> 7) % 70000);
        if (n % 16 == 0) { char name[8] = "HAND0"; name[4] = '0' + n / 16 % 40; setenv(name, "x", 1); random(); }
        if (n % 64 == 0) { FILE *f = fopen("/dev/null", "w"); if (f) { fputs("x", f); fflush(0); fclose(f); } time_t now = n; localtime(&now); }
    }
    setitimer(ITIMER_REAL, &never_more, 0);
    signal(SIGALRM, SIG_DFL);
    for (int i = 0; i < 600; i++) free(some[i]);
    if (lost) bad("children of a signal's handler", lost, branches);
}

int main(void) {
    in_handler();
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

    {
        pthread_t u[6];
        pthread_barrier_init(&spot.meet, 0, 1); pthread_barrier_init(&between, 0, SPOTS);
        for (intptr_t i = 0; i < SPOTS; i++) pthread_create(&u[i], 0, on_spots, (void *)i);
        for (int i = 0; i < SPOTS; i++) pthread_join(u[i], 0);
        pthread_barrier_init(&pairs, 0, 2); sem_init(&full, 0, 0);
        for (intptr_t i = 0; i < 6; i++) pthread_create(&u[i], 0, in_pairs, (void *)i);
        for (int i = 0; i < 6; i++) pthread_join(u[i], 0);
        int value = -1; sem_getvalue(&full, &value);
        if (serials != 60000 || taken != 60000 || value) bad("a barrier's rounds, or numbers through a semaphore", serials, taken);
    }
    if (mlxlibc_version) between_rounds();
    forks();
    if (mlxlibc_version) half_changed();
    lines();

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
    printf("locks: threads, processes, forks, keys, the environment and the clocks are right\n");
    return 0;
}

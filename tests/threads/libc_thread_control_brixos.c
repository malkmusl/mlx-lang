/* A thread's control through the C library (Smart Threads step 11): the
   set of processors a thread may run on, its name and its processor
   time, which mlxlibc does on brixOS with thread_set and thread_get.

     cthreadctl PROCESSORS   the checks below; prints a line a part, then
                             "thread control ok"
     cthreadctl hold         names its three threads ("c-main",
                             "c-worker-0", "c-worker-1") and waits to be
                             ended, for the system's list of threads to
                             show a C program's

   The parts: the calling thread's set (every processor that runs, a set
   of none refused, held to each processor in turn and found there, the
   process's id naming its first thread, and so its gettid); two threads
   another thread holds to a processor and names, which find themselves
   there (also by their gettid) and read that name; the first thread named by another; a thread's clock read
   by itself and by another thread through pthread_getcpuclockid. */
#define _GNU_SOURCE
#include <errno.h>
#include <pthread.h>
#include <sched.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

static int processors[8];
static int processor_count;
static pthread_barrier_t gate;
static pthread_t main_thread;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t never = PTHREAD_COND_INITIALIZER;
static int away;
static volatile long long burned;
static volatile int released;

static long long nanoseconds(clockid_t clock) {
    struct timespec now;
    if (clock_gettime(clock, &now) != 0) return -1;
    return now.tv_sec * 1000000000LL + now.tv_nsec;
}

/* Some work the compiler keeps. */
static unsigned long work(unsigned long seed) {
    for (int i = 0; i < 20000; i++) seed = seed * 6364136223846793005UL + 1442695040888963407UL;
    return seed;
}

static void only(cpu_set_t *set, int processor) {
    CPU_ZERO(set);
    CPU_SET(processor, set);
}

/* Held to a processor and named by the main thread before the gate
   opens: it is on that processor turn after turn, and reads the name. */
static void *held(void *argument) {
    long index = (long)argument;
    const char *expected = index == 0 ? "c-worker-0" : "c-worker-1";
    int want = processors[index % processor_count];
    char name[16];
    unsigned long sum = 0;
    pthread_barrier_wait(&gate);
    for (int turn = 0; turn < 200; turn++) {
        sum += work((unsigned long)turn);
        if (sched_getcpu() != want) {
            pthread_mutex_lock(&lock);
            away++;
            pthread_mutex_unlock(&lock);
        }
        if (turn % 16 == 0) sched_yield();
    }
    if (pthread_getname_np(pthread_self(), name, sizeof(name)) != 0 || strcmp(name, expected) != 0) return (void *)1;
    memset(name, 'x', sizeof(name));
    if (prctl(PR_GET_NAME, name) != 0 || strcmp(name, expected) != 0) return (void *)2;
    if (index == 0 && pthread_setname_np(main_thread, "c-main") != 0) return (void *)3;
    /* (Its set, named by its gettid, which is no pid.) */
    cpu_set_t own;
    CPU_ZERO(&own);
    if (sched_getaffinity((pid_t)syscall(SYS_gettid), sizeof(own), &own) != 0) return (void *)5;
    if (CPU_COUNT(&own) != 1 || !CPU_ISSET(want, &own)) return (void *)6;
    return sum != 0 ? (void *)0 : (void *)4;
}

/* Works for 20 ms of its own processor time, says how long it was, and
   sleeps until it is released. */
static void *burns(void *argument) {
    (void)argument;
    long long start = nanoseconds(CLOCK_THREAD_CPUTIME_ID);
    unsigned long sum = 0;
    long turns = 0;
    if (start < 0) return (void *)1;
    while (nanoseconds(CLOCK_THREAD_CPUTIME_ID) - start < 20000000LL) {
        sum += work((unsigned long)turns++);
        if (turns > 50000000) return (void *)2;
    }
    burned = nanoseconds(CLOCK_THREAD_CPUTIME_ID);
    while (!released) usleep(1000);
    return sum != 0 ? (void *)0 : (void *)3;
}

/* Names itself and waits for good. */
static void *parked(void *argument) {
    pthread_setname_np(pthread_self(), argument == 0 ? "c-worker-0" : "c-worker-1");
    pthread_mutex_lock(&lock);
    for (;;) pthread_cond_wait(&never, &lock);
    return 0;
}

static int hold(void) {
    pthread_t threads[2];
    if (pthread_setname_np(pthread_self(), "c-main") != 0) return 60;
    for (long i = 0; i < 2; i++) {
        if (pthread_create(&threads[i], 0, parked, (void *)i) != 0) return 61;
    }
    pthread_mutex_lock(&lock);
    for (;;) pthread_cond_wait(&never, &lock);
    return 0;
}

int main(int argc, char **argv) {
    cpu_set_t first, set, read_back;
    pthread_t threads[2];
    char name[16];
    void *result;
    if (argc == 2 && strcmp(argv[1], "hold") == 0) return hold();
    main_thread = pthread_self();

    /* The calling thread's set. */
    CPU_ZERO(&first);
    if (sched_getaffinity(0, sizeof(first), &first) != 0) return 1;
    if (argc != 2 || CPU_COUNT(&first) != atoi(argv[1])) return 2;
    CPU_ZERO(&set);
    errno = 0;
    if (sched_setaffinity(0, sizeof(set), &set) != -1 || errno != EINVAL) return 3;
    for (int processor = 0; processor < CPU_SETSIZE && processor_count < 8; processor++) {
        if (CPU_ISSET(processor, &first)) processors[processor_count++] = processor;
    }
    for (int i = 0; i < processor_count; i++) {
        only(&set, processors[i]);
        if (sched_setaffinity(0, sizeof(set), &set) != 0) return 4;
        if (sched_getcpu() != processors[i]) return 5;
        CPU_ZERO(&read_back);
        if (sched_getaffinity(0, sizeof(read_back), &read_back) != 0) return 6;
        if (CPU_COUNT(&read_back) != 1 || !CPU_ISSET(processors[i], &read_back)) return 7;
        for (int turn = 0; turn < 20; turn++) {
            if (work((unsigned long)turn) == 0) return 8;
            sched_yield();
            if (sched_getcpu() != processors[i]) return 8;
        }
    }
    /* (The process's id names its first thread, as on Linux.) */
    only(&set, processors[processor_count - 1]);
    if (sched_setaffinity(getpid(), sizeof(set), &set) != 0) return 9;
    if (sched_getcpu() != processors[processor_count - 1]) return 10;
    if (sched_setaffinity(0, sizeof(first), &first) != 0) return 11;
    CPU_ZERO(&read_back);
    if (sched_getaffinity(0, sizeof(read_back), &read_back) != 0 || memcmp(&read_back, &first, sizeof(first)) != 0) return 12;
    CPU_ZERO(&read_back);
    if (sched_getaffinity((pid_t)syscall(SYS_gettid), sizeof(read_back), &read_back) != 0 || memcmp(&read_back, &first, sizeof(first)) != 0) return 13;
    puts("sets ok");

    /* Two threads held and named from outside. */
    if (pthread_barrier_init(&gate, 0, 3) != 0) return 20;
    for (long i = 0; i < 2; i++) {
        if (pthread_create(&threads[i], 0, held, (void *)i) != 0) return 21;
        only(&set, processors[i % processor_count]);
        if (pthread_setaffinity_np(threads[i], sizeof(set), &set) != 0) return 22;
        CPU_ZERO(&read_back);
        if (pthread_getaffinity_np(threads[i], sizeof(read_back), &read_back) != 0) return 23;
        if (CPU_COUNT(&read_back) != 1 || !CPU_ISSET(processors[i % processor_count], &read_back)) return 24;
        if (pthread_setname_np(threads[i], i == 0 ? "c-worker-0" : "c-worker-1") != 0) return 25;
        if (pthread_getname_np(threads[i], name, sizeof(name)) != 0 || strcmp(name, i == 0 ? "c-worker-0" : "c-worker-1") != 0) return 26;
    }
    pthread_barrier_wait(&gate);
    for (int i = 0; i < 2; i++) {
        if (pthread_join(threads[i], &result) != 0) return 27;
        if (result != 0) return 30 + (int)(long)result;
    }
    if (away != 0) return 28;
    /* (The threads' sets were their own.) */
    CPU_ZERO(&read_back);
    if (sched_getaffinity(0, sizeof(read_back), &read_back) != 0 || memcmp(&read_back, &first, sizeof(first)) != 0) return 29;
    puts("threads ok");

    /* The first thread, named by another; a name too long refused. */
    if (pthread_getname_np(pthread_self(), name, sizeof(name)) != 0 || strcmp(name, "c-main") != 0) return 40;
    if (prctl(PR_SET_NAME, "c-renamed") != 0) return 41;
    if (pthread_getname_np(pthread_self(), name, sizeof(name)) != 0 || strcmp(name, "c-renamed") != 0) return 42;
    if (pthread_setname_np(pthread_self(), "0123456789abcdef") != ERANGE) return 43;
    if (pthread_getname_np(pthread_self(), name, 8) != ERANGE) return 44;
    puts("names ok");

    /* A thread's clock: its own time, read by itself and by another. */
    long long before = nanoseconds(CLOCK_THREAD_CPUTIME_ID);
    clockid_t own, other;
    if (before < 0) return 50;
    if (pthread_getcpuclockid(pthread_self(), &own) != 0) return 51;
    long long through = nanoseconds(own);
    if (through < before || through > nanoseconds(CLOCK_THREAD_CPUTIME_ID)) return 52;
    if (pthread_create(&threads[0], 0, burns, 0) != 0) return 53;
    while (burned == 0) usleep(1000);
    if (pthread_getcpuclockid(threads[0], &other) != 0) return 54;
    long long theirs = nanoseconds(other);
    if (theirs < burned || burned < 20000000LL) return 55;
    /* (This thread slept meanwhile: the time is the worker's, not the
       process's, which has both.) */
    if (nanoseconds(CLOCK_THREAD_CPUTIME_ID) - before >= theirs) return 56;
    if (nanoseconds(CLOCK_PROCESS_CPUTIME_ID) < theirs) return 57;
    released = 1;
    if (pthread_join(threads[0], &result) != 0 || result != 0) return 58;
    puts("clocks ok");

    puts("thread control ok");
    return 0;
}

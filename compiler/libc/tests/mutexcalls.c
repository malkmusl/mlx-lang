// Mutexes that nobody waits for ask the kernel nothing: neither lock nor
// trylock nor unlock, of a normal, a recursive and an error-checking one,
// on the first thread and on another. A seccomp filter ends the program
// with a word at a call the library makes meanwhile. (A page of WebKit's
// takes its recursive locks thousands of times a second: with a gettid at
// each, a tenth of its main thread was in the kernel.) And the ids a
// recursive mutex compares are the threads' own: two threads exclude each
// other, only the holder may unlock, and the child of a fork has its own;
// raise and pthread_kill of the calling thread reach it in a child the
// library did not make as well.
//
// tools/check_mlxlibc.sh links it with gcc against libmlxc.so and against
// glibc: both print the same. With "time" as its argument it prints what
// a lock with its unlock costs instead.
#define _GNU_SOURCE
#include <errno.h>
#include <linux/filter.h>
#include <linux/seccomp.h>
#include <pthread.h>
#include <signal.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/prctl.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#define ROUNDS 20000

static pthread_mutex_t normal, recursive, checking;
static long shared;
static volatile sig_atomic_t raised;

static void setUp(void) {
    pthread_mutexattr_t kind;
    pthread_mutexattr_init(&kind);
    pthread_mutex_init(&normal, &kind);
    pthread_mutexattr_settype(&kind, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&recursive, &kind);
    pthread_mutexattr_settype(&kind, PTHREAD_MUTEX_ERRORCHECK);
    pthread_mutex_init(&checking, &kind);
    pthread_mutexattr_destroy(&kind);
}

// Every way through the three kinds with nobody else at them: how many
// answers were wrong.
static int once(void) {
    int bad = 0;
    bad += pthread_mutex_lock(&normal) != 0;
    bad += pthread_mutex_trylock(&normal) != EBUSY;
    bad += pthread_mutex_unlock(&normal) != 0;
    bad += pthread_mutex_trylock(&normal) != 0;
    bad += pthread_mutex_unlock(&normal) != 0;
    bad += pthread_mutex_lock(&recursive) != 0;
    bad += pthread_mutex_lock(&recursive) != 0;
    bad += pthread_mutex_trylock(&recursive) != 0;
    bad += pthread_mutex_unlock(&recursive) != 0;
    bad += pthread_mutex_unlock(&recursive) != 0;
    bad += pthread_mutex_unlock(&recursive) != 0;
    bad += pthread_mutex_unlock(&recursive) != EPERM;
    bad += pthread_mutex_lock(&checking) != 0;
    bad += pthread_mutex_lock(&checking) != EDEADLK;
    bad += pthread_mutex_trylock(&checking) != EBUSY;
    bad += pthread_mutex_unlock(&checking) != 0;
    bad += pthread_mutex_unlock(&checking) != EPERM;
    return bad;
}

static void called(int number, siginfo_t *info, void *context) {
    (void)number;
    (void)context;
    char text[64];
    int length = snprintf(text, sizeof text, "a mutex made system call %d\n", info->si_syscall);
    if (write(1, text, (size_t)length) < 0) _exit(4);
    _exit(3);
}

// From here on this thread's gettid and futex are caught (the filter is
// this thread's alone and stays until it ends).
static int catchCalls(void) {
    struct sock_filter filter[] = {
        BPF_STMT(BPF_LD | BPF_W | BPF_ABS, offsetof(struct seccomp_data, nr)),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_gettid, 1, 0),
        BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, SYS_futex, 0, 1),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRAP),
        BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW),
    };
    struct sock_fprog program = {sizeof filter / sizeof filter[0], filter};
    if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) != 0) return -1;
    return prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &program, 0, 0);
}

static void *quietly(void *name) {
    int bad = once(); // (the thread's id may be asked for once)
    if (catchCalls() != 0) printf("no filter: errno %d\n", errno);
    for (int k = 0; k < 1000; k++) bad += once();
    printf("%s: %d wrong answers, no call\n", (char *)name, bad);
    return 0;
}

static void *add(void *unused) {
    (void)unused;
    for (int k = 0; k < ROUNDS; k++) {
        pthread_mutex_lock(&recursive);
        pthread_mutex_lock(&recursive);
        long seen = shared;
        if (k % 1024 == 0) sched_yield();
        shared = seen + 1;
        pthread_mutex_unlock(&recursive);
        pthread_mutex_unlock(&recursive);
    }
    return 0;
}

// What another thread is told of mutexes the first one holds.
static void *stranger(void *unused) {
    (void)unused;
    printf("held by another: recursive try %d, unlock %d; checking try %d, unlock %d\n",
        pthread_mutex_trylock(&recursive) == EBUSY, pthread_mutex_unlock(&recursive) == EPERM,
        pthread_mutex_trylock(&checking) == EBUSY, pthread_mutex_unlock(&checking) == EPERM);
    return 0;
}

static void onSignal(int number) { raised = number; }

// The child of a fork: its thread is its own, not the parent's.
static int child(void) {
    int bad = pthread_mutex_unlock(&checking) != EPERM; // (the parent's thread holds it)
    setUp();
    bad += once();
    bad += syscall(SYS_gettid) != getpid();
    signal(SIGUSR1, onSignal);
    bad += raise(SIGUSR1) != 0 || raised != SIGUSR1;
    raised = 0;
    bad += pthread_kill(pthread_self(), SIGUSR1) != 0 || raised != SIGUSR1;
    return bad;
}

// The child of a fork the library knows nothing of: it raises in its own
// thread all the same, not in the parent's.
static int unknownChild(void) {
    int status = -1;
    long pid;
    signal(SIGUSR1, onSignal);
    __asm__ volatile("syscall" : "=a"(pid) : "a"(SYS_fork) : "rcx", "r11", "memory");
    if (pid == 0) {
        int bad = raise(SIGUSR1) != 0 || raised != SIGUSR1;
        raised = 0;
        bad += pthread_kill(pthread_self(), SIGUSR1) != 0 || raised != SIGUSR1;
        _exit(bad);
    }
    if (pid > 0) waitpid((pid_t)pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : -1;
}

static void *forks(void *name) {
    pthread_mutex_lock(&checking);
    int status = -1;
    pid_t pid = fork();
    if (pid == 0) _exit(child());
    waitpid(pid, &status, 0);
    printf("%s's fork: exit %d; its own: %d\n", (char *)name, WIFEXITED(status) ? WEXITSTATUS(status) : -1, pthread_mutex_unlock(&checking));
    printf("%s's fork behind the library's back: exit %d\n", (char *)name, unknownChild());
    return 0;
}

static void measure(const char *name, pthread_mutex_t *mutex) {
    struct timespec from, to;
    const int rounds = 2000000;
    clock_gettime(CLOCK_MONOTONIC, &from);
    for (int k = 0; k < rounds; k++) {
        pthread_mutex_lock(mutex);
        pthread_mutex_unlock(mutex);
    }
    clock_gettime(CLOCK_MONOTONIC, &to);
    printf("%s: %.1f ns\n", name, ((to.tv_sec - from.tv_sec) * 1e9 + (to.tv_nsec - from.tv_nsec)) / rounds);
}

int main(int argc, char **argv) {
    pthread_t thread, other;
    setUp();
    if (argc > 1 && strcmp(argv[1], "time") == 0) {
        measure("normal", &normal);
        measure("recursive", &recursive);
        measure("error-checking", &checking);
        return 0;
    }
    struct sigaction action;
    memset(&action, 0, sizeof action);
    action.sa_sigaction = called;
    action.sa_flags = SA_SIGINFO;
    sigaction(SIGSYS, &action, 0);
    pthread_create(&thread, 0, add, 0);
    pthread_create(&other, 0, add, 0);
    add(0);
    pthread_join(thread, 0);
    pthread_join(other, 0);
    printf("three threads, one recursive mutex: %s\n", shared == 3 * ROUNDS ? "each addition counted" : "additions lost");
    pthread_mutex_lock(&recursive);
    pthread_mutex_lock(&checking);
    pthread_create(&thread, 0, stranger, 0);
    pthread_join(thread, 0);
    pthread_mutex_unlock(&checking);
    pthread_mutex_unlock(&recursive);
    forks("the first thread");
    pthread_create(&thread, 0, forks, "another thread");
    pthread_join(thread, 0);
    pthread_create(&thread, 0, quietly, "another thread");
    pthread_join(thread, 0);
    fflush(stdout);
    quietly("the first thread");
    return 0;
}

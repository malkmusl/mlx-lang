/* Signals to one thread on brixOS (tools/check_brix_libc.sh), as
   JavaScriptCore's collector uses them (WTF's Thread::suspend and
   Thread::resume, ThreadingPOSIX.cpp): pthread_kill(SIGUSR1) reaches one
   thread, whose handler runs on that thread's own stack, takes its
   registers from the ucontext_t, says so (sem_post) and waits in
   sigsuspend inside the handler until a second pthread_kill resumes it:
     - thousands of suspend and resume cycles of a busy thread, of one
       blocked in a futex (SA_RESTART: the wait goes on after each, no
       EINTR) and of the main thread; each time the handler is on the
       target's stack (pthread_getattr_np's), the ucontext_t's REG_RSP is
       on it too, above the handler's frame, and a suspended thread does
       not move on;
     - SIGUSR1 and SIGUSR2 stay apart (both are brixOS's Event.USER): each
       thread's handler runs as often as each signal was sent to it, with
       its own siginfo (SI_TKILL);
     - a thread blocked in a futex is interrupted by a handler without
       SA_RESTART: the wait says EINTR;
     - masks are per thread: a thread that blocks SIGUSR2 holds it back
       (sigpending) while another takes it at once, and runs it as it
       unblocks it; sigsuspend waits for a handler and gives the mask
       back.
   Prints "signals ok" and exits 0; on a failure, what failed. */
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <semaphore.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/ucontext.h>
#include <unistd.h>

enum { MAIN, BUSY, RESTART, INTERRUPTED, MASKED, SUSPENDER, WORKERS };

struct worker {
    pthread_t thread;
    uintptr_t low, high;          /* its stack (pthread_getattr_np) */
    volatile int suspend_count;   /* WTF's m_suspendCount */
    volatile int registers;       /* its registers were taken (m_platformRegisters) */
    volatile uintptr_t rsp, rip;
    volatile long usr1, usr2;     /* handlers run on it, by signal */
    volatile long bad;            /* a handler saw something wrong on it */
    volatile long work;           /* its own progress */
    volatile long eintr, woken;   /* its futex wait's results */
    volatile int ready;
};

static struct worker workers[WORKERS];
static struct worker *volatile suspend_target;
static sem_t ack;                 /* WTF's globalSemaphoreForSuspendResume */
static volatile int stop;
static volatile int restart_word, interrupted_word, masked_step;
static volatile long stray;
static int failures;

#define CHECK(condition, ...) do { if (!(condition)) { printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static struct worker *me(void) {
    pthread_t self = pthread_self();
    for (int i = 0; i < WORKERS; i++)
        if (workers[i].ready && pthread_equal(workers[i].thread, self)) return &workers[i];
    return 0;
}

static void take_stack(struct worker *w) {
    pthread_attr_t attributes;
    void *base = 0;
    size_t size = 0;
    if (pthread_getattr_np(pthread_self(), &attributes) == 0) {
        pthread_attr_getstack(&attributes, &base, &size);
        pthread_attr_destroy(&attributes);
    }
    w->low = (uintptr_t)base;
    w->high = (uintptr_t)base + size;
    w->thread = pthread_self();
    w->ready = 1;
}

/* Thread::signalHandlerSuspendResume, with checks. */
static void on_usr1(int number, siginfo_t *info, void *context) {
    struct worker *w = me();
    if (!w) { stray++; return; }
    ucontext_t *uc = context;
    if (number != SIGUSR1 || info->si_signo != SIGUSR1 || info->si_code != SI_TKILL) w->bad++;
    w->usr1++;
    struct worker *t = suspend_target;
    if (t != w) return;
    if (t->suspend_count) return;   /* the resume's: sigsuspend below ends */
    char here;
    if ((uintptr_t)&here < t->low || (uintptr_t)&here >= t->high) {
        t->bad++;
        t->registers = 0;
        sem_post(&ack);
        return;
    }
    uintptr_t rsp = (uintptr_t)uc->uc_mcontext.gregs[REG_RSP];
    uintptr_t rip = (uintptr_t)uc->uc_mcontext.gregs[REG_RIP];
    if (rsp < t->low || rsp >= t->high || rsp <= (uintptr_t)&here || rip == 0 || uc->uc_mcontext.fpregs == 0) t->bad++;
    /* The mask it interrupted lets SIGUSR1 in; the handler's blocks it. */
    sigset_t now;
    pthread_sigmask(SIG_BLOCK, 0, &now);
    if (sigismember(&uc->uc_sigmask, SIGUSR1) || !sigismember(&now, SIGUSR1)) t->bad++;
    t->rsp = rsp;
    t->rip = rip;
    t->registers = 1;
    sem_post(&ack);
    sigset_t blocked;
    sigfillset(&blocked);
    sigdelset(&blocked, SIGUSR1);
    sigsuspend(&blocked);
    t->registers = 0;
    sem_post(&ack);
}

static void on_usr2(int number, siginfo_t *info, void *context) {
    struct worker *w = me();
    if (!w) { stray++; return; }
    if (number != SIGUSR2 || info->si_signo != SIGUSR2 || info->si_code != SI_TKILL) w->bad++;
    w->usr2++;
}

/* Thread::suspend and Thread::resume. */
static void suspend(struct worker *t) {
    if (t->suspend_count == 0) {
        suspend_target = t;
        for (;;) {
            if (pthread_kill(t->thread, SIGUSR1) != 0) { failures++; return; }
            sem_wait(&ack);
            if (t->registers) break;
            sched_yield();
        }
    }
    t->suspend_count++;
}

static void resume(struct worker *t) {
    if (t->suspend_count == 1) {
        suspend_target = t;
        if (pthread_kill(t->thread, SIGUSR1) != 0) failures++;
        sem_wait(&ack);
    }
    t->suspend_count--;
}

/* Cycles of suspend and resume; for a thread that moves on, it does not
   while it is suspended. */
static void cycles(struct worker *t, int count, int moving) {
    long before = t->usr1;
    for (int i = 0; i < count; i++) {
        suspend(t);
        suspend(t);   /* nested, as WTF counts */
        long progress = t->work;
        if (moving) {
            sched_yield();
            sched_yield();
            if (t->work != progress) { t->bad++; }
        }
        if (t->rsp < t->low || t->rsp >= t->high) t->bad++;
        resume(t);
        resume(t);
    }
    suspend_target = 0;
    CHECK(t->usr1 - before == 2L * count, "thread %d: %ld SIGUSR1 handlers for %d cycles", (int)(t - workers), t->usr1 - before, count);
}

static long futex(volatile int *word, int operation, int value) {
    return syscall(SYS_futex, word, operation, value, 0, 0, 0);
}

static void *busy(void *argument) {
    struct worker *w = argument;
    take_stack(w);
    while (!stop) {
        w->work++;
        /* A call now and then (interrupted on its way back), and the
           processor to the suspender (QEMU with one). */
        if ((w->work & 4095) == 0) sched_yield();
        else if ((w->work & 255) == 0) getppid();
    }
    return 0;
}

/* Waits in a futex until its word is set; counts what the waits said. */
static void *waiter(void *argument) {
    struct worker *w = argument;
    volatile int *word = w == &workers[RESTART] ? &restart_word : &interrupted_word;
    take_stack(w);
    while (*word == 0) {
        long result = futex(word, FUTEX_WAIT_PRIVATE, 0);
        if (result == 0) w->woken++;
        else if (errno == EINTR) w->eintr++;
        else if (errno != EAGAIN) w->bad++;
    }
    return 0;
}

static void wait_for(volatile int *step, int value) {
    while (*step != value) sched_yield();
}

/* Blocks SIGUSR2 while the main thread sends it one, then unblocks it;
   then waits for it in sigsuspend. */
static void *masked(void *argument) {
    struct worker *w = argument;
    sigset_t usr2, old, now;
    sigemptyset(&usr2);
    sigaddset(&usr2, SIGUSR2);
    pthread_sigmask(SIG_BLOCK, &usr2, &old);
    take_stack(w);
    masked_step = 1;
    wait_for(&masked_step, 2);              /* SIGUSR2 was sent to it */
    sigset_t pending;
    sigemptyset(&pending);
    sigpending(&pending);
    if (!sigismember(&pending, SIGUSR2) || w->usr2 != 0) w->bad++;
    pthread_sigmask(SIG_SETMASK, &old, 0);  /* it runs here */
    if (w->usr2 != 1) w->bad++;
    sigemptyset(&pending);
    sigpending(&pending);
    if (sigismember(&pending, SIGUSR2)) w->bad++;
    /* sigsuspend: SIGUSR2 blocked but in its mask, until its handler. */
    pthread_sigmask(SIG_BLOCK, &usr2, 0);
    masked_step = 3;
    sigset_t open;
    pthread_sigmask(SIG_BLOCK, 0, &open);
    sigdelset(&open, SIGUSR2);
    errno = 0;
    int suspended = sigsuspend(&open);
    if (suspended != -1 || errno != EINTR || w->usr2 != 2) w->bad++;
    pthread_sigmask(SIG_BLOCK, 0, &now);
    if (!sigismember(&now, SIGUSR2)) w->bad++;
    masked_step = 4;
    return 0;
}

/* Suspends and resumes the main thread while it works. */
static void *suspender(void *argument) {
    int count = (int)(intptr_t)argument;
    take_stack(&workers[SUSPENDER]);
    cycles(&workers[MAIN], count, 1);
    stop = 1;
    return 0;
}

static void start(int which, void *(*routine)(void *), void *argument) {
    pthread_t thread;
    if (pthread_create(&thread, 0, routine, argument) != 0) { printf("pthread_create %d failed\n", which); exit(2); }
    while (!workers[which].ready) sched_yield();
}

/* (A later thread may have the joined one's stack and pthread_t.) */
static void join(int which) {
    pthread_join(workers[which].thread, 0);
    workers[which].ready = 0;
}

int main(int argc, char **argv) {
    int count = argc > 1 ? atoi(argv[1]) : 4000;
    if (count < 1) count = 1;
    sem_init(&ack, 0, 0);

    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = on_usr1;
    action.sa_flags = SA_RESTART | SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    sigaddset(&action.sa_mask, SIGUSR1);
    if (sigaction(SIGUSR1, &action, 0) != 0) { printf("sigaction SIGUSR1 failed\n"); return 2; }
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = on_usr2;
    action.sa_flags = SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGUSR2, &action, 0) != 0) { printf("sigaction SIGUSR2 failed\n"); return 2; }
    struct sigaction back;
    sigaction(SIGUSR1, 0, &back);
    CHECK(back.sa_sigaction == on_usr1 && (back.sa_flags & SA_RESTART) && sigismember(&back.sa_mask, SIGUSR1), "sigaction does not give SIGUSR1's action back");

    /* A busy thread. */
    start(BUSY, busy, &workers[BUSY]);
    cycles(&workers[BUSY], count, 1);
    CHECK(workers[BUSY].bad == 0, "busy thread: %ld wrong (stack, registers, mask, or it moved while suspended)", workers[BUSY].bad);
    printf("suspend and resume: busy thread ok\n");

    /* SIGUSR1 and SIGUSR2 apart. */
    long usr1 = workers[BUSY].usr1, usr2 = workers[BUSY].usr2;
    for (int i = 0; i < 200; i++) {
        pthread_kill(workers[BUSY].thread, (i & 1) ? SIGUSR1 : SIGUSR2);
        while (workers[BUSY].usr1 + workers[BUSY].usr2 - usr1 - usr2 < i + 1) sched_yield();
    }
    CHECK(workers[BUSY].usr1 - usr1 == 100 && workers[BUSY].usr2 - usr2 == 100, "SIGUSR1 and SIGUSR2: %ld and %ld handlers for 100 each", workers[BUSY].usr1 - usr1, workers[BUSY].usr2 - usr2);
    printf("SIGUSR1 and SIGUSR2 apart ok\n");

    /* A thread blocked in a futex, SA_RESTART: its wait goes on. */
    start(RESTART, waiter, &workers[RESTART]);
    usleep(2000);
    cycles(&workers[RESTART], count / 2, 0);
    restart_word = 1;
    futex(&restart_word, FUTEX_WAKE_PRIVATE, 1);
    join(RESTART);
    CHECK(workers[RESTART].bad == 0 && workers[RESTART].eintr == 0 && workers[RESTART].woken <= 1, "futex with SA_RESTART: %ld wrong, %ld EINTR, %ld woken", workers[RESTART].bad, workers[RESTART].eintr, workers[RESTART].woken);
    printf("suspend and resume: thread in a futex ok\n");

    /* A thread blocked in a futex, no SA_RESTART: EINTR. */
    start(INTERRUPTED, waiter, &workers[INTERRUPTED]);
    for (int i = 0; i < 100; i++) {
        usleep(1000);
        pthread_kill(workers[INTERRUPTED].thread, SIGUSR2);
        while (workers[INTERRUPTED].usr2 < i + 1) sched_yield();
        for (int k = 0; k < 1000 && workers[INTERRUPTED].eintr < i + 1; k++) sched_yield();
    }
    interrupted_word = 1;
    futex(&interrupted_word, FUTEX_WAKE_PRIVATE, 1);
    join(INTERRUPTED);
    CHECK(workers[INTERRUPTED].usr2 == 100 && workers[INTERRUPTED].eintr == 100 && workers[INTERRUPTED].bad == 0, "futex without SA_RESTART: %ld handlers, %ld EINTR for 100", workers[INTERRUPTED].usr2, workers[INTERRUPTED].eintr);
    printf("a futex wait interrupted ok\n");

    /* Masks a thread's own. */
    start(MASKED, masked, &workers[MASKED]);
    wait_for(&masked_step, 1);
    usr2 = workers[BUSY].usr2;
    pthread_kill(workers[MASKED].thread, SIGUSR2);
    pthread_kill(workers[BUSY].thread, SIGUSR2);
    while (workers[BUSY].usr2 == usr2) sched_yield();
    usleep(2000);
    CHECK(workers[MASKED].usr2 == 0, "a thread that blocks SIGUSR2 ran its handler");
    masked_step = 2;
    wait_for(&masked_step, 3);
    usleep(2000);
    pthread_kill(workers[MASKED].thread, SIGUSR2);
    wait_for(&masked_step, 4);
    join(MASKED);
    CHECK(workers[MASKED].bad == 0 && workers[MASKED].usr2 == 2, "per-thread masks: %ld wrong, %ld handlers", workers[MASKED].bad, workers[MASKED].usr2);
    printf("masks per thread, sigpending and sigsuspend ok\n");

    /* The main thread, suspended from another. */
    take_stack(&workers[MAIN]);
    stop = 0;
    pthread_t other;
    pthread_create(&other, 0, suspender, (void *)(intptr_t)(count / 4 + 1));
    while (!stop) {
        workers[MAIN].work++;
        if ((workers[MAIN].work & 4095) == 0) sched_yield();
    }
    pthread_join(other, 0);
    CHECK(workers[MAIN].bad == 0, "main thread: %ld wrong", workers[MAIN].bad);
    printf("suspend and resume: main thread ok\n");

    stop = 1;
    join(BUSY);
    CHECK(stray == 0, "%ld handlers on no thread of the test", stray);
    for (int i = 0; i < WORKERS; i++) CHECK(workers[i].bad == 0, "thread %d: %ld wrong", i, workers[i].bad);
    if (failures) return 1;
    printf("signals ok\n");
    return 0;
}

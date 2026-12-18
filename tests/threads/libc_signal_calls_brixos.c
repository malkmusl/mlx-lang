/* What a signal sent to one thread does to the call that thread waits in,
   and to a process that branches or ends by one, as on Linux
   (tools/check_brix_libc.sh, beside libc_signals_brixos.c):
     - a read of an empty pipe, and a futex wait, are not ended by a
       signal the thread blocks nor by one it ignores (SIG_IGN): the read
       goes on and returns the byte written later, the wait the wake;
     - a handler with SA_RESTART: the read goes on after the handler
       (without SA_RESTART Linux says EINTR; brixOS's std makes a read
       anew after any upcall, so that is not looked at);
     - a wait for a child (waitpid) through a handler: made anew after
       one with SA_RESTART (SIGUSR1's, and SIGCHLD's as the child ends),
       EINTR after one without (SIGUSR2's), as Linux's wait4;
     - a handler that forks: the child returns from the handler (on
       brixOS: from the upcall of an event sent to its thread) and goes
       on, as the parent does;
     - a process that ends by a signal's default: its parent's wait says
       that signal (WTERMSIG), SIGUSR2 and SIGABRT too, which brixOS sends
       as the same kind of event (user) with the number as the detail
       (abort: or exit 128 + 6, when a crash report took it);
     - a processor's fault comes to its own signal's handler, not to
       SIGSEGV's: ud2 to SIGILL's, a division by zero to SIGFPE's, int3
       to SIGTRAP's (on brixOS all of them the fault event, its detail
       the exception, as the kernel's Linux layer has them: a handler of
       SIGILL alone claims the fault); kill of SIGBUS to its handler as
       a sent signal (si_code SI_USER).
   Prints "signal calls ok" and exits 0; on a failure, what failed.
   csigcalls fpe-segv: a SIGFPE handler set (on brixOS it takes the fault
   event, SIGSEGV's kind too), then a store through address 0: SIGSEGV,
   which has no handler, is the C library's crash report (std.crash), as
   on Linux, and the program ends with 139. */
#include <errno.h>
#include <linux/futex.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/ucontext.h>
#include <sys/wait.h>
#include <unistd.h>

static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { printf(__VA_ARGS__); printf("\n"); failures++; } } while (0)

static volatile long usr1, usr2, hups, chlds;
static volatile int forked_child;

static void on_usr1(int number) { (void)number; usr1++; }
static void on_usr2(int number) { (void)number; usr2++; }

/* A processor's fault: the signal and si_code its handler got. ud2 and
   idivl %ecx are two bytes long: the handler steps over them; int3 traps
   past itself. */
static volatile int fault_signal, fault_code;

static void on_processor_fault(int number, siginfo_t *info, void *context) {
    ucontext_t *uc = context;
    fault_signal = number;
    fault_code = info->si_code;
    if (number == SIGILL || number == SIGFPE) uc->uc_mcontext.gregs[REG_RIP] += 2;
}

static void on_fault_elsewhere(int number) {
    static const char line[] = "a processor's fault came to SIGSEGV's handler\n";
    (void)number;
    if (write(1, line, sizeof line - 1) < 0) _exit(10);
    _exit(9);
}

static void divide_by_zero(void) {
    __asm__ volatile("xorl %%ecx, %%ecx\n\tmovl $1, %%eax\n\txorl %%edx, %%edx\n\tidivl %%ecx" ::: "eax", "ecx", "edx", "cc");
}
static void on_chld(int number) { (void)number; chlds++; }

/* A reader of a pipe; its result. */
struct reader {
    int pipe[2];
    int block;            /* the signal it blocks (0: none) */
    volatile int started;
    volatile long result;
    volatile int error;
    volatile int done;
    int futex;            /* a futex wait instead of the read */
    volatile int word;
    pthread_t thread;
};

static void *read_one(void *argument) {
    struct reader *r = argument;
    if (r->block) {
        sigset_t set;
        sigemptyset(&set);
        sigaddset(&set, r->block);
        pthread_sigmask(SIG_BLOCK, &set, 0);
    }
    char byte = 0;
    r->started = 1;
    long got = r->futex ? syscall(SYS_futex, &r->word, FUTEX_WAIT_PRIVATE, 0, 0, 0, 0) : read(r->pipe[0], &byte, 1);
    /* (Woken, or the word changed before the wait was made anew.) */
    if (r->futex && (got == 0 || errno == EAGAIN)) got = 1;
    r->error = got < 0 ? errno : 0;
    r->result = got;
    r->done = 1;
    if (r->block) {
        /* What it held back runs as it lets it in. */
        sigset_t set;
        sigemptyset(&set);
        sigaddset(&set, r->block);
        pthread_sigmask(SIG_UNBLOCK, &set, 0);
    }
    return 0;
}

/* The reader started and in its read, `signal` sent to it, `before` the
   handlers' count to see grow (0: none runs), then a byte written. */
static void reading(struct reader *r, int futex, int block, int signal, volatile long *count) {
    memset(r, 0, sizeof(*r));
    r->futex = futex;
    r->block = block;
    if (pipe(r->pipe) != 0) { printf("pipe failed\n"); exit(2); }
    pthread_create(&r->thread, 0, read_one, r);
    while (!r->started) sched_yield();
    usleep(20000);   /* in its read */
    long before = count ? *count : 0;
    pthread_kill(r->thread, signal);
    if (count && !block) {
        for (int i = 0; i < 100000 && *count == before; i++) sched_yield();
    } else {
        usleep(20000);
    }
    if (!r->done && futex) {
        r->word = 1;
        syscall(SYS_futex, &r->word, FUTEX_WAKE_PRIVATE, 1, 0, 0, 0);
    } else if (!r->done) {
        char byte = 'x';
        if (write(r->pipe[1], &byte, 1) != 1) { printf("write failed\n"); exit(2); }
    }
    pthread_join(r->thread, 0);
    close(r->pipe[0]);
    close(r->pipe[1]);
}

static void on_usr1_forking(int number) {
    (void)number;
    usr1++;
    pid_t child = fork();
    if (child == 0) forked_child = 1;
    else forked_child = child;
}

static void on_fpe(int number) { (void)number; _exit(12); }

static int fpe_then_segv(void) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = on_fpe;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGFPE, &action, 0) != 0) return 2;
    *(volatile int *)0 = 7;
    return 3;
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "fpe-segv") == 0) return fpe_then_segv();
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = on_usr1;
    action.sa_flags = SA_RESTART;
    sigemptyset(&action.sa_mask);
    sigaction(SIGUSR1, &action, 0);
    action.sa_handler = on_usr2;
    action.sa_flags = 0;
    sigaction(SIGUSR2, &action, 0);
    action.sa_handler = SIG_IGN;
    sigaction(SIGHUP, &action, 0);

    struct reader r;
    for (int futex = 0; futex < 2; futex++) {
        const char *what = futex ? "a futex wait" : "a read";
        /* Blocked: the call goes on, the handler runs once it is let in. */
        long before = usr2;
        reading(&r, futex, SIGUSR2, SIGUSR2, &usr2);
        CHECK(r.result == 1, "%s in a thread that blocks the signal: %ld (errno %d)", what, r.result, r.error);
        CHECK(usr2 == before + 1, "%s: the blocked signal's handler ran %ld times after it was let in", what, usr2 - before);
        printf("a blocked signal does not end %s ok\n", what);

        /* Ignored. */
        reading(&r, futex, 0, SIGHUP, 0);
        CHECK(r.result == 1, "%s in a thread sent an ignored signal: %ld (errno %d)", what, r.result, r.error);
        printf("an ignored signal does not end %s ok\n", what);

        /* SA_RESTART. */
        before = usr1;
        reading(&r, futex, 0, SIGUSR1, &usr1);
        CHECK(usr1 == before + 1, "%s, SA_RESTART: the handler ran %ld times", what, usr1 - before);
        CHECK(r.result == 1, "%s whose handler has SA_RESTART: %ld (errno %d)", what, r.result, r.error);
        printf("SA_RESTART makes %s anew ok\n", what);
    }

    /* A wait for a child through handlers: SIGUSR1's and SIGCHLD's have
       SA_RESTART, SIGUSR2's not. */
    action.sa_handler = on_chld;
    action.sa_flags = SA_RESTART;
    sigaction(SIGCHLD, &action, 0);
    pid_t parent = getpid();
    pid_t child = fork();
    if (child == 0) {
        usleep(100000);
        kill(parent, SIGUSR1);
        usleep(100000);
        _exit(5);
    }
    long before = usr1;
    int status = 0;
    errno = 0;
    pid_t waited = waitpid(child, &status, 0);
    int error = errno;
    for (int i = 0; i < 1000 && chlds == 0; i++) usleep(1000);
    CHECK(waited == child && WIFEXITED(status) && WEXITSTATUS(status) == 5, "a wait for a child through SA_RESTART handlers: %d (errno %d), status 0x%x", (int)waited, error, status);
    CHECK(usr1 == before + 1 && chlds >= 1, "a wait for a child: SIGUSR1's handler ran %ld times, SIGCHLD's %ld", usr1 - before, chlds);
    printf("SA_RESTART makes a wait for a child anew ok\n");
    child = fork();
    if (child == 0) {
        usleep(100000);
        kill(parent, SIGUSR2);
        usleep(300000);
        _exit(6);
    }
    errno = 0;
    waited = waitpid(child, &status, 0);
    error = errno;
    CHECK(waited == -1 && error == EINTR, "a wait for a child through a handler without SA_RESTART: %d (errno %d)", (int)waited, error);
    status = 0;
    waited = waitpid(child, &status, 0);
    CHECK(waited == child && WIFEXITED(status) && WEXITSTATUS(status) == 6, "the wait for that child again: %d, status 0x%x", (int)waited, status);
    printf("a wait for a child through a handler without SA_RESTART says EINTR ok\n");

    /* A handler that forks: the child goes on past the handler. */
    action.sa_handler = on_usr1_forking;
    action.sa_flags = SA_RESTART;
    sigaction(SIGUSR1, &action, 0);
    raise(SIGUSR1);
    if (forked_child == 1) _exit(7);
    status = 0;
    waited = forked_child > 0 ? waitpid(forked_child, &status, 0) : -1;
    CHECK(waited == forked_child && WIFEXITED(status) && WEXITSTATUS(status) == 7, "a child forked in a handler: wait %d, status 0x%x (exited %d with %d)", (int)waited, status, WIFEXITED(status), WEXITSTATUS(status));
    printf("a handler that forks returns in the child ok\n");

    /* Ended by a signal's default: the parent's wait says which. */
    int signals[3] = { SIGUSR2, SIGABRT, SIGTERM };
    for (int i = 0; i < 3; i++) {
        child = fork();
        if (child == 0) {
            action.sa_handler = SIG_DFL;
            action.sa_flags = 0;
            sigaction(SIGUSR1, &action, 0);
            sigaction(SIGUSR2, &action, 0);
            if (signals[i] == SIGABRT) abort();
            raise(signals[i]);
            _exit(9);
        }
        status = 0;
        waited = waitpid(child, &status, 0);
        /* (abort: mlxlibc's crash report may end it with 128 + 6.) */
        int said = WIFSIGNALED(status) ? WTERMSIG(status) : signals[i] == SIGABRT && WIFEXITED(status) && WEXITSTATUS(status) == 128 + SIGABRT ? SIGABRT : 0;
        CHECK(waited == child && said == signals[i], "a child ended by signal %d: wait %d, status 0x%x (signaled %d by %d)", signals[i], (int)waited, status, WIFSIGNALED(status), WTERMSIG(status));
    }
    printf("a child's end by a signal says the signal ok\n");

    /* A processor's fault: its own signal's handler (SIGSEGV's would end
       the program). */
    struct sigaction fault_action;
    memset(&fault_action, 0, sizeof(fault_action));
    fault_action.sa_sigaction = on_processor_fault;
    fault_action.sa_flags = SA_SIGINFO;
    sigemptyset(&fault_action.sa_mask);
    int processor_faults[4] = { SIGILL, SIGFPE, SIGTRAP, SIGBUS };
    for (int i = 0; i < 4; i++) sigaction(processor_faults[i], &fault_action, 0);
    action.sa_handler = on_fault_elsewhere;
    action.sa_flags = 0;
    sigaction(SIGSEGV, &action, 0);
    fault_signal = 0;
    __asm__ volatile("ud2");
    CHECK(fault_signal == SIGILL && fault_code > 0, "ud2: signal %d, si_code %d (SIGILL from the processor)", fault_signal, fault_code);
    fault_signal = 0;
    divide_by_zero();
    CHECK(fault_signal == SIGFPE && fault_code > 0, "a division by zero: signal %d, si_code %d (SIGFPE from the processor)", fault_signal, fault_code);
    fault_signal = 0;
    __asm__ volatile("int3");
    CHECK(fault_signal == SIGTRAP && fault_code > 0, "int3: signal %d, si_code %d (SIGTRAP from the processor)", fault_signal, fault_code);
    fault_signal = 0;
    kill(getpid(), SIGBUS);
    for (int i = 0; i < 1000 && fault_signal == 0; i++) usleep(1000);
    CHECK(fault_signal == SIGBUS && fault_code == SI_USER, "kill of SIGBUS: signal %d, si_code %d (SIGBUS sent)", fault_signal, fault_code);
    action.sa_handler = SIG_DFL;
    for (int i = 0; i < 4; i++) sigaction(processor_faults[i], &action, 0);
    sigaction(SIGSEGV, &action, 0);
    printf("a processor's fault comes to its own signal's handler ok\n");

    if (failures) return 1;
    printf("signal calls ok\n");
    return 0;
}

/* tools/check_brix_crash.sh: a C program on mlxlibc whose thread runs its
   stack out, which leaves the stack pointer in the guard below it: the
   report must not read there. With an argument the program has a handler
   of its own in front of mlxlibc's, as JavaScriptCore has (SIGSEGV is
   blocked while it runs: a fault in the report would end the program
   without a word). */
#include <pthread.h>
#include <signal.h>
#include <string.h>

static struct sigaction before;

static void chain(int number, siginfo_t *info, void *context) { before.sa_sigaction(number, info, context); }

static long deeper(long depth) {
    volatile long padding[64];
    padding[depth % 64] = depth;
    return deeper(depth + 1) + padding[depth % 64];
}

static void *worker(void *argument) { return (void *)deeper((long)argument); }

int main(int argc, char **argv) {
    pthread_t thread;
    (void)argv;
    if (argc > 1) {
        struct sigaction action;
        memset(&action, 0, sizeof action);
        action.sa_sigaction = chain;
        action.sa_flags = SA_SIGINFO;
        if (sigaction(SIGSEGV, &action, &before) != 0) return 2;
    }
    if (pthread_create(&thread, 0, worker, 0) != 0) return 3;
    pthread_join(thread, 0);
    return 4;
}

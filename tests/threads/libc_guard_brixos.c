/* A pthread stack overflow must fault in the guard, before its neighbor. */
#include <pthread.h>
#include <signal.h>
#include <stdio.h>

static char *guard;
static volatile int in_guard;
static volatile int neighbor_intact;

static void fault(int signal_number, siginfo_t *info, void *context) {
    char *address = info->si_addr;
    (void)context;
    in_guard = guard != 0 && signal_number == SIGSEGV && address >= guard && address < guard + 4096;
    neighbor_intact = guard != 0 && guard[-1] == 97;
    pthread_exit((void *)1);
}

static int descend(int depth) {
    volatile char page[4096];
    page[0] = (char)depth;
    return descend(depth + 1) + page[0];
}

static void *worker(void *argument) {
    pthread_attr_t attributes;
    void *stack;
    size_t size;
    (void)argument;
    if (pthread_getattr_np(pthread_self(), &attributes) != 0) return (void *)2;
    if (pthread_attr_getstack(&attributes, &stack, &size) != 0) return (void *)3;
    guard = (char *)stack - 4096;
    guard[-1] = 97;
    return (void *)(long)descend(1);
}

int main(void) {
    struct sigaction action = {0};
    action.sa_sigaction = fault;
    action.sa_flags = SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGSEGV, &action, 0) != 0) return 1;
    pthread_attr_t attributes;
    pthread_t thread;
    void *result = 0;
    if (pthread_attr_init(&attributes) != 0) return 2;
    if (pthread_attr_setstacksize(&attributes, 524288) != 0) return 3;
    if (pthread_create(&thread, &attributes, worker, 0) != 0) return 4;
    if (pthread_join(thread, &result) != 0) return 5;
    if (result != (void *)1) return 6;
    if (!in_guard) return 7;
    if (!neighbor_intact) return 8;
    puts("pthread stack guard ok");
    return 0;
}

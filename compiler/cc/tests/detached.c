// Detached threads, 64 at a time ending together, for twelve rounds:
// their stacks are given back or reused, so the address space stays
// where the first rounds left it. (mlxlibc kept 32 finished stacks for
// reuse and dropped the rest without unmapping them: some 1.3 GiB more
// every five rounds.)
#include <pthread.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static volatile int running;

static void sleepFor(long microseconds) {
    struct timespec t = {0, microseconds * 1000};
    nanosleep(&t, 0);
}

static void *work(void *unused) {
    (void)unused;
    sleepFor(20000);
    __atomic_sub_fetch(&running, 1, __ATOMIC_SEQ_CST);
    return 0;
}

// VmSize, in MiB.
static long mapped(void) {
    FILE *status = fopen("/proc/self/status", "r");
    char line[256];
    long size = 0;
    if (!status) return -1;
    while (fgets(line, sizeof line, status))
        if (!strncmp(line, "VmSize:", 7)) sscanf(line + 7, "%ld", &size);
    fclose(status);
    return size / 1024;
}

int main(void) {
    pthread_attr_t attributes;
    pthread_attr_init(&attributes);
    pthread_attr_setdetachstate(&attributes, PTHREAD_CREATE_DETACHED);
    long settled = 0;
    for (int round = 0; round < 12; round++) {
        running = 64;
        for (int i = 0; i < 64; i++) {
            pthread_t thread;
            if (pthread_create(&thread, &attributes, work, 0)) { printf("pthread_create failed\n"); return 1; }
        }
        while (running) sleepFor(1000);
        sleepFor(50000);
        if (round == 1) settled = mapped();
    }
    long grown = mapped() - settled;
    printf("address space after ten more rounds: %s\n", grown < 128 ? "the same" : "grown");
    if (grown >= 128) printf("(%ld MiB more)\n", grown);
    return 0;
}

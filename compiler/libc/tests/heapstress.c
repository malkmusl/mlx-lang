// malloc under threads that come and go: every block is filled with a
// pattern of its own, over all the bytes malloc_usable_size says it has, and
// looked at whenever it is touched again; blocks go from thread to thread
// and are freed by others than took them; threads end with blocks kept,
// some after a key's destructor took and freed more; children are made
// while all this goes on and use the heap they were given, the blocks of
// threads they do not have included.
//   heapstress [SECONDS [THREADS]]     (on glibc and under libmlxc.so.1)
#define _GNU_SOURCE
#include <malloc.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

typedef struct { uint64_t size, seed; } Head;   // what a block of 32 bytes and more begins with

static void bad(const char *what, uint64_t a, uint64_t b) { printf("wrong: %s (%lu, %lu)\n", what, (unsigned long)a, (unsigned long)b); fflush(stdout); _exit(1); }
static uint64_t next(uint64_t *s) { *s ^= *s << 13; *s ^= *s >> 7; *s ^= *s << 17; return *s; }
static uint64_t word(uint64_t seed, uint64_t i) { return (seed + i) * 0x9E3779B97F4A7C15u; }

// All words up to 64 KiB, of longer blocks one in 61 and the last ones.
static uint64_t step(uint64_t words, uint64_t i) { return words <= 8192 || i < 1024 || i + 128 >= words ? 1 : i + 61 + 128 > words ? words - 128 - i : 61; }
static void fill(char *block, uint64_t seed) {
    uint64_t size = malloc_usable_size(block), words = size / 8;
    Head *h = (Head *)block; h->size = size; h->seed = seed;
    for (uint64_t i = 2; i < words; i += step(words, i)) ((uint64_t *)block)[i] = word(seed, i);
}
static void check(char *block, uint64_t upto, const char *when) {
    Head h = *(Head *)block; uint64_t words = h.size / 8;
    if (upto == 0 && malloc_usable_size(block) != h.size) bad(when, malloc_usable_size(block), h.size);
    for (uint64_t i = 2; i < words && (upto == 0 || i < upto / 8); i += step(words, i))
        if (((uint64_t *)block)[i] != word(h.seed, i)) bad(when, h.size, i);
}

static size_t someSize(uint64_t r) {
    if (r % 512 == 0) return (r >> 9) % 6000000;
    switch (r % 32) {
    case 1: case 2: return (r >> 8) % 300000;
    case 3: case 4: case 5: return (r >> 8) % 40000;
    case 6: case 7: case 8: case 9: return (r >> 8) % 3000;
    default: return (r >> 8) % 400;
    }
}
static char *take(uint64_t *s) {
    uint64_t r = next(s); size_t size = someSize(r) + 32; char *block;
    switch (r >> 60) {
    case 0: case 1:
        block = calloc(1, size); if (!block) bad("calloc", size, 0);
        for (uint64_t i = 0; i < size / 8; i += step(size / 8, i)) if (((uint64_t *)block)[i]) bad("calloc's bytes", size, i);
        break;
    case 2: { void *p; size_t align = (size_t)8 << (r >> 50) % 15; if (posix_memalign(&p, align, size) || (uintptr_t)p % align) bad("posix_memalign", align, size); block = p; break; }
    default: block = malloc(size);
    }
    if (!block || (uintptr_t)block % 16) bad("malloc", size, (uintptr_t)block);
    fill(block, next(s));
    return block;
}

enum { PLACES = 512, OWN = 300 };
static char *shared[PLACES];
static volatile int stop;
static uint64_t started, ended, steps, children;
static pthread_key_t atEnd;

// A thread's last blocks: taken, freed and left to others when its other
// keys are gone already, twice over.
static void ending(void *left) {
    uint64_t s = (uintptr_t)left * 77 + 13; char *some[20];
    for (int i = 0; i < 20; i++) some[i] = take(&s);
    for (int i = 0; i < 20; i++) { check(some[i], 0, "a block of a destructor"); free(some[i]); }
    if ((uintptr_t)left % 4 > 1) pthread_setspecific(atEnd, (void *)((uintptr_t)left - 1));
}

static void live(uint64_t seed, uint64_t rounds) {
    uint64_t s = seed * 0x9E3779B97F4A7C15u + 1; char *own[OWN] = { 0 };
    for (uint64_t n = 0; n < rounds && !stop; n++) {
        uint64_t r = next(&s); int k = r % OWN;
        if (!own[k]) { own[k] = take(&s); continue; }
        switch ((r >> 32) % 8) {
        case 0: case 1: case 2: { char *theirs = __atomic_exchange_n(&shared[(r >> 16) % PLACES], own[k], __ATOMIC_ACQ_REL); own[k] = theirs; if (theirs) check(theirs, 0, "a block of another thread"); break; }
        case 3: {
            uint64_t had = ((Head *)own[k])->size; size_t size = someSize(next(&s)) + 32; check(own[k], 0, "a block");
            char *moved = realloc(own[k], size); if (!moved) bad("realloc", had, size);
            check(moved, size < had ? size & ~(size_t)7 : had, "realloc's bytes"); fill(moved, r); own[k] = moved; break; }
        default: check(own[k], 0, "a block"); free(own[k]); own[k] = 0;
        }
        if (r >> 50 == 0) malloc_trim(0);
    }
    for (int k = 0; k < OWN; k++) if (own[k]) { check(own[k], 0, "a thread's last blocks"); free(own[k]); }
    __atomic_add_fetch(&steps, rounds, __ATOMIC_RELAXED);
}

static void *work(void *given) {
    uint64_t seed = (uintptr_t)given;
    pthread_setspecific(atEnd, given);
    __atomic_add_fetch(&started, 1, __ATOMIC_RELAXED);
    // Most live for a moment only.
    live(seed, seed % 64 ? 20 + seed % 700 : 30000);
    __atomic_add_fetch(&ended, 1, __ATOMIC_RELEASE);
    if (seed % 3 == 0) pthread_exit(0);
    return 0;
}

static void child(uint64_t seed) {
    alarm(60);
    stop = 0;
    for (int i = 0; i < PLACES; i++) { char *block = shared[i]; if (block) { check(block, 0, "a child's copy of a block"); free(block); } shared[i] = 0; }
    live(seed, 3000);
    _exit(0);
}

// (By the system call too, which mlxlibc's syscall knows for a fork. glibc
// does not: its child has the heap as the other threads left it.)
extern const char *mlxlibc_version(void) __attribute__((weak));
static pid_t branch(void) {
    if (!mlxlibc_version || children % 3 == 0) return fork();
    return (pid_t)(children % 3 == 1 ? syscall(SYS_fork) : syscall(SYS_clone, SIGCHLD, 0, 0, 0, 0));
}

int main(int count, char **arguments) {
    int seconds = count > 1 ? atoi(arguments[1]) : 5, threads = count > 2 ? atoi(arguments[2]) : 8;
    if (threads < 1 || threads > 64) threads = 8;
    pthread_key_create(&atEnd, ending);
    struct timespec from, now; clock_gettime(CLOCK_MONOTONIC, &from);
    pthread_t running[64]; int there[64] = { 0 }; uint64_t seed = 1, detached = 0;
    pid_t made = 0;
    do {
        for (int i = 0; i < threads; i++) {
            if (there[i]) { void *result; if (pthread_tryjoin_np(running[i], &result)) continue; there[i] = 0; }
            // (Now and then one that nobody joins.)
            if (++seed % 16 == 5 && seed - detached > 40) {
                detached = seed; pthread_attr_t a; pthread_attr_init(&a); pthread_attr_setdetachstate(&a, PTHREAD_CREATE_DETACHED); pthread_t t;
                if (pthread_create(&t, &a, work, (void *)(uintptr_t)seed)) bad("pthread_create", seed, 0);
                pthread_attr_destroy(&a); seed++;
            }
            if (pthread_create(&running[i], 0, work, (void *)(uintptr_t)seed)) bad("pthread_create", seed, 0);
            there[i] = 1;
        }
        // One child at a time beside them.
        int status = 0;
        if (made && waitpid(made, &status, WNOHANG) == made) { if (status) bad("a child of fork", status, children); made = 0; }
        if (!made) { if ((made = branch()) == 0) child(seed); if (made < 0) bad("fork", children, 0); children++; }
        struct timespec moment = { 0, 300000 }; nanosleep(&moment, 0);
        clock_gettime(CLOCK_MONOTONIC, &now);
    } while (now.tv_sec - from.tv_sec < seconds);
    stop = 1;
    for (int i = 0; i < threads; i++) if (there[i]) pthread_join(running[i], 0);
    if (made) { int status = 0; waitpid(made, &status, 0); if (status) bad("a child of fork", status, 0); }
    while (__atomic_load_n(&ended, __ATOMIC_ACQUIRE) != __atomic_load_n(&started, __ATOMIC_ACQUIRE)) usleep(1000);
    for (int i = 0; i < PLACES; i++) if (shared[i]) { check(shared[i], 0, "a block left over"); free(shared[i]); }
    printf("heapstress: %d threads at a time, every block kept its bytes\n", threads);
    struct rusage used; getrusage(RUSAGE_SELF, &used);
    fprintf(stderr, "%lu threads, %lu children, %lu thousand steps, at most %ld MiB\n", (unsigned long)started, (unsigned long)children, (unsigned long)steps / 1000, used.ru_maxrss / 1024);
    return 0;
}

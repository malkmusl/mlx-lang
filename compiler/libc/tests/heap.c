// malloc and its family: every block keeps what is written in it while the
// others come and go, at every size and alignment, from several threads that
// free each other's blocks and end, across fork, and the memory goes back; a
// block freed twice ends the program.
//   heap [THREADS]     (the same on glibc and under libmlxc.so.1, but for
//                      the mistakes, which only a run with THREADS makes)
#define _GNU_SOURCE
#include <errno.h>
#include <malloc.h>
#include <pthread.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <unistd.h>

static void bad(const char *what, size_t a, size_t b) { printf("wrong: %s (%zu, %zu)\n", what, a, b); exit(1); }

typedef struct { unsigned char *at; size_t size; unsigned char mark; } Block;
static uint64_t next(uint64_t *s) { *s ^= *s << 13; *s ^= *s >> 7; *s ^= *s << 17; return *s; }

// The first and last 64 bytes and one in 97 between: a block's own.
static void fill(Block *b) {
    for (size_t i = 0; i < b->size && i < 64; i++) b->at[i] = b->mark ^ i, b->at[b->size - 1 - i] = b->mark ^ i ^ 0x55 ^ (b->size < 128 ? b->at[b->size - 1 - i] * 0 : 0);
    for (size_t i = 64; i + 64 < b->size; i += 97) b->at[i] = b->mark + i;
}
static void check(Block *b, size_t size) {
    if (b->size >= 128) {
        for (size_t i = 0; i < 64 && i < size; i++) if (b->at[i] != (unsigned char)(b->mark ^ i)) bad("a block's first bytes", b->size, i);
        if (size == b->size) for (size_t i = 0; i < 64; i++) if (b->at[size - 1 - i] != (unsigned char)(b->mark ^ i ^ 0x55)) bad("a block's last bytes", b->size, i);
        for (size_t i = 64; i + 64 < b->size && i < size; i += 97) if (b->at[i] != (unsigned char)(b->mark + i)) bad("a block's middle", b->size, i);
    } else {
        unsigned char want[128]; Block w = { want, b->size, b->mark }; fill(&w);
        if (memcmp(want, b->at, size < b->size ? size : b->size)) bad("a small block", b->size, size);
    }
}
static size_t someSize(uint64_t r) {
    switch (r % 16) {
    case 0: return (r >> 8) % 3000000;
    case 1: return (r >> 8) % 300000;
    case 2: case 3: return (r >> 8) % 40000;
    case 4: case 5: case 6: return (r >> 8) % 3000;
    default: return (r >> 8) % 200;
    }
}

enum { SLOTS = 600, SHARED = 64 };
static Block shared[SHARED];
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

static void *work(void *seed) {
    uint64_t s = (uintptr_t)seed * 0x9E3779B97F4A7C15u + 1;
    Block *held = calloc(SLOTS, sizeof *held);
    size_t bytes = 0;
    for (int round = 0; round < 60000; round++) {
        uint64_t r = next(&s);
        Block *b = &held[r % SLOTS];
        if (b->at) {
            check(b, b->size);
            if ((r >> 40) % 4 == 0) {
                size_t size = someSize(next(&s)) + 1; unsigned char *moved = realloc(b->at, size);
                if (!moved) bad("realloc", b->size, size);
                bytes += size - b->size; b->at = moved;
                check(b, size < b->size ? size : b->size);
                b->size = size; fill(b);
            } else if ((r >> 40) % 4 == 1) {
                // Another thread's to free, or one of another's.
                Block t; pthread_mutex_lock(&lock); t = shared[(r >> 20) % SHARED]; shared[(r >> 20) % SHARED] = *b; pthread_mutex_unlock(&lock);
                bytes -= b->size; b->at = 0;
                if (t.at) { check(&t, t.size); free(t.at); }
            } else { free(b->at); bytes -= b->size; b->at = 0; }
            continue;
        }
        size_t size = bytes > 40000000 ? 40 : someSize(next(&s)) + 1; unsigned how = (r >> 32) % 8;
        if (how == 0) {
            b->at = calloc(size, 1);
            for (size_t i = 0; i < size; i++) if (b->at[i]) bad("calloc", size, i);
        } else if (how == 1) {
            size_t align = (size_t)8 << (r >> 36) % 18; void *p = 0;
            if (posix_memalign(&p, align, size) || (uintptr_t)p % align) bad("posix_memalign", align, size);
            b->at = p;
        } else b->at = malloc(size);
        if (!b->at || (uintptr_t)b->at % 16) bad("malloc", size, (uintptr_t)b->at);
        if (malloc_usable_size(b->at) < size) bad("malloc_usable_size", size, malloc_usable_size(b->at));
        b->size = size; b->mark = r >> 48; bytes += size; fill(b);
    }
    for (int i = 0; i < SLOTS; i++) if (held[i].at) { check(&held[i], held[i].size); free(held[i].at); }
    free(held);
    return 0;
}

static size_t resident(void) { size_t a = 0, r = 0; FILE *f = fopen("/proc/self/statm", "r"); if (f) { if (fscanf(f, "%zu %zu", &a, &r) != 2) r = 0; fclose(f); } return r * 4096; }

// (Kept from the compiler, which would see through a malloc and its free.)
static void *(*volatile p_malloc)(size_t) = malloc;
static void *(*volatile p_calloc)(size_t, size_t) = calloc;
static void *(*volatile p_realloc)(void *, size_t) = realloc;

// Takes and gives back so many blocks of a size at once that a thread's own
// store never holds them: the shared part is at work all the time.
static volatile int stop;
static void *churn(void *seed) {
    static _Thread_local void *held[3000];
    uint64_t r = (uintptr_t)seed * 0x9e3779b97f4a7c15u;
    while (!stop) {
        size_t size = next(&r) % 700 + 1;
        for (int i = 0; i < 3000; i++) held[i] = p_malloc(size);
        for (int i = 0; i < 3000; i++) free(held[i]);
    }
    return 0;
}

// One thread takes, the other frees.
enum { RING = 1024 };
static void *ring[RING];
static pthread_mutex_t ring_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t ring_moved = PTHREAD_COND_INITIALIZER;
static size_t ring_in, ring_out;
// (What a thread kept of each length goes on when it ends.)
static void *keeper(void *given) {
    for (int i = 1; i <= 7; i++) { char *p = p_malloc(i * 65536); memset(p, i, i * 65536); free(p); p = p_malloc(i * 4000); memset(p, i, i * 4000); free(p); }
    return given;
}
static void *consumer(void *total) {
    for (size_t n = 0; n < (uintptr_t)total; n++) {
        pthread_mutex_lock(&ring_lock);
        while (ring_in == ring_out) pthread_cond_wait(&ring_moved, &ring_lock);
        void *p = ring[ring_out % RING];
        ring_out++;
        pthread_cond_signal(&ring_moved);
        pthread_mutex_unlock(&ring_lock);
        free(p);
    }
    return 0;
}

// What a program does wrong with a block, in a child that is to end by
// SIGABRT for it: not go on with two parts of it in one block.
static void (*volatile p_free)(void *) = free;
static void *freeing(void *block) { p_free(block); return 0; }
static void mistake(int which, size_t size) {
    pid_t child = fork();
    if (child == 0) {
        signal(SIGABRT, SIG_DFL); alarm(20); close(2);
        struct rlimit none = { 0, 0 }; setrlimit(RLIMIT_CORE, &none);
        // (Blocks before and behind, so that the memory stays the heap's.)
        char *a[8]; for (int i = 0; i < 8; i++) { a[i] = p_malloc(size); memset(a[i], i + 1, size); }
        char *p = a[3]; pthread_t t;
        switch (which) {
        case 0: p_free(p); p_free(p); break;
        case 1: p_free(p); p_free(a[4]); p_free(p); break;
        case 2: pthread_create(&t, 0, freeing, p); pthread_join(t, 0); p_free(p); break;
        case 3: p_free(p + 8); break;
        case 4: p_free(p + 16); break;
        case 5: p_free(p); p = p_realloc(p, size * 5); break;
        // (Two words of the program's where the next free block's address is.)
        case 6: p_free(p); ((uint64_t *)p)[0] = 0x4141414141414141u; ((uint64_t *)p)[1] = 0x4141414141414141u; p = p_malloc(size); p = p_malloc(size); break;
        }
        _exit(0);
    }
    int status = 0; waitpid(child, &status, 0);
    if (!WIFSIGNALED(status) || WTERMSIG(status) != SIGABRT) bad("a mistake with a block that nobody says", which * 1000000 + size, status);
}

// A signal's handler may make a child (_Fork), wherever in malloc the
// thread was.
static volatile int *handled; // (shared with the process that looks on)
static void branch(int signal) {
    (void)signal;
    int status = 0; pid_t child = _Fork();
    if (child == 0) _exit(3);
    if (child < 0 || waitpid(child, &status, 0) != child || WEXITSTATUS(status) != 3) _exit(8);
    ++*handled;
}

int main(int count, char **arguments) {
    int threads = count > 1 ? atoi(arguments[1]) : 4;
    // Every size at every alignment of its own: no two blocks share a byte.
    for (size_t size = 0; size < 70000; size += size < 2100 ? 1 : 977) {
        char *a = p_malloc(size), *b = p_malloc(size), *c = p_malloc(size);
        memset(a, 1, size); memset(c, 3, size); memset(b, 2, size);
        for (size_t i = 0; i < size; i++) if (a[i] != 1 || b[i] != 2 || c[i] != 3) bad("three blocks", size, i);
        free(b); free(a); free(c);
    }
    for (size_t align = 8; align <= (size_t)64 << 20; align *= 2)
        for (size_t size = 1; size <= 5000000; size = size * 7 + 1) {
            char *p[3];
            for (int i = 0; i < 3; i++) {
                void *q = 0; if (posix_memalign(&q, align, size) || (uintptr_t)q % align) bad("posix_memalign", align, size);
                p[i] = q; p[i][0] = i; p[i][size - 1] = i;
            }
            for (int i = 0; i < 3; i++) { if (p[i][size - 1] != i) bad("aligned blocks", align, size); free(p[i]); }
        }
    // Blocks of no bytes are blocks of their own, however they are aligned.
    for (size_t align = 8; align <= (size_t)16 << 20; align *= 2) {
        void *p[4]; char *beside;
        for (int i = 0; i < 4; i++) {
            if (posix_memalign(&p[i], align, 0) || !p[i] || (uintptr_t)p[i] % align) bad("posix_memalign of no bytes", align, i);
            for (int j = 0; j < i; j++) if (p[i] == p[j]) bad("two blocks of no bytes at one address", align, i);
        }
        beside = p_malloc(300000);
        for (int i = 0; i < 4; i++) if ((char *)p[i] >= beside && (char *)p[i] < beside + 300000) bad("a block of no bytes in another block", align, i);
        free(beside);
        for (int i = 0; i < 4; i++) free(p[i]);
    }
    // Aligned ones as long as what is left behind the first multiple of the
    // alignment in 4 MiB, a little less and a little more, beside each other.
    for (size_t align = 32768; align <= (size_t)8 << 20; align *= 2) for (size_t size = align < 4 << 20 ? (4 << 20) - align : 65536; size <= 5 << 20; size += size / 9 | 65536) for (int off = -1; off < 2; off++) {
        void *p[3]; size_t n = size + off;
        for (int i = 0; i < 3; i++) { if (posix_memalign(&p[i], align, n) || (uintptr_t)p[i] % align) bad("a long block's alignment", align, n); ((char *)p[i])[0] = i; ((char *)p[i])[n / 2] = i; ((char *)p[i])[n - 1] = i; }
        for (int i = 0; i < 3; i++) { if (malloc_usable_size(p[i]) < n || ((char *)p[i])[0] != i || ((char *)p[i])[n / 2] != i || ((char *)p[i])[n - 1] != i) bad("a long aligned block", align, n); }
        for (int i = 0; i < 3; i++) free(p[i]);
    }
    // What there is no memory for.
    errno = 0; if (p_malloc(SIZE_MAX) || errno != ENOMEM) bad("malloc of everything", 0, errno);
    errno = 0; if (p_malloc(SIZE_MAX / 2) || errno != ENOMEM) bad("malloc of half of everything", 0, errno);
    errno = 0; if (p_calloc(SIZE_MAX / 2, 4) || errno != ENOMEM) bad("calloc past the end", 0, errno);
    errno = 0; if (p_calloc((size_t)1 << 32, (size_t)1 << 32) || errno != ENOMEM) bad("calloc of 2^64", 0, errno);
    void *keep = p_malloc(100); memset(keep, 7, 100);
    errno = 0; if (p_realloc(keep, SIZE_MAX - 5) || errno != ENOMEM || ((char *)keep)[99] != 7) bad("realloc of everything", 0, errno);
    free(keep); free(0);
    // One that grows a little at a time, and shrinks.
    { char *p = 0; size_t have = 0;
      for (size_t size = 1; size < 30000000; size += size / 9 + 1) {
          p = p_realloc(p, size); if (!p) bad("realloc", have, size);
          for (size_t i = 0; i < have; i += 1 + have / 300) if (p[i] != (char)(i * 31)) bad("realloc growing", size, i);
          for (size_t i = have; i < size; i++) p[i] = i * 31;
          have = size;
      }
      for (size_t size = have; size > 0; size = size * 2 / 3) {
          p = p_realloc(p, size);
          for (size_t i = 0; i < size; i += 1 + size / 300) if (p[i] != (char)(i * 31)) bad("realloc shrinking", size, i);
      }
      free(p); }
    // Blocks with mappings of their own, freed and taken again in other sizes;
    // calloc's are empty whatever stood there before.
    { char *held[4] = { 0 }; size_t sizes[4] = { 0 }; uint64_t r = 88172645463325252u;
      for (int i = 0; i < 400; i++) {
          int k = next(&r) & 3;
          if (held[k]) {
              if (held[k][0] != (char)k || held[k][sizes[k] / 2] != (char)(k + 1) || held[k][sizes[k] - 1] != (char)(k + 2)) bad("a large block", sizes[k], i);
              memset(held[k], 0xaa, 70000); memset(held[k] + sizes[k] - 70000, 0xaa, 70000);
              free(held[k]);
          }
          sizes[k] = 3500000 + next(&r) % 40000000;
          int empty = next(&r) & 1;
          held[k] = empty ? p_calloc(sizes[k], 1) : p_malloc(sizes[k]);
          if (!held[k] || (uintptr_t)held[k] % 16) bad("malloc of a large block", sizes[k], i);
          if (empty) for (size_t at = 0; at < sizes[k]; at += at < 70000 || sizes[k] - at < 70100 ? 97 : 65521) if (held[k][at]) bad("calloc of a large block", sizes[k], at);
          held[k][0] = k; held[k][sizes[k] / 2] = k + 1; held[k][sizes[k] - 1] = k + 2;
      }
      for (int k = 0; k < 4; k++) free(held[k]); }
    // (Watched, the blocks are std.heap's, and std.leaks says such things.
    // glibc sees some of them later or not at all.)
    if (count > 1 && !getenv("MLX_LEAK_CHECK")) {
        static const size_t sizes[] = { 24, 48, 160, 1000, 3000, 20000, 100000 };
        for (int which = 0; which < 7; which++) for (int k = 0; k < 7; k++) if (which < 6 || sizes[k] < 1000) mistake(which, sizes[k]);
    }
    // calloc's blocks are empty too where the pages cannot be given back in
    // between: the program locked them in memory.
    { pid_t child = fork();
      if (child == 0) {
          if (mlockall(MCL_CURRENT | MCL_FUTURE)) _exit(0);
          enum { BLOCKS = 900 }; static char *p[BLOCKS];
          for (int i = 0; i < BLOCKS; i++) { p[i] = p_malloc(130000); if (!p[i]) _exit(0); memset(p[i], 0xaa, 130000); }
          for (int i = 0; i < BLOCKS; i++) free(p[i]);
          malloc_trim(0);
          for (int i = 0; i < BLOCKS; i++) {
              p[i] = p_calloc(130000, 1); if (!p[i]) _exit(0);
              for (size_t at = 0; at < 130000; at += 1000) if (p[i][at]) _exit(9);
          }
          _exit(0);
      }
      int status = 0; waitpid(child, &status, 0);
      if (status) bad("calloc in locked memory", status, 0); }
    { handled = mmap(0, 4096, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANONYMOUS, -1, 0);
      if (handled == MAP_FAILED) bad("mmap", 0, 0);
      pid_t child = fork();
      if (child == 0) {
          signal(SIGALRM, branch);
          struct itimerval often = { { 0, 300 }, { 0, 300 } }; setitimer(ITIMER_REAL, &often, 0);
          while (*handled < 1500) {
              enum { BLOCKS = 200 }; char *p[BLOCKS];
              for (int i = 0; i < BLOCKS; i++) { p[i] = p_malloc(20000); if (!p[i]) _exit(9); p[i][0] = 1; }
              for (int i = 0; i < BLOCKS; i++) free(p[i]);
          }
          _exit(0);
      }
      // (Not by its own alarm: that is what it counts.)
      int status = 0, waited = 0, before = 0;
      while (waitpid(child, &status, WNOHANG) == 0) {
          if (*handled != before) { before = *handled; waited = 0; }
          if (++waited == 20000) { kill(child, SIGKILL); bad("a child made in a handler: the heap stands still", before, 0); }
          usleep(1000);
      }
      if (status) bad("a child made in a handler", status, 0); }
    // Threads, two rounds: the second finds what ended threads gave back.
    for (int round = 0; round < 2; round++) {
        pthread_t t[64];
        for (int i = 0; i < threads; i++) if (pthread_create(&t[i], 0, work, (void *)(uintptr_t)(i + 1 + round * 100))) bad("pthread_create", i, 0);
        // A child is made while they work: its heap is whole.
        for (int i = 0; i < 20; i++) {
            pid_t child = fork();
            if (child == 0) { for (int j = 0; j < 2000; j++) { char *p = p_malloc(j * 13 + 1); p[j * 13] = 1; if (j % 3) free(p); } _exit(0); }
            int status = 0; waitpid(child, &status, 0);
            if (status) bad("a child of fork", i, status);
        }
        for (int i = 0; i < threads; i++) pthread_join(t[i], 0);
    }
    for (int i = 0; i < SHARED; i++) if (shared[i].at) { check(&shared[i], shared[i].size); free(shared[i].at); }
    // The memory goes back, and what is taken again is one's own.
    enum { MANY = 200000 };
    void **many = p_malloc(MANY * sizeof *many);
    for (int i = 0; i < MANY; i++) { many[i] = p_malloc(300); memset(many[i], i, 300); }
    size_t full = resident();
    for (int i = 0; i < MANY; i++) free(many[i]);
    free(many);
    malloc_trim(0);
    size_t after = resident();
    if (full > 60000000 && after > full - 50000000) bad("malloc_trim", full, after);
    if (getenv("MLX_LEAK_CHECK")) { printf("heap: watched, blocks of every size, %d threads, forks and trim are right\n", threads); return 0; }
    // What is free between blocks that stay is taken again: every second
    // block of 60 MB is freed and taken again, ten times over.
    many = p_malloc(MANY * sizeof *many);
    for (int i = 0; i < MANY; i++) { many[i] = p_malloc(300); memset(many[i], i, 300); }
    size_t before = resident();
    for (int round = 0; round < 10; round++) {
        for (int i = round & 1; i < MANY; i += 2) free(many[i]);
        for (int i = round & 1; i < MANY; i += 2) { many[i] = p_malloc(300); memset(many[i], i, 300); }
    }
    size_t reused = resident();
    if (reused > before + 15000000) bad("free blocks between others are not taken again", before, reused);
    for (int i = 0; i < MANY; i++) free(many[i]);
    free(many);
    malloc_trim(0);
    // Freed on another thread than the one that took them, for long: what
    // a thread keeps has a bound (small blocks and large ones, 6 GB of them).
    before = resident();
    { pthread_t other; uintptr_t total = 200000;
      if (pthread_create(&other, 0, consumer, (void *)total)) bad("pthread_create", 0, 0);
      for (size_t n = 0; n < total; n++) {
          size_t size = n % 10 ? 40 + n % 2000 : 300000;
          char *p = p_malloc(size); p[0] = p[size - 1] = n;
          pthread_mutex_lock(&ring_lock);
          while (ring_in - ring_out == RING) pthread_cond_wait(&ring_moved, &ring_lock);
          ring[ring_in % RING] = p;
          ring_in++;
          pthread_cond_signal(&ring_moved);
          pthread_mutex_unlock(&ring_lock);
      }
      pthread_join(other, 0); }
    size_t passed = resident();
    if (passed > before + 60000000) bad("blocks freed on another thread are kept without a bound", before, passed);
    for (int i = 0; i < 300; i++) { pthread_t other; if (pthread_create(&other, 0, keeper, 0) || pthread_join(other, 0)) bad("pthread_create", i, 0); }
    before = passed; passed = resident();
    if (passed > before + 60000000) bad("what ended threads kept is kept for ever", before, passed);
    // Forks while the shared part is at work: no lock of it stays taken in
    // the child.
    { pthread_t t[2];
      for (int i = 0; i < 2; i++) pthread_create(&t[i], 0, churn, (void *)(uintptr_t)(i + 1));
      for (int i = 0; i < 300; i++) {
          pid_t child = fork();
          if (child == 0) {
              alarm(20);
              for (size_t size = 1; size <= 800; size += 15) for (int j = 0; j < 40; j++) { char *p = p_malloc(size); p[size - 1] = 1; }
              _exit(0);
          }
          int status = 0; waitpid(child, &status, 0);
          if (status) bad("a child of fork, made while others take and free", i, status);
      }
      stop = 1;
      for (int i = 0; i < 2; i++) pthread_join(t[i], 0); }
    printf("heap: blocks of every size, %d threads, forks and trim are right\n", threads);
    return 0;
}

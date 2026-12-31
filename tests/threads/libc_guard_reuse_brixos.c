/* A pthread's guard after the addresses of unmapped mappings were handed
   out again many times (brixOS places a mapping where an unmapped one
   was, in a process that has had a second thread): no mapping was placed
   over the guard or the stack of a thread that lives, a stack overflow
   still faults in the guard and writes nothing below it, a thread beside
   it keeps what it had on its stack, and only the program's own MAP_FIXED
   at a guard replaces it. */
#include <errno.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <sys/mman.h>

#define MAP_FIXED_NOREPLACE 1048576
#define CHURNERS 3
#define ROUNDS 1500
#define STACKS 200
#define SEEN 64

/* A thread's addresses from its guard page to the top of its stack. */
struct place {
    char *guard;
    char *top;
};

/* What one churning thread counted. */
struct tally {
    long again;    /* mappings at an address it had before */
    long over;     /* mappings that lay over a living thread's guard or stack */
    long stale;    /* fresh mappings that did not read zero */
    long lost;     /* mappings whose bytes changed while they were held */
    long failed;   /* mmap or munmap said no */
};

enum { VICTIM, BYSTANDER, HOLDER, KEPT };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t turn = PTHREAD_COND_INITIALIZER;
static int stage;                 /* 1: the holder goes on, 2: the victim, 3: the bystander */
static int marked;                /* the long-lived threads that said where they are */
static struct place kept[KEPT];
static struct tally tallies[CHURNERS];
static volatile int in_guard;
static volatile int neighbor_intact;

static void await(int wanted) {
    pthread_mutex_lock(&lock);
    while (stage < wanted) pthread_cond_wait(&turn, &lock);
    pthread_mutex_unlock(&lock);
}

static void advance(int to) {
    pthread_mutex_lock(&lock);
    stage = to;
    pthread_cond_broadcast(&turn);
    pthread_mutex_unlock(&lock);
}

static int where(struct place *place) {
    pthread_attr_t attributes;
    void *stack;
    size_t size;
    if (pthread_getattr_np(pthread_self(), &attributes) != 0) return 0;
    if (pthread_attr_getstack(&attributes, &stack, &size) != 0) return 0;
    pthread_attr_destroy(&attributes);
    place->guard = (char *)stack - 4096;
    place->top = (char *)stack + size;
    return 1;
}

/* A long-lived thread says where it is; main waits for all three. */
static int mark(int which) {
    struct place place;
    if (!where(&place)) return 0;
    pthread_mutex_lock(&lock);
    kept[which] = place;
    marked++;
    pthread_cond_broadcast(&turn);
    pthread_mutex_unlock(&lock);
    return 1;
}

static int over_kept(char *from, char *to) {
    for (int i = 0; i < KEPT; i++) {
        if (from < kept[i].top && to > kept[i].guard) return 1;
    }
    return 0;
}

static void fault(int signal_number, siginfo_t *info, void *context) {
    char *address = info->si_addr;
    char *guard = kept[VICTIM].guard;
    (void)context;
    in_guard = guard != 0 && signal_number == SIGSEGV && address >= guard && address < guard + 4096;
    neighbor_intact = guard != 0 && guard[-1] == 97;
    pthread_exit((void *)1);
}

/* (Half a page a call, so no call steps over the guard page.) */
static int descend(int depth) {
    volatile char half[2048];
    half[0] = (char)depth;
    return descend(depth + 1) + half[0];
}

static void *victim(void *argument) {
    (void)argument;
    if (!mark(VICTIM)) return (void *)2;
    kept[VICTIM].guard[-1] = 97;
    await(2);
    return (void *)(long)descend(1);
}

static void *bystander(void *argument) {
    volatile unsigned char pattern[4096];
    (void)argument;
    for (int i = 0; i < 4096; i++) pattern[i] = (unsigned char)(i * 7 + 3);
    if (!mark(BYSTANDER)) return (void *)2;
    await(3);
    for (int i = 0; i < 4096; i++) {
        if (pattern[i] != (unsigned char)(i * 7 + 3)) return (void *)3;
    }
    return 0;
}

static void *holder(void *argument) {
    (void)argument;
    if (!mark(HOLDER)) return (void *)2;
    await(1);
    return 0;
}

static void *brief(void *argument) {
    return where(argument) ? 0 : (void *)1;
}

/* Waits until the addresses a joined thread had may be placed again. The
   kernel gives no page a new translation while a processor may still have
   the one before, so a fixed map there (one that keeps what is mapped)
   comes back only when every processor answered; unmapped untouched, it
   leaves the addresses as they were: given back, with nothing to wait
   for. (A stack the C library keeps for the next thread is mapped still:
   that thread gets it as it is.) */
static int settle(const struct place *place) {
    size_t size = (size_t)(place->top - place->guard);
    void *at = mmap(place->guard, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (at == MAP_FAILED && errno == EEXIST) return 1;
    if (at != place->guard) return 0;
    return munmap(at, size) == 0;
}

/* Maps and unmaps ROUNDS mappings of eight sizes, two held at a time (so
   the ranges given back are cut and joined), and counts what it saw. */
static void *churner(void *argument) {
    static const size_t sizes[8] = { 4096, 65536, 1048576, 262144, 8192, 4194304, 131072, 16384 };
    long id = (long)argument;
    struct tally *tally = &tallies[id];
    char *seen[SEEN];
    int count = 0;
    char *held = 0;
    size_t held_size = 0;
    for (int round = 0; round < ROUNDS; round++) {
        size_t size = sizes[(round + id) % 8];
        char *at = mmap(0, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (at == MAP_FAILED) {
            tally->failed++;
            continue;
        }
        if (over_kept(at, at + size)) tally->over++;
        /* Fresh memory reads zero, at an address used before too. */
        if (at[1] != 0 || at[size - 2] != 0) tally->stale++;
        at[0] = (char)round;
        at[1] = 127;
        at[size - 2] = 126;
        at[size - 1] = (char)id;
        int known = 0;
        for (int i = 0; i < count && !known; i++) known = seen[i] == at;
        if (known) tally->again++;
        else if (count < SEEN) seen[count++] = at;
        if (held != 0) {
            if (held[0] != (char)(round - 1) || held[held_size - 1] != (char)id) tally->lost++;
            if (munmap(held, held_size) != 0) tally->failed++;
        }
        held = at;
        held_size = size;
    }
    if (held != 0 && munmap(held, held_size) != 0) tally->failed++;
    return 0;
}

int main(void) {
    struct sigaction action = {0};
    action.sa_sigaction = fault;
    action.sa_flags = SA_SIGINFO;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGSEGV, &action, 0) != 0) return 1;

    /* The first thread makes this a process with threads. Then three
       threads at once, joined: their stacks' addresses are given back,
       and the three long-lived threads get them. */
    pthread_t thread;
    pthread_t threads[KEPT];
    struct place first;
    struct place before[KEPT];
    void *result = 0;
    if (pthread_create(&thread, 0, brief, &first) != 0) return 2;
    if (pthread_join(thread, &result) != 0 || result != 0) return 3;
    for (int i = 0; i < KEPT; i++) {
        if (pthread_create(&threads[i], 0, brief, &before[i]) != 0) return 4;
    }
    for (int i = 0; i < KEPT; i++) {
        if (pthread_join(threads[i], &result) != 0 || result != 0) return 5;
    }
    for (int i = 0; i < KEPT; i++) {
        if (!settle(&before[i])) return 27;
    }
    if (pthread_create(&threads[VICTIM], 0, victim, 0) != 0) return 6;
    if (pthread_create(&threads[BYSTANDER], 0, bystander, 0) != 0) return 6;
    if (pthread_create(&threads[HOLDER], 0, holder, 0) != 0) return 6;
    pthread_mutex_lock(&lock);
    while (marked < KEPT) pthread_cond_wait(&turn, &lock);
    pthread_mutex_unlock(&lock);
    int kept_again = 0;
    for (int i = 0; i < KEPT; i++) {
        for (int j = 0; j < KEPT; j++) {
            if (kept[i].guard == before[j].guard) kept_again++;
        }
    }
    if (kept_again != KEPT) {
        printf("long-lived stacks at addresses used before: %d of %d\n", kept_again, KEPT);
        return 7;
    }

    /* Heavy reuse: three threads map and unmap, and this one starts and
       joins threads, whose stacks come and go among their mappings. */
    pthread_t churners[CHURNERS];
    for (long i = 0; i < CHURNERS; i++) {
        if (pthread_create(&churners[i], 0, churner, (void *)i) != 0) return 8;
    }
    char *stacks_seen[SEEN];
    int stacks_count = 0;
    long stacks_again = 0;
    long stacks_over = 0;
    for (int i = 0; i < STACKS; i++) {
        struct place place;
        if (pthread_create(&thread, 0, brief, &place) != 0) return 9;
        if (pthread_join(thread, &result) != 0 || result != 0) return 10;
        if (over_kept(place.guard, place.top)) stacks_over++;
        int known = 0;
        for (int j = 0; j < stacks_count && !known; j++) known = stacks_seen[j] == place.guard;
        if (known) stacks_again++;
        else if (stacks_count < SEEN) stacks_seen[stacks_count++] = place.guard;
    }
    struct tally all = {0};
    for (int i = 0; i < CHURNERS; i++) {
        if (pthread_join(churners[i], &result) != 0 || result != 0) return 11;
        all.again += tallies[i].again;
        all.over += tallies[i].over;
        all.stale += tallies[i].stale;
        all.lost += tallies[i].lost;
        all.failed += tallies[i].failed;
    }
    printf("mappings placed where one had been: %ld of %d\n", all.again, CHURNERS * ROUNDS);
    printf("stacks placed where one had been: %ld of %d\n", stacks_again, STACKS);
    if (all.failed != 0) return 12;
    if (all.again == 0 || stacks_again == 0) return 13;
    if (all.over != 0 || stacks_over != 0) return 14;
    if (all.stale != 0) return 15;
    if (all.lost != 0) return 16;

    /* A guard is still reserved: a map that keeps what is there says so,
       and the program's own fixed map replaces it with memory. */
    char *guard = kept[HOLDER].guard;
    errno = 0;
    char *mapped = mmap(guard, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
    if (mapped != MAP_FAILED || errno != EEXIST) return 17;
    mapped = mmap(guard, 4096, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0);
    if (mapped != guard) return 18;
    if (mapped[0] != 0 || mapped[4095] != 0) return 19;
    mapped[0] = 90;
    mapped[4095] = 91;
    if (mapped[0] != 90 || mapped[4095] != 91) return 20;
    advance(1);
    if (pthread_join(threads[HOLDER], &result) != 0 || result != 0) return 21;

    /* The victim overruns its stack: the fault is in its guard, and the
       byte below the guard is as it was. */
    advance(2);
    if (pthread_join(threads[VICTIM], &result) != 0) return 22;
    if (result != (void *)1) return 23;
    if (!in_guard) return 24;
    if (!neighbor_intact) return 25;

    /* The thread beside it has what it had on its stack. */
    advance(3);
    if (pthread_join(threads[BYSTANDER], &result) != 0 || result != 0) return 26;
    puts("pthread guards after reuse ok");
    return 0;
}

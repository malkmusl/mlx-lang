/* Native brixOS pthreads: independent TLS/errno, mutexes, heap and files;
   the main thread's identity (gettid is the pid there, as on Linux, and
   another thread's is none) and its stack (pthread_getattr_np gives the
   kernel's 8 MiB window holding it, which WebKit's StackBounds needs);
   a mutex with PTHREAD_PRIO_INHERIT, which the kernel knows the holder
   of (memory_wait's flag owner) and hands over (memory_wake's flag). */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <sched.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#define MAP_FIXED_NOREPLACE 1048576

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_barrier_t barrier;
static pthread_barrier_t stack_barrier;
static int count;
static int failures;
/* (What is wrong is said by its line; the exit code is one for all.) */
static void wrong_at(int line, long value) {
    failures++;
    printf("wrong at line %d: %ld\n", line, value);
}
static int detached_done;
static volatile sig_atomic_t handled;
static void *stack_bases[4];
static long thread_ids[4];
static pthread_t main_thread;

static void notice(int signal_number) {
    if (signal_number == SIGUSR1) handled = 1;
}

static void *worker(void *argument) {
    long id = (long)argument;
    char path[80];
    char expected[80];
    char actual[80];
    snprintf(path, sizeof(path), "/temporary/libc-thread-%ld", id);
    snprintf(expected, sizeof(expected), "thread %ld", id);
    errno = (int)id + 30;
    pthread_barrier_wait(&barrier);
    if (errno != (int)id + 30) return (void *)1;
    char name[16];
    if (pthread_setname_np(pthread_self(), "brix-worker") != 0) return (void *)13;
    if (pthread_getname_np(pthread_self(), name, sizeof(name)) != 0) return (void *)14;
    if (strcmp(name, "brix-worker") != 0) return (void *)15;
    struct sigaction action = {0};
    action.sa_handler = notice;
    sigemptyset(&action.sa_mask);
    for (int i = 0; i < 50; i++) {
        if (sigaction(SIGUSR1, &action, 0) != 0) return (void *)16;
    }
    pthread_attr_t attributes;
    void *stack;
    size_t stack_size;
    if (pthread_getattr_np(pthread_self(), &attributes) != 0) return (void *)10;
    if (pthread_attr_getstack(&attributes, &stack, &stack_size) != 0) return (void *)11;
    stack_bases[id] = stack;
    thread_ids[id] = syscall(SYS_gettid);
    if (thread_ids[id] == getpid() || thread_ids[id] <= 0) return (void *)21;
    if (pthread_kill(main_thread, 0) != 0) return (void *)22;
    pthread_barrier_wait(&stack_barrier);
    pthread_barrier_wait(&stack_barrier);
    pthread_attr_destroy(&attributes);
    unsigned char *pages = mmap(0, 8192, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (pages == MAP_FAILED) return (void *)17;
    pages[4096] = (unsigned char)(id + 1);
    for (int i = 0; i < 200; i++) {
        if (madvise(pages, 4096, MADV_DONTNEED) != 0 || pages[0] != 0) return (void *)18;
        pages[0] = (unsigned char)(id + 1);
        char *memory = malloc(4096);
        if (!memory) return (void *)2;
        memset(memory, (int)id, 4096);
        if ((unsigned char)memory[0] != id || (unsigned char)memory[4095] != id) return (void *)3;
        free(memory);
        pthread_mutex_lock(&lock);
        count++;
        pthread_mutex_unlock(&lock);
    }
    pthread_barrier_wait(&barrier);
    if (pages[0] != id + 1 || pages[4096] != id + 1) return (void *)19;
    if (munmap(pages, 8192) != 0) return (void *)20;
    int fd = open(path, O_CREAT | O_TRUNC | O_RDWR, 0600);
    if (fd < 0) return (void *)4;
    int length = (int)strlen(expected);
    if (write(fd, expected, length) != length) return (void *)5;
    if (lseek(fd, 0, SEEK_SET) != 0) return (void *)6;
    if (read(fd, actual, length) != length) return (void *)7;
    actual[length] = 0;
    if (strcmp(actual, expected) != 0) return (void *)8;
    if (close(fd) != 0 || unlink(path) != 0) return (void *)9;
    return 0;
}

/* A mutex that inherits: its kinds, a try and a timed lock while another
   thread holds it, the lock handed over, four threads that count under
   it, and one a thread ended with (held for good, as a plain one is).
   Its first word is the kernel's to read (memory_wait's owner): the
   native id of the thread that holds it, which gettid has in its low 30
   bits on every thread but the first, and bit 31 while threads wait. */
static pthread_mutex_t inherited;
static long inherited_count;
static volatile int inherited_step;
static volatile unsigned inherited_holder;

static unsigned inherited_word(void) { return *(volatile unsigned *)&inherited; }

/* (A mutex that is handed over goes from thread to thread in the order
   they asked, each of them woken for its turn: a turn is a wake of a
   processor, which is slow where the processors are a loaded host's
   threads. So the rounds are few; the count shows a lost one.) */
enum { INHERITED_ROUNDS = 100 };

static void *contender(void *argument) {
    (void)argument;
    for (int i = 0; i < INHERITED_ROUNDS; i++) {
        if (pthread_mutex_lock(&inherited) != 0) return (void *)1;
        long seen = inherited_count;
        if (i % 8 == 0) sched_yield();
        inherited_count = seen + 1;
        if (pthread_mutex_unlock(&inherited) != 0) return (void *)2;
    }
    return 0;
}

static void *holder(void *argument) {
    if (pthread_mutex_lock(&inherited) != 0) return (void *)1;
    /* (What it finds wrong it says when it has let the mutex go: the
       thread that asks for it is not left waiting.) */
    long wrong = 0;
    inherited_holder = (unsigned)syscall(SYS_gettid) & 0x3FFFFFFF;
    if (inherited_word() != inherited_holder) wrong = 3;
    inherited_step = 1;
    while (inherited_step != 2) sched_yield();
    if (argument) return (void *)wrong;
    /* (The thread that asked for it waits by now, and the word says that
       a thread does: it is handed over.) */
    usleep(20000);
    if (wrong == 0 && inherited_word() != (inherited_holder | 0x80000000u)) wrong = 4;
    if (pthread_mutex_unlock(&inherited) != 0) return (void *)2;
    return (void *)wrong;
}

static struct timespec soon(long milliseconds) {
    struct timespec at;
    clock_gettime(CLOCK_REALTIME, &at);
    at.tv_nsec += milliseconds * 1000000;
    if (at.tv_nsec >= 1000000000) {
        at.tv_sec++;
        at.tv_nsec -= 1000000000;
    }
    return at;
}

static int inheriting(void) {
    pthread_mutexattr_t attributes;
    int protocol = -1, kind = -1;
    if (pthread_mutexattr_init(&attributes) != 0) return 1;
    if (pthread_mutexattr_setprotocol(&attributes, PTHREAD_PRIO_INHERIT) != 0) return 2;
    if (pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_ERRORCHECK) != 0) return 3;
    if (pthread_mutexattr_getprotocol(&attributes, &protocol) != 0 || protocol != PTHREAD_PRIO_INHERIT) return 4;
    if (pthread_mutexattr_gettype(&attributes, &kind) != 0 || kind != PTHREAD_MUTEX_ERRORCHECK) return 5;
    if (pthread_mutexattr_setprotocol(&attributes, PTHREAD_PRIO_PROTECT) != ENOTSUP) return 6;
    pthread_mutex_t checked;
    if (pthread_mutex_init(&checked, &attributes) != 0) return 7;
    if (pthread_mutex_unlock(&checked) != EPERM) return 8;
    if (pthread_mutex_lock(&checked) != 0 || pthread_mutex_lock(&checked) != EDEADLK) return 9;
    if (pthread_mutex_trylock(&checked) != EBUSY) return 10;
    if (pthread_mutex_unlock(&checked) != 0 || pthread_mutex_unlock(&checked) != EPERM) return 11;
    if (pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_RECURSIVE) != 0) return 12;
    pthread_mutex_t again;
    if (pthread_mutex_init(&again, &attributes) != 0) return 13;
    if (pthread_mutex_lock(&again) != 0 || pthread_mutex_lock(&again) != 0 || pthread_mutex_trylock(&again) != 0) return 14;
    if (pthread_mutex_unlock(&again) != 0 || pthread_mutex_unlock(&again) != 0 || pthread_mutex_unlock(&again) != 0) return 15;
    if (pthread_mutex_unlock(&again) != EPERM) return 16;
    if (pthread_mutexattr_settype(&attributes, PTHREAD_MUTEX_NORMAL) != 0) return 17;
    if (pthread_mutex_init(&inherited, &attributes) != 0) return 18;
    pthread_t other;
    void *result = 0;
    inherited_step = 0;
    if (pthread_create(&other, 0, holder, 0) != 0) return 19;
    while (inherited_step != 1) sched_yield();
    if (pthread_mutex_trylock(&inherited) != EBUSY) return 20;
    struct timespec at = soon(30);
    if (pthread_mutex_timedlock(&inherited, &at) != ETIMEDOUT) return 21;
    inherited_step = 2;
    if (pthread_mutex_lock(&inherited) != 0) return 22;
    /* (Handed over by the kernel: the word names this thread, another
       than the one that held it, and nobody waits.) */
    unsigned mine = inherited_word();
    if (mine == 0 || mine == inherited_holder || (mine & 0xC0000000u) != 0) return 33;
    if (pthread_join(other, &result) != 0 || result != 0) return 23;
    if (pthread_mutex_trylock(&inherited) != EBUSY) return 24;
    if (pthread_mutex_unlock(&inherited) != 0) return 25;
    /* (A deadline past the last nanosecond the kernel's clock counts is
       none that passed: the lock waits until it is handed over.) */
    inherited_step = 0;
    if (pthread_create(&other, 0, holder, 0) != 0) return 35;
    while (inherited_step != 1) sched_yield();
    at.tv_sec = 0x7FFFFFFFFFFFFFFF;
    at.tv_nsec = 0;
    inherited_step = 2;
    if (pthread_mutex_timedlock(&inherited, &at) != 0) return 36;
    if (pthread_join(other, &result) != 0 || result != 0) return 37;
    if (pthread_mutex_unlock(&inherited) != 0) return 38;
    pthread_t crew[4];
    for (int i = 0; i < 4; i++) {
        if (pthread_create(&crew[i], 0, contender, 0) != 0) return 26;
    }
    for (int i = 0; i < 4; i++) {
        if (pthread_join(crew[i], &result) != 0 || result != 0) return 27;
    }
    if (inherited_count != 4 * INHERITED_ROUNDS) return 28;
    if (pthread_mutex_trylock(&inherited) != 0 || pthread_mutex_unlock(&inherited) != 0) return 29;
    inherited_step = 0;
    if (pthread_create(&other, 0, holder, (void *)1) != 0) return 30;
    while (inherited_step != 1) sched_yield();
    inherited_step = 2;
    if (pthread_join(other, &result) != 0 || result != 0) return 31;
    if (inherited_word() != inherited_holder) return 34;
    at = soon(30);
    if (pthread_mutex_timedlock(&inherited, &at) != ETIMEDOUT) return 32;
    return 0;
}

static void *detached_worker(void *argument) {
    (void)argument;
    pthread_mutex_lock(&lock);
    detached_done++;
    pthread_mutex_unlock(&lock);
    return 0;
}

static void *exit_worker(void *argument) {
    pthread_exit(argument);
    return 0;
}

static void *exit_group_worker(void *argument) {
    (void)argument;
    _exit(47);
    return 0;
}

/* The stack of a joined thread is kept for the next one, up to five of them
   (compiler/libc/pthread.mlx, KEPT), and given back to the system beyond:
   of more threads at once than that, the others' stacks and their guards
   are free addresses after the joins. */
enum { MANY = 12, KEPT = 5 };
static pthread_barrier_t many_barrier;
static void *many_stacks[MANY];

static void *many_worker(void *argument) {
    pthread_attr_t attributes;
    size_t size = 0;
    long result = 0;
    if (pthread_getattr_np(pthread_self(), &attributes) != 0) result = 1;
    if (pthread_attr_getstack(&attributes, &many_stacks[(long)argument], &size) != 0) result = 2;
    pthread_attr_destroy(&attributes);
    pthread_barrier_wait(&many_barrier);
    return (void *)result;
}

static void given_back(void) {
    pthread_t threads[MANY];
    int kept = 0;
    if (pthread_barrier_init(&many_barrier, 0, MANY) != 0) wrong_at(__LINE__, 0);
    for (long i = 0; i < MANY; i++) {
        if (pthread_create(&threads[i], 0, many_worker, (void *)i) != 0) {
            wrong_at(__LINE__, i);
            return;
        }
    }
    for (int i = 0; i < MANY; i++) {
        void *result = 0;
        if (pthread_join(threads[i], &result) != 0 || result != 0) wrong_at(__LINE__, (long)result);
    }
    for (int i = 0; i < MANY; i++) {
        unsigned char resident;
        errno = 0;
        if (mincore(many_stacks[i], 4096, &resident) != -1) {
            kept++;
            continue;
        }
        if (errno != ENOMEM) wrong_at(__LINE__, errno);
        void *guard = (char *)many_stacks[i] - 4096;
        void *mapped = mmap(guard, 4096, PROT_READ | PROT_WRITE,
                            MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
        if (mapped != guard) wrong_at(__LINE__, errno);
        if (mapped != MAP_FAILED && munmap(mapped, 4096) != 0) wrong_at(__LINE__, errno);
    }
    if (kept > KEPT) wrong_at(__LINE__, kept);
}

int main(int argc, char **argv) {
    pthread_t threads[4];
    if (argc == 2 && strcmp(argv[1], "exitgroup") == 0) {
        if (pthread_create(&threads[0], 0, exit_group_worker, 0) != 0) return 19;
        for (;;) sched_yield();
    }
    if (argc != 2 || sysconf(_SC_NPROCESSORS_ONLN) != atoi(argv[1])) return 4;
    main_thread = pthread_self();
    if (syscall(SYS_gettid) != getpid()) return 25;
    pthread_attr_t main_attributes;
    void *main_stack = 0;
    size_t main_size = 0;
    volatile int local = 0;
    if (pthread_getattr_np(pthread_self(), &main_attributes) != 0) return 26;
    if (pthread_attr_getstack(&main_attributes, &main_stack, &main_size) != 0) return 27;
    pthread_attr_destroy(&main_attributes);
    if ((char *)&local < (char *)main_stack || (char *)&local >= (char *)main_stack + main_size) return 28;
    if (main_size < (7u << 20) || main_size > (8u << 20)) return 29;
    struct timespec process_time, thread_time;
    if (clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &process_time) != 0) return 9;
    if (clock_gettime(CLOCK_THREAD_CPUTIME_ID, &thread_time) != 0) return 10;
    if (thread_time.tv_sec < process_time.tv_sec || thread_time.tv_sec > process_time.tv_sec + 1) return 11;
    char name[16];
    if (pthread_setname_np(pthread_self(), "brix-main") != 0) return 5;
    if (pthread_getname_np(pthread_self(), name, sizeof(name)) != 0 || strcmp(name, "brix-main") != 0) return 6;
    if (pthread_setname_np(pthread_self(), "0123456789abcdef") != ERANGE) return 7;
    pthread_mutexattr_t mutex_attributes;
    pthread_mutex_t priority_mutex;
    if (pthread_mutexattr_init(&mutex_attributes) != 0) return 20;
    if (pthread_mutexattr_setprotocol(&mutex_attributes, PTHREAD_PRIO_INHERIT) != 0) return 21;
    if (pthread_mutex_init(&priority_mutex, &mutex_attributes) != 0) return 22;
    if (pthread_mutex_lock(&priority_mutex) != 0 || pthread_mutex_unlock(&priority_mutex) != 0) return 23;
    int inherited_wrong = inheriting();
    if (inherited_wrong != 0) return 100 + inherited_wrong;
    if (pthread_barrier_init(&stack_barrier, 0, 5) != 0) return 24;
    if (pthread_barrier_init(&barrier, 0, 4) != 0) return 1;
    for (long i = 0; i < 4; i++) {
        if (pthread_create(&threads[i], 0, worker, (void *)i) != 0) return 2;
    }
    pthread_barrier_wait(&stack_barrier);
    for (int i = 0; i < 4; i++) {
        void *guard = (char *)stack_bases[i] - 4096;
        errno = 0;
        void *mapped = mmap(guard, 4096, PROT_READ | PROT_WRITE,
                            MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE, -1, 0);
        if (mapped != MAP_FAILED || errno != EEXIST) {
            wrong_at(__LINE__, errno);
            if (mapped != MAP_FAILED) munmap(mapped, 4096);
        }
    }
    for (int i = 0; i < 4; i++) {
        if (syscall(SYS_tgkill, getpid(), thread_ids[i], 0) != 0) wrong_at(__LINE__, errno);
        for (int j = 0; j < i; j++) {
            if (thread_ids[j] == thread_ids[i]) wrong_at(__LINE__, thread_ids[i]);
        }
    }
    pthread_barrier_wait(&stack_barrier);
    for (int i = 0; i < 4; i++) {
        void *result = 0;
        if (pthread_join(threads[i], &result) != 0 || result != 0) wrong_at(__LINE__, (long)result);
    }
    given_back();
    for (int i = 0; i < 4; i++) {
        errno = 0;
        if (syscall(SYS_tgkill, getpid(), thread_ids[i], 0) != -1 || errno != ESRCH) wrong_at(__LINE__, errno);
    }
    if (count != 800) wrong_at(__LINE__, count);
    if (failures != 0) return 3;
    if (raise(SIGUSR1) != 0 || !handled) return 8;
    pthread_t exited;
    void *result = 0;
    if (pthread_create(&exited, 0, exit_worker, (void *)42) != 0) return 12;
    if (pthread_join(exited, &result) != 0 || result != (void *)42) return 13;
    pthread_attr_t small;
    if (pthread_attr_init(&small) != 0 || pthread_attr_setstacksize(&small, 16384) != 0) return 16;
    if (pthread_create(&exited, &small, exit_worker, (void *)43) != 0) return 17;
    if (pthread_join(exited, &result) != 0 || result != (void *)43) return 18;
    pthread_attr_destroy(&small);
    for (int i = 0; i < 200; i++) {
        pthread_t detached;
        if (pthread_create(&detached, 0, detached_worker, 0) != 0) return 14;
        if (pthread_detach(detached) != 0) return 15;
        for (;;) {
            pthread_mutex_lock(&lock);
            int finished = detached_done;
            pthread_mutex_unlock(&lock);
            if (finished >= i + 1) break;
            sched_yield();
        }
    }
    puts("native pthreads ok");
    return 0;
}

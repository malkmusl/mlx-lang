/* Native brixOS pthreads: independent TLS/errno, mutexes, heap and files. */
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_barrier_t barrier;
static int count;
static int failures;
static volatile sig_atomic_t handled;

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
    unsigned char resident;
    if (pthread_getattr_np(pthread_self(), &attributes) != 0) return (void *)10;
    if (pthread_attr_getstack(&attributes, &stack, &stack_size) != 0) return (void *)11;
    if (mincore((char *)stack - 4096, 4096, &resident) != -1 || errno != ENOMEM) return (void *)12;
    pthread_attr_destroy(&attributes);
    for (int i = 0; i < 200; i++) {
        char *memory = malloc(4096);
        if (!memory) return (void *)2;
        memset(memory, (int)id, 4096);
        if ((unsigned char)memory[0] != id || (unsigned char)memory[4095] != id) return (void *)3;
        free(memory);
        pthread_mutex_lock(&lock);
        count++;
        pthread_mutex_unlock(&lock);
    }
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

int main(int argc, char **argv) {
    pthread_t threads[4];
    if (argc != 2 || sysconf(_SC_NPROCESSORS_ONLN) != atoi(argv[1])) return 4;
    char name[16];
    if (pthread_setname_np(pthread_self(), "brix-main") != 0) return 5;
    if (pthread_getname_np(pthread_self(), name, sizeof(name)) != 0 || strcmp(name, "brix-main") != 0) return 6;
    if (pthread_setname_np(pthread_self(), "0123456789abcdef") != ERANGE) return 7;
    if (pthread_barrier_init(&barrier, 0, 4) != 0) return 1;
    for (long i = 0; i < 4; i++) {
        if (pthread_create(&threads[i], 0, worker, (void *)i) != 0) return 2;
    }
    for (int i = 0; i < 4; i++) {
        void *result = 0;
        if (pthread_join(threads[i], &result) != 0 || result != 0) failures++;
    }
    if (count != 800 || failures != 0) return 3;
    if (raise(SIGUSR1) != 0 || !handled) return 8;
    puts("native pthreads ok");
    return 0;
}

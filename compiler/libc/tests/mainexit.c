// pthread_exit from main: main's key destructors run, the other thread
// goes on, and when it ends, the last one, the process ends as exit(0)
// ends it: atexit handlers run and stdout (a file here, fully buffered)
// is flushed. (mlxlibc's last thread ended with the bare exit system
// call: nothing printed, status 0.) tools/check_mlxlibc.sh links it
// with gcc against libmlxc.so and against glibc: both print the same.
// (Not through mlx-cc's tests: on glibc, pthread_exit from a function
// mlx-cc compiled crashes in glibc's unwinding.)
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

static pthread_key_t key;

static void atExit(void) { printf("atexit handler\n"); }
static void destructor(void *value) { printf("main's key destructor: %s\n", (char *)value); }

static void *later(void *unused) {
    (void)unused;
    struct timespec pause = {0, 200000000};
    nanosleep(&pause, 0);
    printf("the thread, after main's pthread_exit\n");
    return 0;
}

int main(void) {
    atexit(atExit);
    pthread_key_create(&key, destructor);
    pthread_setspecific(key, "main's value");
    printf("main\n");
    pthread_t thread;
    pthread_create(&thread, 0, later, 0);
    pthread_exit(0);
}

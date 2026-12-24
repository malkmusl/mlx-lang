// Thread-specific keys: a key made after pthread_key_delete (mlxlibc
// hands out the freed index again) starts as NULL in every thread, and
// its destructor never sees a value of the deleted key; a value set for
// the new key is seen, and given to its destructor when the thread ends.
#include <pthread.h>
#include <stdio.h>

static pthread_key_t first, second;

static void firstDestructor(void *value) { printf("first's destructor: %s\n", (char *)value); }
static void secondDestructor(void *value) { printf("second's destructor: %s\n", (char *)value); }

static const char *shown(void *value) { return value ? (const char *)value : "(null)"; }

static void *reuse(void *unused) {
    (void)unused;
    pthread_setspecific(first, "the thread's value of the deleted key");
    pthread_key_delete(first);
    pthread_key_create(&second, secondDestructor);
    printf("thread: the new key reads %s\n", shown(pthread_getspecific(second)));
    return 0;
}

static void *set(void *unused) {
    (void)unused;
    printf("thread: the key reads %s before it is set\n", shown(pthread_getspecific(second)));
    pthread_setspecific(second, "the thread's own value");
    printf("thread: the key reads %s\n", shown(pthread_getspecific(second)));
    return 0;
}

int main(void) {
    pthread_key_create(&first, firstDestructor);
    pthread_setspecific(first, "main's value of the deleted key");
    pthread_key_delete(first);
    pthread_key_create(&second, secondDestructor);
    printf("main: the new key reads %s\n", shown(pthread_getspecific(second)));
    pthread_key_delete(second);

    pthread_key_create(&first, firstDestructor);
    pthread_t thread;
    pthread_create(&thread, 0, reuse, 0);
    pthread_join(thread, 0);
    printf("joined the thread that deleted and made a key\n");

    pthread_create(&thread, 0, set, 0);
    pthread_join(thread, 0);
    printf("joined the thread that set the key\n");
    return 0;
}

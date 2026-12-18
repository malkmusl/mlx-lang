/* std.live's wake by the bus beside a C program's SIGUSR1 and SIGUSR2
   handlers in one process (tools/check_brix_live.sh), as Voyager has
   them (WTF suspends threads with SIGUSR1): a plugin of Mlx
   (libc_live_plugin_brixos.mlx) serves as live_brix serve does,
   registered with the bus, idle in a wait only the bus's wake cuts short.
     clive before SECONDS: the handlers set before std.live registers;
     clive after SECONDS: set from another thread once it registered
       ("C handlers set").
   Each handler says it ran ("C SIGUSR1", "C SIGUSR2"): the bus's wake is
   neither, kill -USR1 and kill -USR2 each their own. */
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

extern unsigned int live_plugin_serve(unsigned long seconds);
extern unsigned int live_plugin_registered(void);

static void on_usr(int number) {
    static const char one[] = "C SIGUSR1\n";
    static const char two[] = "C SIGUSR2\n";
    if (number == SIGUSR1 && write(1, one, sizeof one - 1) < 0) _exit(12);
    if (number == SIGUSR2 && write(1, two, sizeof two - 1) < 0) _exit(12);
}

static void handle_usr(void) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = on_usr;
    action.sa_flags = SA_RESTART;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGUSR1, &action, 0) != 0 || sigaction(SIGUSR2, &action, 0) != 0) _exit(11);
}

static void *after_registered(void *argument) {
    (void)argument;
    while (!live_plugin_registered()) usleep(10000);
    handle_usr();
    static const char line[] = "C handlers set\n";
    if (write(1, line, sizeof line - 1) < 0) _exit(12);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 3 || (strcmp(argv[1], "before") != 0 && strcmp(argv[1], "after") != 0)) return 2;
    if (strcmp(argv[1], "before") == 0) {
        handle_usr();
    } else {
        pthread_t thread;
        if (pthread_create(&thread, 0, after_registered, 0) != 0) return 3;
        pthread_detach(thread);
    }
    return (int)live_plugin_serve(strtoul(argv[2], 0, 10));
}

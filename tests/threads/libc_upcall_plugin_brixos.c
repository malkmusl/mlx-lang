/* One table of upcall handlers a process on brixOS (tools/check_brix_libc.sh):
   this program links a plugin of Mlx (libc_upcall_plugin_brixos.mlx) whose
   DT_INIT installs std.crash, as Voyager's libvoyager.so does. mlxlibc owns
   the process's upcall; the plugin's copy of std's upcalls.mlx registers its
   fault handler there instead of setting an upcall of its own, so:
     upcall_plugin signal: a SIGUSR1 handler set by sigaction after the
       plugin's init runs when the signal is raised (and again when it is
       raised twice), and the plugin's copy sees that a handler takes the
       event; prints "C handler ran 2";
     upcall_plugin fault: a store through address 0 in the plugin is
       reported once (std.crash) and the program ends with 139;
     upcall_plugin chain: SIG_DFL for SIGSEGV, which the program never
       handled, leaves the plugin's std.crash in place; then a SIGSEGV
       handler that finds SIG_DFL (the plugin's handler is not C's), puts
       it back and returns, as JavaScriptCore's does with a fault it does
       not know: the store faults again, into the plugin's std.crash, which
       the handler's SIG_DFL gave the fault back to, also while a SIGBUS
       handler stays (JavaScriptCore has both: SIGBUS keeps the fault's
       kind mlxlibc's, whose SIGSEGV has none, and gives the fault to the
       plugin). Prints "C fault handler ran" once, the report once, and
       ends with 139. */
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

extern unsigned int upcall_plugin_handles_user(void);
extern void upcall_plugin_fault(unsigned long address);

static volatile sig_atomic_t ran;

static void on_user(int number) {
    if (number == SIGUSR1) ran++;
}

static struct sigaction found;

static void on_fault(int number, siginfo_t *info, void *context) {
    static const char line[] = "C fault handler ran\n";
    (void)info;
    (void)context;
    if (write(1, line, sizeof line - 1) < 0) _exit(12);
    sigaction(number, &found, 0);
}

static void on_bus(int number) {
    (void)number;
    _exit(13);
}

static int chain(void) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = on_bus;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGBUS, &action, 0) != 0) return 14;
    memset(&action, 0, sizeof(action));
    action.sa_handler = SIG_DFL;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGSEGV, &action, 0) != 0) return 9;
    memset(&action, 0, sizeof(action));
    action.sa_sigaction = on_fault;
    action.sa_flags = SA_SIGINFO;
    sigfillset(&action.sa_mask);
    if (sigaction(SIGSEGV, &action, &found) != 0) return 10;
    if (found.sa_handler != SIG_DFL) return 11;
    upcall_plugin_fault(0);
    return 3;
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "fault") == 0) {
        upcall_plugin_fault(0);
        return 3;
    }
    if (argc == 2 && strcmp(argv[1], "chain") == 0) return chain();
    if (argc != 2 || strcmp(argv[1], "signal") != 0) return 2;
    if (upcall_plugin_handles_user() != 0) return 4;
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = on_user;
    sigemptyset(&action.sa_mask);
    if (sigaction(SIGUSR1, &action, 0) != 0) return 5;
    if (upcall_plugin_handles_user() != 1) return 6;
    if (raise(SIGUSR1) != 0) return 7;
    for (int i = 0; i < 1000 && ran < 1; i++) usleep(1000);
    if (raise(SIGUSR1) != 0) return 8;
    for (int i = 0; i < 1000 && ran < 2; i++) usleep(1000);
    printf("C handler ran %d\n", (int)ran);
    return ran == 2 ? 0 : 1;
}

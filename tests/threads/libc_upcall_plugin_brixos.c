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
       ends with 139;
     upcall_plugin dl: a second plugin of Mlx opened with dlopen
       (libc_upcall_dl_brixos.mlx) registers for the user event as
       std.live's wake by the bus does, and the C program has SIGUSR1 and
       SIGUSR2 handlers (WTF's suspend and resume is SIGUSR1's): a user
       event that is no signal (the bus's wake: no detail) reaches the
       plugin alone, SIGUSR1 and SIGUSR2 their own C handlers alone, with
       the C handlers set before the plugin registers and after it; the
       plugin closed (dlclose, its last handle) leaves the table: such an
       event is SIGUSR1's again, and no handler of the process takes the
       kind once the C program's are SIG_DFL; opened again, it is back. */
#include <dlfcn.h>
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

static volatile sig_atomic_t usr1, usr2;

static void on_usr(int number) {
    if (number == SIGUSR1) usr1++;
    if (number == SIGUSR2) usr2++;
}

/* SIGUSR1's and SIGUSR2's handler (on_usr, or SIG_DFL). */
static int handle_usr(void (*handler)(int)) {
    struct sigaction action;
    memset(&action, 0, sizeof(action));
    action.sa_handler = handler;
    sigemptyset(&action.sa_mask);
    return sigaction(SIGUSR1, &action, 0) | sigaction(SIGUSR2, &action, 0);
}

static unsigned int (*dl_wakes)(void);
static int (*dl_wake)(void);

static void *open_dl(void) {
    void *handle = dlopen("/system/programs/libupcalldl.so", RTLD_NOW);
    if (!handle) return 0;
    dl_wakes = (unsigned int (*)(void))dlsym(handle, "upcall_dl_wakes");
    dl_wake = (int (*)(void))dlsym(handle, "upcall_dl_wake");
    return dl_wakes && dl_wake ? handle : 0;
}

/* Up to a second for the counts to reach theirs. */
static void settle(unsigned int wakes, long one, long two) {
    for (int i = 0; i < 1000 && (dl_wakes() < wakes || usr1 < one || usr2 < two); i++) usleep(1000);
    usleep(20000);
}

/* The plugin's wake, then SIGUSR1, then SIGUSR2: what each reached. */
static void apart(const char *order) {
    unsigned int wakes = dl_wakes();
    long one = usr1, two = usr2;
    if (dl_wake() != 0) printf("%s: the wake was not sent\n", order);
    settle(wakes + 1, one, two);
    raise(SIGUSR1);
    settle(wakes + 1, one + 1, two);
    raise(SIGUSR2);
    settle(wakes + 1, one + 1, two + 1);
    printf("%s: wake %u SIGUSR1 %ld SIGUSR2 %ld\n", order, dl_wakes() - wakes, (long)usr1 - one, (long)usr2 - two);
}

static int dl(void) {
    if (upcall_plugin_handles_user() != 0) return 20;
    if (handle_usr(on_usr) != 0) return 21;
    void *handle = open_dl();
    if (!handle) return 22;
    apart("C handlers first");
    if (dlclose(handle) != 0) return 23;
    /* (The plugin's mapping stays after dlclose: its wake sends the
       event still, which is no module's now.) */
    unsigned int wakes = dl_wakes();
    long one = usr1;
    dl_wake();
    settle(wakes, one + 1, 0);
    printf("closed: wake %u SIGUSR1 %ld\n", dl_wakes() - wakes, (long)usr1 - one);
    if (handle_usr(SIG_DFL) != 0) return 24;
    printf("closed, SIG_DFL: user handled %u\n", upcall_plugin_handles_user());
    handle = open_dl();
    if (!handle) return 25;
    printf("opened again: user handled %u\n", upcall_plugin_handles_user());
    if (handle_usr(on_usr) != 0) return 26;
    apart("plugin first");
    if (dlclose(handle) != 0) return 27;
    if (handle_usr(SIG_DFL) != 0) return 28;
    printf("closed again, SIG_DFL: user handled %u\n", upcall_plugin_handles_user());
    return 0;
}

int main(int argc, char **argv) {
    if (argc == 2 && strcmp(argv[1], "dl") == 0) return dl();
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

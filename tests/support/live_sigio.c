/* A C program on mlxlibc (its interpreter) registered with the bus (check 20 of tools/check_live_bus.sh,
 * MLX_FRAMES=1 so its segment is made at once): std.live_bus ignores
 * SIGIO for it while it runs. Then what the program chooses itself is
 * what holds:
 *   - an execve that failed before the program chose anything: SIGIO
 *     ignored again, as it was (20);
 *   - SIGIO set to its default behind the C library's back (a raw
 *     rt_sigaction, so the runtime's claim stays), then an execve that
 *     failed: still the default (the runtime re-ignores only what it put
 *     back for that exec, the mask restoreForExecute returns; 21-23);
 *   - its own SIGIO handler (signal()) is still there after an execve that
 *     failed (the runtime puts back only what it changed for the exec);
 *   - its own SIG_IGN (signal()) is what a program it starts inherits
 *     (sigaction releases the runtime's claim; else the exec would put
 *     SIGIO back to its default).
 * Exits 0, else the number of the check that failed; `child` mode: 0
 * when SIGIO is ignored, 1 when not. */
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

#ifndef SYS_rt_sigaction
#define SYS_rt_sigaction 13
#endif

/* The kernel's struct sigaction (x86_64, aarch64). */
struct kernel_action {
    void *handler;
    unsigned long flags;
    void *restorer;
    unsigned long mask;
};

static void own_handler(int signal_number) { (void)signal_number; }

static int sigio_ignored_now(void) {
    FILE *status = fopen("/proc/self/status", "r");
    char line[256];
    unsigned long long ignored = 0;
    if (!status) return -1;
    while (fgets(line, sizeof line, status)) {
        if (strncmp(line, "SigIgn:", 7) == 0) ignored = strtoull(line + 7, NULL, 16);
    }
    fclose(status);
    return (ignored >> (SIGIO - 1)) & 1;
}

int main(int argc, char **argv) {
    if (argc > 1 && strcmp(argv[1], "child") == 0) return sigio_ignored_now() == 1 ? 0 : 1;
    /* Allocations are check points: until the runtime registered and
     * ignored SIGIO (3 s at most). */
    struct timespec start, now;
    clock_gettime(CLOCK_MONOTONIC, &start);
    while (sigio_ignored_now() != 1) {
        free(malloc(64));
        clock_gettime(CLOCK_MONOTONIC, &now);
        if (now.tv_sec - start.tv_sec > 3) return 10;
    }
    char *nowhere[] = { "/nonexistent/program", NULL };
    /* A failed execve, nothing chosen yet: ignored again after it. */
    if (execv(nowhere[0], nowhere) != -1) return 20;
    if (sigio_ignored_now() != 1) return 20;
    /* The default, set past sigaction (the claim stays), then a failed
     * execve: the default still. */
    struct kernel_action raw = { 0 }, seen = { 0 };
    if (syscall(SYS_rt_sigaction, SIGIO, &raw, NULL, 8) != 0) return 21;
    if (execv(nowhere[0], nowhere) != -1) return 22;
    if (sigio_ignored_now() != 0) return 22;
    if (syscall(SYS_rt_sigaction, SIGIO, NULL, &seen, 8) != 0 || seen.handler != NULL) return 23;
    /* Its own handler, then an execve that fails. */
    if (signal(SIGIO, own_handler) == SIG_ERR) return 11;
    char *none[] = { "/nonexistent/program", NULL };
    if (execv(none[0], none) != -1) return 12;
    struct sigaction current;
    if (sigaction(SIGIO, NULL, &current) != 0) return 13;
    if (current.sa_handler != own_handler) return 14;
    /* Its own SIG_IGN, handed to a program it starts. */
    if (signal(SIGIO, SIG_IGN) == SIG_ERR) return 15;
    pid_t child = fork();
    if (child < 0) return 16;
    if (child == 0) {
        char *again[] = { argv[0], "child", NULL };
        execv("/proc/self/exe", again);
        _exit(127);
    }
    int status = 0;
    if (waitpid(child, &status, 0) != child) return 17;
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) return 18;
    return 0;
}

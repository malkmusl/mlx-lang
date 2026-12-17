/* A C program on mlxlibc (its interpreter) registered with the bus (check 20 of tools/check_live_bus.sh,
 * MLX_FRAMES=1 so its segment is made at once): std.live_bus ignores
 * SIGIO for it while it runs. Then what the program chooses itself is
 * what holds:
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
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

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

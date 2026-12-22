// Clocks by id: the wall clocks (CLOCK_REALTIME_COARSE, CLOCK_TAI) read
// the time of day, not the time since boot; an id no system has is
// EINVAL for clock_gettime and clock_getres. (Run on the host by
// tools/check_cc.sh and on brixOS by tools/check_brix_libc.sh, whose
// mlxlibc read the monotonic clock for every id but 0.)
#include <errno.h>
#include <stdio.h>
#include <time.h>

static double seconds(clockid_t clock) {
    struct timespec t = {0, 0};
    if (clock_gettime(clock, &t) != 0) return -1;
    return t.tv_sec + t.tv_nsec / 1e9;
}

int main(void) {
    double wall = seconds(CLOCK_REALTIME);
    double coarse = seconds(CLOCK_REALTIME_COARSE);
    double tai = seconds(11); // CLOCK_TAI: the time of day, less than a minute ahead
    printf("CLOCK_REALTIME_COARSE: %s\n", coarse > wall - 2 && coarse < wall + 2 ? "the time of day" : "another time");
    printf("CLOCK_TAI: %s\n", tai > wall - 2 && tai < wall + 60 ? "the time of day" : "another time");
    double monotonic = seconds(CLOCK_MONOTONIC);
    double raw = seconds(CLOCK_MONOTONIC_RAW);
    printf("CLOCK_MONOTONIC_RAW: %s\n", raw >= 0 && raw > monotonic - 3600 && raw < monotonic + 3600 ? "near the monotonic clock" : "elsewhere");

    struct timespec t;
    errno = 0;
    int status = clock_gettime(42, &t);
    printf("clock_gettime(42): %d, %s\n", status, errno == EINVAL ? "EINVAL" : "another errno");
    errno = 0;
    status = clock_getres(42, &t);
    printf("clock_getres(42): %d, %s\n", status, errno == EINVAL ? "EINVAL" : "another errno");
    status = clock_getres(CLOCK_MONOTONIC, &t);
    printf("clock_getres(CLOCK_MONOTONIC): %d, %s\n", status, t.tv_sec == 0 && t.tv_nsec > 0 && t.tv_nsec <= 10000000 ? "fine" : "coarse");
    return 0;
}

// Clocks by id: the wall clocks (CLOCK_REALTIME_COARSE, CLOCK_TAI) read
// the time of day, not the time since boot; an id no system has is
// EINVAL for clock_gettime and clock_getres. clock_nanosleep, declared
// with TIMER_ABSTIME by <time.h>: an absolute deadline on the monotonic
// clock and on the time of day is slept to, not slept as a duration;
// one gone does not sleep; a tv_nsec of 1e9 and an unknown clock are
// EINVAL (returned, not in errno). (Run on the host by tools/check_cc.sh
// and on brixOS by tools/check_brix_libc.sh, whose mlxlibc read the
// monotonic clock for every id but 0 and slept a deadline as a
// duration.)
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

    for (int which = 0; which < 2; which++) {
        clockid_t clock = which ? CLOCK_REALTIME : CLOCK_MONOTONIC;
        struct timespec deadline;
        clock_gettime(clock, &deadline);
        deadline.tv_nsec += 50000000;
        if (deadline.tv_nsec >= 1000000000) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000; }
        double before = seconds(CLOCK_MONOTONIC);
        status = clock_nanosleep(clock, TIMER_ABSTIME, &deadline, 0);
        double slept = seconds(CLOCK_MONOTONIC) - before;
        printf("clock_nanosleep(%s, TIMER_ABSTIME, in 50 ms): %d, %s\n", which ? "CLOCK_REALTIME" : "CLOCK_MONOTONIC", status,
               slept >= 0.04 && slept < 2 ? "slept to it" : "slept otherwise");
    }
    struct timespec gone;
    clock_gettime(CLOCK_MONOTONIC, &gone);
    gone.tv_sec -= 1;
    double before = seconds(CLOCK_MONOTONIC);
    status = clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &gone, 0);
    printf("clock_nanosleep(TIMER_ABSTIME, a second ago): %d, %s\n", status, seconds(CLOCK_MONOTONIC) - before < 0.5 ? "at once" : "slept");
    struct timespec relative = {0, 20000000};
    before = seconds(CLOCK_MONOTONIC);
    status = clock_nanosleep(CLOCK_MONOTONIC, 0, &relative, 0);
    double slept = seconds(CLOCK_MONOTONIC) - before;
    printf("clock_nanosleep(CLOCK_MONOTONIC, 0, 20 ms): %d, %s\n", status, slept >= 0.015 && slept < 2 ? "slept it" : "slept otherwise");
    struct timespec bad = {0, 1000000000};
    printf("clock_nanosleep, tv_nsec 1e9: %s\n", clock_nanosleep(CLOCK_MONOTONIC, 0, &bad, 0) == EINVAL ? "EINVAL" : "another answer");
    printf("clock_nanosleep(42, ...): %s\n", clock_nanosleep(42, 0, &relative, 0) == EINVAL ? "EINVAL" : "another answer");
    errno = 0;
    status = nanosleep(&bad, 0);
    printf("nanosleep, tv_nsec 1e9: %d, %s\n", status, errno == EINVAL ? "EINVAL" : "another errno");
    return 0;
}

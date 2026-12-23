/* Sizes and offsets at the end of their range, as a program can pass
   them: each is refused, none wraps into a small request (pvalloc of a
   size within a page of SIZE_MAX, a memory stream sought to the largest
   offset and written, a seek whose sum leaves the offset's range, sbrk
   of the smallest number, futimes with microseconds beyond a second).
   And times and numbers: a time_t whose year no struct tm holds, fields
   that name no time_t, the distance of the two ends of time_t, a number
   scanned from more digits than a long has, a seek the system refuses
   after reading ahead, a deadline whose nanoseconds are no part of a
   second. And the smallest numbers' amounts, a printf width or precision
   of more digits than an int has, output longer than an int counts, a
   strftime width of any length, a block of 2^64 bytes to write. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <inttypes.h>
#include <malloc.h>
#include <limits.h>
#include <pthread.h>
#include <signal.h>
#include <stdarg.h>
#include <string.h>
#include <time.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>
#include <unistd.h>

/* (Declared here: not every C library's headers have all three.) */
void *pvalloc(size_t size);
void *sbrk(intptr_t increment);
int futimes(int descriptor, const struct timeval times[2]);

static int formatted(char *room, size_t size, const char *pattern, ...) {
    va_list list;
    va_start(list, pattern);
    int made = vsnprintf(room, size, pattern, list);
    va_end(list);
    return made;
}

int main(void) {
    errno = 0;
    void *block = pvalloc(SIZE_MAX - 5);
    printf("pvalloc %d %d\n", block == NULL, errno == ENOMEM);
    block = calloc(SIZE_MAX / 2, 3);
    printf("calloc %d\n", block == NULL);
    block = reallocarray(NULL, SIZE_MAX / 3, 4);
    printf("reallocarray %d\n", block == NULL);
    block = aligned_alloc(4096, SIZE_MAX - 100);
    printf("aligned_alloc %d\n", block == NULL);

    char *text = NULL;
    size_t length = 0;
    FILE *stream = open_memstream(&text, &length);
    fputs("abc", stream);
    int refused = fseek(stream, INT64_MAX, SEEK_SET) != 0 || fputc('x', stream) == EOF || fflush(stream) != 0;
    printf("far write %d\n", refused);
    fclose(stream);
    free(text);

    text = NULL;
    stream = open_memstream(&text, &length);
    fputs("abc", stream);
    errno = 0;
    int sought = fseek(stream, INT64_MAX, SEEK_CUR);
    printf("far seek %d %d\n", sought, errno == EOVERFLOW || errno == EINVAL);
    fputs("def", stream);
    fclose(stream);
    printf("stream %s %zu\n", text, length);
    free(text);

    errno = 0;
    void *brk = sbrk(INTPTR_MIN);
    printf("sbrk %d %d\n", brk == (void *)-1, errno == ENOMEM);

    int here = open(".", O_RDONLY);
    struct timeval times[2] = { { 0, INT64_MAX }, { 0, 0 } };
    errno = 0;
    int stamped = futimes(here, times);
    printf("futimes %d %d\n", stamped, errno == EINVAL);
    close(here);

    time_t ends[4] = { INT64_MAX, INT64_MIN, 67768036191676799LL, -67768040609740800LL };
    struct tm fields;
    for (int i = 0; i < 4; i++) {
        errno = 0;
        struct tm *got = gmtime_r(&ends[i], &fields);
        printf("gmtime %d %d %d\n", got != NULL, got != NULL ? fields.tm_year : 0, errno == EOVERFLOW);
    }
    time_t past = ends[2] + 1;
    printf("gmtime past %d\n", gmtime_r(&past, &fields) == NULL);
    past = ends[3] - 1;
    printf("gmtime before %d\n", gmtime_r(&past, &fields) == NULL);
    memset(&fields, 0, sizeof fields);
    fields.tm_year = INT_MAX; fields.tm_mon = INT_MAX; fields.tm_mday = INT_MAX;
    fields.tm_hour = INT_MAX; fields.tm_min = INT_MAX; fields.tm_sec = INT_MAX;
    errno = 0;
    printf("timegm %lld %d\n", (long long)timegm(&fields), errno == EOVERFLOW);
    memset(&fields, 0, sizeof fields);
    fields.tm_year = 70; fields.tm_mon = INT_MAX; fields.tm_mday = 1;
    printf("timegm months %lld\n", (long long)timegm(&fields));
    printf("difftime %d %d\n", difftime(INT64_MAX, INT64_MIN) > 1.8e19, difftime(INT64_MIN, INT64_MAX) < -1.8e19);

    long number = 0, other = 0;
    unsigned long count = 0;
    errno = 0;
    int scanned = sscanf("99999999999999999999999 -99999999999999999999999 99999999999999999999999", "%ld %ld %lu", &number, &other, &count);
    printf("sscanf %d %d %d %d %d\n", scanned, number == LONG_MAX, other == LONG_MIN, count == ULONG_MAX, errno == ERANGE);
    scanned = sscanf("-9223372036854775808 12345", "%ld %99999999999999999999ld", &number, &other);
    printf("sscanf %d %d %ld\n", scanned, number == LONG_MIN, other);

    FILE *file = tmpfile();
    fputs("hello world\n", file);
    rewind(file);
    char five[8];
    size_t taken = fread(five, 1, 5, file);
    int back = fseek(file, LONG_MIN, SEEK_CUR);
    printf("seek refused %zu %d %ld\n", taken, back, ftell(file));
    printf("next %c\n", fgetc(file));
    fclose(file);

    pthread_mutex_t mutex = PTHREAD_MUTEX_INITIALIZER;
    pthread_cond_t condition = PTHREAD_COND_INITIALIZER;
    pthread_mutex_lock(&mutex);
    struct timespec until = { INT64_MAX, 1000000000 };
    printf("wait %d", pthread_cond_timedwait(&condition, &mutex, &until) == EINVAL);
    until.tv_nsec = -1;
    printf(" %d", pthread_cond_timedwait(&condition, &mutex, &until) == EINVAL);
    until.tv_sec = INT64_MIN; until.tv_nsec = 0;
    printf(" %d", pthread_cond_timedwait(&condition, &mutex, &until) == ETIMEDOUT);
    until.tv_sec = 0;
    printf(" %d\n", pthread_cond_timedwait(&condition, &mutex, &until) == ETIMEDOUT);
    pthread_mutex_unlock(&mutex);

    volatile int least = INT_MIN;
    volatile long least_long = LONG_MIN;
    printf("abs %d %ld %lld %jd\n", abs(least), labs(least_long), llabs(least_long), imaxabs(least_long));

    static const char *const patterns[] = {
        "%99999999999999999999999d", "%.99999999999999999999999d", "%2147483648d", "%.18446744073709551615x",
        "%-99999999999999999999s", "%2147483647d", "%.2147483647d", "%2147483646d%d", "%2147483647d%d", "%99999999999999999999f",
    };
    for (int i = 0; i < 10; i++) {
        char room[32];
        errno = 0;
        int made = formatted(room, sizeof room, patterns[i], 1, 2);
        printf("width %s %d %d\n", patterns[i], made, made < 0 && errno == EOVERFLOW);
    }

    memset(&fields, 0, sizeof fields);
    fields.tm_year = 100; fields.tm_mday = 1;
    char stamp[32];
    size_t stamped_length = strftime(stamp, sizeof stamp, "%99999999999999999999d", &fields);
    printf("strftime %zu", stamped_length);
    stamped_length = strftime(stamp, sizeof stamp, "%_10Y", &fields);
    printf(" %zu %s", stamped_length, stamp);
    fields.tm_gmtoff = LONG_MIN;
    stamped_length = strftime(stamp, sizeof stamp, "%z", &fields);
    printf(" %zu %s\n", stamped_length, stamp);

    file = tmpfile();
    printf("fwrite %zu\n", fwrite("a", SIZE_MAX / 2 + 1, 2, file));
    fclose(file);
    printf("killpg %d\n", killpg(INT_MIN, 0));
    return 0;
}

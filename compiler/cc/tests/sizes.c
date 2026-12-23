/* Sizes and offsets at the end of their range, as a program can pass
   them: each is refused, none wraps into a small request (pvalloc of a
   size within a page of SIZE_MAX, a memory stream sought to the largest
   offset and written, a seek whose sum leaves the offset's range, sbrk
   of the smallest number, futimes with microseconds beyond a second). */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/time.h>
#include <unistd.h>

/* (Declared here: not every C library's headers have all three.) */
void *pvalloc(size_t size);
void *sbrk(intptr_t increment);
int futimes(int descriptor, const struct timeval times[2]);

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
    return 0;
}

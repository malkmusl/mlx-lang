// A malloc the system cannot satisfy returns NULL with ENOMEM and says
// nothing: mlxlibc's page allocator wrote "out of memory" to the
// program's stderr for each, which glibc never does (programs probe
// sizes this way). stderr is part of the expected output here.
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

int main(void) {
    const size_t sizes[] = {SIZE_MAX / 2, SIZE_MAX / 4, (size_t)1 << 60, (size_t)1 << 50};
    for (int i = 0; i < 4; i++) {
        errno = 0;
        void *p = malloc(sizes[i]);
        printf("malloc %d: %s %d\n", i, p ? "block" : "NULL", errno);
        free(p);
        void *small = malloc(16);
        errno = 0;
        void *q = realloc(small, sizes[i]);
        printf("realloc %d: %s %d\n", i, q ? "block" : "NULL", errno);
        free(q ? q : small);
        errno = 0;
        void *r = calloc(sizes[i] / 16, 16);
        printf("calloc %d: %s %d\n", i, r ? "block" : "NULL", errno);
        free(r);
    }
    void *after = malloc(100);
    printf("after: %s\n", after ? "block" : "NULL");
    free(after);
    fflush(stdout);
    return 0;
}

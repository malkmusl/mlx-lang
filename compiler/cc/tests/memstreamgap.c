// open_memstream: a seek past the end and a write leave zeros in the
// gap. mlxlibc left what the recycled heap block held (here 0xff) in
// the buffer it hands the caller.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

FILE *open_memstream(char **, size_t *);

static void dump(const char *label, const char *buffer, size_t size) {
    printf("%s %zu", label, size);
    for (size_t i = 0; i < size; i++) printf(" %02x", (unsigned char)buffer[i]);
    printf("\n");
}

int main(void) {
    for (int round = 0; round < 3; round++) {
        void *junk[16];
        for (int i = 0; i < 16; i++) {
            junk[i] = malloc(70 + 60 * round);
            memset(junk[i], 0xff, 70 + 60 * round);
        }
        for (int i = 0; i < 16; i++) free(junk[i]);
        char *buffer = 0;
        size_t size = 0;
        FILE *m = open_memstream(&buffer, &size);
        fputs("ab", m);
        fseek(m, 8, SEEK_SET);
        fputc('d', m);
        fflush(m);
        dump("flush", buffer, size);
        fseek(m, 40 + 50 * round, SEEK_SET);
        fputs("xyz", m);
        fclose(m);
        dump("close", buffer, size);
        free(buffer);
    }
    return 0;
}

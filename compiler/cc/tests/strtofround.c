// strtof rounds the text once, to float, and sets ERANGE as the float
// result has it; scanf's %f into a float* the same. mlxlibc rounded to
// double first and then to float: 1.000000059604644775390625000000001,
// just above a float midpoint, became the double on the midpoint and
// then went to even (0x1p+0, glibc 0x1.000002p+0); 1e39 gave inf and
// 1e-50 gave 0 with errno 0 (glibc ERANGE).
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *cases[] = {
#include "strtofround.inc"
    0,
};

int main(void) {
    for (int i = 0; cases[i]; i++) {
        for (int sign = 0; sign < 2; sign++) {
            static char text[400];
            snprintf(text, sizeof text, "%s%s", sign ? "-" : "", cases[i]);
            errno = 0;
            char *end;
            float value = strtof(text, &end);
            int saved = errno;
            unsigned bits;
            memcpy(&bits, &value, sizeof bits);
            float scanned = 0;
            int n = sscanf(text, "%f", &scanned);
            unsigned scanned_bits;
            memcpy(&scanned_bits, &scanned, sizeof scanned_bits);
            printf("%d%c %08x %d %d %d %d\n", i, sign ? '-' : '+', bits, saved, (int)(end - text) == (int)strlen(text), n, scanned_bits == bits);
        }
    }
    return 0;
}

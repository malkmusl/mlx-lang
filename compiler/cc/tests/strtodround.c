// strtod rounds correctly however many digits the text has: at a
// midpoint between two doubles to even, a digit past it up, one short of
// it down, up to 1119 digits long, at DBL_MAX, at the subnormals' edges.
// mlxlibc kept 19 digits and a sticky bit, which cannot tell on which
// side of a midpoint the value lies: 1.000000000000000111022302462515654
// 042363166809082031251 (above 1 + 2^-53) gave 1, and 78 of 200000
// random 1-to-40-digit strings were one ulp off glibc.
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *cases[] = {
#include "strtodround.inc"
    0,
};

int main(void) {
    for (int i = 0; cases[i]; i++) {
        for (int sign = 0; sign < 2; sign++) {
            static char text[1200];
            snprintf(text, sizeof text, "%s%s", sign ? "-" : "", cases[i]);
            errno = 0;
            char *end;
            double value = strtod(text, &end);
            unsigned long long bits;
            memcpy(&bits, &value, sizeof bits);
            printf("%d%c %016llx %d %d\n", i, sign ? '-' : '+', bits, errno, (int)(end - text) == (int)strlen(text));
        }
    }
    return 0;
}

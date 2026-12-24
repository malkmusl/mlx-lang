// wcstombs and wcsrtombs refuse a surrogate (EILSEQ, -1) as wcrtomb
// does. mlxlibc wrote it out as three CESU-8 bytes (4 with the 'A').
#include <errno.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

size_t wcsrtombs(char *, const wchar_t **, size_t, mbstate_t *);

int main(void) {
    if (!setlocale(LC_ALL, "C.UTF-8")) {
        printf("no locale\n");
        return 1;
    }
    const wchar_t cases[][3] = {{0xD800, 'A', 0}, {'A', 0xDFFF, 0}, {0xDBFF, 0xDC00, 0}, {0xD7FF, 'A', 0}, {0xE000, 'A', 0}, {0x10FFFF, 0, 0}};
    for (int i = 0; i < 6; i++) {
        char out[16];
        errno = 0;
        size_t r = wcstombs(out, cases[i], sizeof out);
        int saved = errno;
        errno = 0;
        size_t counted = wcstombs(NULL, cases[i], 0);
        printf("%d: %zd %d, counted %zd %d\n", i, (ssize_t)r, saved, (ssize_t)counted, errno);
        const wchar_t *source = cases[i];
        mbstate_t state;
        memset(&state, 0, sizeof state);
        errno = 0;
        r = wcsrtombs(out, &source, sizeof out, &state);
        printf("   wcsrtombs %zd %d\n", (ssize_t)r, errno);
    }
    return 0;
}

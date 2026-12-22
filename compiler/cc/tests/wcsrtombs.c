// wcsrtombs and wcsnrtombs leave *src at the first code not converted
// when the output limit (or the count) stops them, and set it to NULL
// only once the NUL is stored. mlxlibc set it to NULL whenever fewer
// bytes than the limit were written, so a character that did not fit
// ended the string for a caller looping on src.
#include <errno.h>
#include <locale.h>
#include <stdio.h>
#include <string.h>
#include <wchar.h>

size_t wcsrtombs(char *, const wchar_t **, size_t, mbstate_t *);
size_t wcsnrtombs(char *, const wchar_t **, size_t, size_t, mbstate_t *);

static void show(const char *label, size_t r, const wchar_t *source, const wchar_t *start, const char *out) {
    printf("%s %zd %d", label, (ssize_t)r, source ? (int)(source - start) : -1);
    if (r != (size_t)-1) {
        printf(" [");
        for (size_t i = 0; i < r; i++) printf("%02x", (unsigned char)out[i]);
        printf("]");
    }
    printf("\n");
}

int main(void) {
    if (!setlocale(LC_ALL, "C.UTF-8")) {
        printf("no locale\n");
        return 1;
    }
    const wchar_t *text = L"abcd\u00e9f\u20ac";
    for (size_t limit = 0; limit <= 12; limit++) {
        const wchar_t *source = text;
        mbstate_t state;
        memset(&state, 0, sizeof state);
        char out[16];
        memset(out, 'X', sizeof out);
        size_t r = wcsrtombs(out, &source, limit, &state);
        char label[32];
        snprintf(label, sizeof label, "limit %zu", limit);
        show(label, r, source, text, out);
    }
    for (size_t count = 0; count <= 8; count++) {
        const wchar_t *source = text;
        mbstate_t state;
        memset(&state, 0, sizeof state);
        char out[16];
        size_t r = wcsnrtombs(out, &source, count, sizeof out, &state);
        char label[32];
        snprintf(label, sizeof label, "count %zu", count);
        show(label, r, source, text, out);
    }
    // A loop that converts a piece at a time, as callers do.
    const wchar_t *source = text;
    mbstate_t state;
    memset(&state, 0, sizeof state);
    char out[4];
    int pieces = 0;
    while (source && pieces < 10) {
        size_t r = wcsrtombs(out, &source, 3, &state);
        printf("piece %zd:", (ssize_t)r);
        for (size_t i = 0; i < r; i++) printf(" %02x", (unsigned char)out[i]);
        printf("\n");
        pieces++;
    }
    // Counting only leaves src alone; an invalid code stops at itself.
    source = text;
    printf("counted %zd %d\n", (ssize_t)wcsrtombs(NULL, &source, 0, &state), (int)(source - text));
    const wchar_t bad[] = {'a', 'b', 0xDC00, 'c', 0};
    source = bad;
    errno = 0;
    size_t r = wcsrtombs(out, &source, sizeof out, &state);
    printf("bad %zd %d %d\n", (ssize_t)r, errno, source ? (int)(source - bad) : -1);
    return 0;
}

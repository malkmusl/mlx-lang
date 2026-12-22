// mbrtowc and mbrlen go on from the bytes an mbstate_t keeps, and reject
// overlong forms and surrogates as EILSEQ (mlxlibc also codes above
// U+10FFFF, as RFC 3629 asks; glibc decodes those, so they are not here).
// mlxlibc forgot the bytes of an incomplete sequence (the next byte was
// EILSEQ) and decoded E0 80 AF as '/' and ED A0 80 as U+D800.
#include <errno.h>
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

int mbsinit(const mbstate_t *);
size_t mbrlen(const char *, size_t, mbstate_t *);

static void one(const char *label, const char *bytes, size_t length) {
    mbstate_t state;
    memset(&state, 0, sizeof state);
    wchar_t wc = 0;
    errno = 0;
    size_t r = mbrtowc(&wc, bytes, length, &state);
    printf("%s %zd %x %d\n", label, (ssize_t)r, (unsigned)wc, errno);
}

int main(void) {
    if (!setlocale(LC_ALL, "C.UTF-8")) {
        printf("no locale\n");
        return 1;
    }
    // Byte at a time, through every length of sequence.
    const char *text = "a\xC3\xA9\xE2\x82\xAC\xF0\x9F\x98\x80z";
    mbstate_t state;
    memset(&state, 0, sizeof state);
    for (size_t i = 0; text[i]; i++) {
        wchar_t wc = 0;
        size_t r = mbrtowc(&wc, text + i, 1, &state);
        printf("byte %zu: %zd %x init %d\n", i, (ssize_t)r, (unsigned)wc, mbsinit(&state) != 0);
    }
    // Two bytes, then the rest; and mbrlen with its own state.
    memset(&state, 0, sizeof state);
    wchar_t wc = 0;
    size_t r = mbrtowc(&wc, "\xF0\x9F", 2, &state);
    printf("split %zd", (ssize_t)r);
    r = mbrtowc(&wc, "\x98\x80!", 3, &state);
    printf(" %zd %x\n", (ssize_t)r, (unsigned)wc);
    memset(&state, 0, sizeof state);
    r = mbrlen("\xE2", 1, &state);
    printf("mbrlen %zd", (ssize_t)r);
    r = mbrlen("\x82\xAC", 2, &state);
    printf(" %zd\n", (ssize_t)r);
    // A bad byte after a kept one.
    memset(&state, 0, sizeof state);
    errno = 0;
    r = mbrtowc(&wc, "\xE2", 1, &state);
    printf("bad %zd", (ssize_t)r);
    r = mbrtowc(&wc, "A", 1, &state);
    printf(" %zd %d\n", (ssize_t)r, errno);
    // Zero bytes given.
    memset(&state, 0, sizeof state);
    printf("empty %zd\n", (ssize_t)mbrtowc(&wc, "x", 0, &state));
    one("overlong-2", "\xC0\xAF", 2);
    one("overlong-3", "\xE0\x80\xAF", 3);
    one("overlong-4", "\xF0\x80\x80\xAF", 4);
    one("surrogate", "\xED\xA0\x80", 3);
    one("surrogate-low", "\xED\xBF\xBF", 3);
    one("lowest-3", "\xE0\xA0\x80", 3);
    one("before-surrogates", "\xED\x9F\xBF", 3);
    one("lowest-4", "\xF0\x90\x80\x80", 4);
    one("highest", "\xF4\x8F\xBF\xBF", 4);
    one("nul", "", 1);
    // mbstowcs decodes the same way.
    wchar_t wide[8];
    errno = 0;
    printf("mbstowcs %zd %d\n", (ssize_t)mbstowcs(wide, "a\xE0\x80\xAF", 8), errno);
    size_t count = mbstowcs(wide, "a\xE2\x82\xAC", 8);
    printf("mbstowcs %zd %x\n", (ssize_t)count, (unsigned)wide[1]);
    return 0;
}

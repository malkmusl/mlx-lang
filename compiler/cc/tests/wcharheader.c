// <wchar.h> declares what mlxlibc exports of it, and <stdio.h>
// open_memstream (and no fmemopen, which mlxlibc lacks: a program using
// it linked and ended at start with `undefined symbol: fmemopen`).
// Undeclared, wcsdup's and wcschr's pointers were cut to an int and
// open_memstream's FILE * crashed fprintf; mlx-cc warned of implicit
// declarations, which tools/check_cc.sh takes for a failure.
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

int main(void) {
    setlocale(LC_ALL, "C.UTF-8");
    const wchar_t *text = L"hello, wide world";
    wchar_t *copy = wcsdup(text);
    printf("wcsdup %d %zu\n", wcscmp(copy, text), wcsnlen(copy, 5));
    printf("wcschr %d wcsrchr %d wcsstr %d\n", (int)(wcschr(copy, L'w') - copy), (int)(wcsrchr(copy, L'o') - copy), (int)(wcsstr(copy, L"world") - copy));
    wchar_t buffer[32];
    wmemset(buffer, L'x', 32);
    wmemcpy(buffer, text, 5);
    buffer[5] = 0;
    wmemmove(buffer + 1, buffer, 4);
    printf("wmem %ls %d %d\n", buffer, wmemcmp(buffer, L"hhell", 5), wmemchr(buffer, L'l', 5) != 0);
    wcsncpy(buffer, L"ab", 4);
    wcscat(buffer, L"cd");
    printf("wcscat %ls %d %zu\n", buffer, wcsncmp(buffer, L"abcz", 3), wcscspn(buffer, L"dc"));
    wchar_t *end;
    const wchar_t *number = L" -123z";
    long value = wcstol(number, &end, 10);
    printf("wcstol %ld %d\n", value, (int)(end - number));
    mbstate_t state;
    memset(&state, 0, sizeof state);
    const char *source = "caf\xC3\xA9";
    wchar_t wide[8];
    size_t n = mbsrtowcs(wide, &source, 8, &state);
    printf("mbsrtowcs %zu %x %d init %d\n", n, (unsigned)wide[3], source == 0, mbsinit(&state));
    const wchar_t *wsource = wide;
    char narrow[16];
    n = wcsrtombs(narrow, &wsource, sizeof narrow, &state);
    printf("wcsrtombs %zu %s %d\n", n, narrow, wsource == 0);
    printf("btowc %u wctob %d mbrlen %zd\n", (unsigned)btowc('A'), wctob(L'B'), (ssize_t)mbrlen("\xC3\xA9", 2, &state));
    char *memory = 0;
    size_t size = 0;
    FILE *stream = open_memstream(&memory, &size);
    fprintf(stream, "%s %d", "memstream", 42);
    fclose(stream);
    printf("open_memstream %zu %s\n", size, memory);
    free(memory);
    free(copy);
    return 0;
}

// MB_CUR_MAX covers what wcrtomb writes: mlxlibc encodes UTF-8 (up to 4
// bytes) in every locale but said 1, so a buffer of n * MB_CUR_MAX bytes
// overflowed. (glibc says 6 in C.UTF-8; the test asks for enough.)
#include <locale.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

size_t __ctype_get_mb_cur_max(void);

int main(void) {
    if (!setlocale(LC_ALL, "C.UTF-8")) {
        printf("no locale\n");
        return 1;
    }
    const wchar_t codes[] = {L'a', 0xE9, 0x20AC, 0x1F600, 0x10FFFF};
    size_t longest = 0;
    for (int i = 0; i < 5; i++) {
        char out[16];
        mbstate_t state;
        memset(&state, 0, sizeof state);
        size_t n = wcrtomb(out, codes[i], &state);
        if (n > longest) longest = n;
    }
    printf("longest %zu, MB_CUR_MAX enough %d, function enough %d\n", longest, MB_CUR_MAX >= longest, __ctype_get_mb_cur_max() >= longest);
    // n * MB_CUR_MAX bytes hold n characters.
    const wchar_t *text = L"\U0001F600\U0001F600\U0001F600";
    size_t size = wcslen(text) * MB_CUR_MAX + 1;
    char *buffer = malloc(size);
    size_t written = wcstombs(buffer, text, size);
    printf("wrote %zu of %s\n", written, written != (size_t)-1 && written < size ? "enough" : "too few");
    free(buffer);
    return 0;
}

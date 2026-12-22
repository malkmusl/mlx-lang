// wcstol reads as strtol does: it saturates at LONG_MAX and LONG_MIN with
// ERANGE, and after a "0x" with no hex digit the number is the 0 (end
// at the x). mlxlibc wrapped (99999999999999999999 gave
// 7766279631452241919, errno 0) and put end at the start for "0xg".
#include <errno.h>
#include <stdio.h>
#include <wchar.h>

long wcstol(const wchar_t *, wchar_t **, int);

int main(void) {
    static const struct { const wchar_t *text; int base; } cases[] = {
        {L"99999999999999999999", 10}, {L"-9223372036854775809", 10}, {L"9223372036854775807", 10},
        {L"-9223372036854775808", 10}, {L"9223372036854775808", 0}, {L"  \t+42xyz", 10},
        {L"0xg", 16}, {L"0xg", 0}, {L"0x1F", 0}, {L"0X1f", 16}, {L"017", 0}, {L"08", 0},
        {L"zz", 36}, {L"-", 10}, {L"", 10}, {L"abc", 10}, {L"12\u00e9", 10}, {L"\u3000 7", 10},
        {L"7fffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff!", 16},
        {L"-000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000012", 10},
        {0, 0},
    };
    for (int i = 0; cases[i].text; i++) {
        wchar_t *end = 0;
        errno = 0;
        long value = wcstol(cases[i].text, &end, cases[i].base);
        printf("%d: %ld %d end %d\n", i, value, errno, (int)(end - cases[i].text));
    }
    return 0;
}

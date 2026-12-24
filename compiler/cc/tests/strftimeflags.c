// strftime's flags and widths, as glibc takes them (POSIX.1-2008 has
// the width and the 0 and + flags; -, _, ^ and # are GNU's): no
// padding, spaces, zeros, upper case, the other case, and a width for
// numbers and text. mlxlibc printed them as they were written
// ("%-d" stayed "%-d").
#include <stdio.h>
#include <time.h>

int main(void) {
    const time_t when = 1704164645; // Tuesday 2 January 2024, 03:04:05 UTC
    struct tm tm;
    gmtime_r(&when, &tm);
    const char *patterns[] = {
        "%-d|%-m|%-H|%-M|%-j|%-e", "%_d|%_m|%_H|%_j|%e", "%0e|%0k|%0l", "%^a|%^A|%^b|%^B|%^p",
        "%#a|%#B|%#p|%#Z", "%3d|%10Y|%5H|%1d", "%_5Y|%-5d|%_10j", "%10a|%-10A|%010b|%3Z",
        "%^10B|%#10p", "%a %b %e %H:%M:%S %Y", "%Ey|%Od|%EC|%OH", "%5e|%_3e|%-3e|%04e", "%%|%-%", 0,
    };
    char buffer[128];
    for (int i = 0; patterns[i]; i++) {
        size_t length = strftime(buffer, sizeof buffer, patterns[i], &tm);
        printf("%-28s [%s] %zu\n", patterns[i], buffer, length);
    }
    return 0;
}

// printf's positional arguments (POSIX %n$ and *m$, what gettext
// catalogs use to reorder a sentence's arguments). mlxlibc read the
// digits as the width and printed "%2$s %1$s" as "%$s %$s".
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

static void viaList(const char *pattern, ...) {
    char out[256];
    va_list list;
    va_start(list, pattern);
    int n = vsnprintf(out, sizeof out, pattern, list);
    va_end(list);
    printf("v %d [%s]\n", n, out);
}

int main(void) {
    char out[256];
    int n = snprintf(out, sizeof out, "%2$s %1$s", "world", "hello");
    printf("%d [%s]\n", n, out);
    n = snprintf(out, sizeof out, "%3$d %1$s %2$.2f %1$s", "x", 2.5, 42);
    printf("%d [%s]\n", n, out);
    n = snprintf(out, sizeof out, "%1$*2$d|%1$-*2$d|%3$.*4$f", 7, 5, 3.14159, 2);
    printf("%d [%s]\n", n, out);
    n = snprintf(out, sizeof out, "%2$Lg %1$g %3$c %4$lld %5$p %6$x", 1.5, (long double)2.25, 'z', -9000000000LL, (void *)0, 255u);
    printf("%d [%s]\n", n, out);
    // Doubles and integers interleaved past the registers (16 arguments).
    n = snprintf(out, sizeof out, "%16$d %15$g %14$d %13$g %12$d %11$g %10$d %9$g %8$d %7$g %6$d %5$g %4$d %3$g %2$d %1$g",
                 1.0, 2, 3.0, 4, 5.0, 6, 7.0, 8, 9.0, 10, 11.0, 12, 13.0, 14, 15.0, 16);
    printf("%d [%s]\n", n, out);
    int count = 0;
    n = snprintf(out, sizeof out, "%2$s%1$n|%3$s", &count, "abc", "def");
    printf("%d [%s] %d\n", n, out, count);
    n = snprintf(out, sizeof out, "100%% %1$s %%", "sure");
    printf("%d [%s]\n", n, out);
    viaList("%2$s-%1$d-%2$s", 9, "list");
    viaList("%3$.1f %1$d %2$d", 1, 2, 0.25);
    return 0;
}

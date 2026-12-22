// scanf's floating conversions store by the length modifier alone: a
// float* for %a %e %f %g in either case, a double* with l. mlxlibc
// stored a double (8 bytes) for %E %F %G %A without l, into the float
// and the 4 bytes after it.
#include <stdio.h>

int main(void) {
    const char *patterns[] = {"%e", "%E", "%f", "%F", "%g", "%G", "%a", "%A", 0};
    for (int i = 0; patterns[i]; i++) {
        struct { float f; float g; } st = {0, 42.0f};
        int n = sscanf("1.5", patterns[i], &st.f);
        printf("%s %d %g %g\n", patterns[i], n, st.f, st.g);
    }
    const char *doubles[] = {"%le", "%lE", "%lf", "%lF", "%lg", "%lG", "%la", "%lA", 0};
    for (int i = 0; doubles[i]; i++) {
        struct { double d; double e; } st = {0, 42.0};
        int n = sscanf("-2.25e3", doubles[i], &st.d);
        printf("%s %d %g %g\n", doubles[i], n, st.d, st.e);
    }
    return 0;
}

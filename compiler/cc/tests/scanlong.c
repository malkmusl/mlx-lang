// scanf's %Lf %Le %Lg %La fill a long double (the x87 format's 10
// bytes). mlxlibc took L for l and wrote a double's 8 bytes into it,
// leaving the sign and exponent word as it was: 1.5 read back as 0.
#include <stdio.h>
#include <string.h>

int main(void) {
    const char *patterns[] = {"%Lf", "%Le", "%LE", "%Lg", "%LG", "%La", "%LF", 0};
    const char *inputs[] = {"1.5", "-0.1", "1e4000", "0x1.8p-16400", "inf", 0};
    for (int i = 0; patterns[i]; i++) {
        for (int j = 0; inputs[j]; j++) {
            long double ld = 0;
            int n = sscanf(inputs[j], patterns[i], &ld);
            unsigned char bytes[10];
            memcpy(bytes, &ld, 10);
            printf("%s %s %d", patterns[i], inputs[j], n);
            for (int k = 9; k >= 0; k--) printf(k == 9 ? " %02x" : "%02x", bytes[k]);
            printf("\n");
        }
    }
    long double a = 0, b = 0;
    long long c = 0;
    int n = sscanf("2.5 7 -3.25", "%Lg %Ld %Lf", &a, &c, &b);
    printf("%d %d %lld %d\n", n, (int)(a * 4), c, (int)(b * 4));
    return 0;
}

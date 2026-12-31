// strtold and %La: 20000 texts, each line the value's ten bytes, where the
// number ended and errno. strtold returns on the x87 stack, so the loader
// makes it, and only a program under the loader can call it:
// tools/check_mlxlibc.sh runs this one on glibc and under the loader and
// compares what they print. (tests/text.c compares far more by way of
// sscanf's %Lf, which reads the text with the same code.)
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static unsigned long state = 88172645463325252ul;
static unsigned below(unsigned n) {
    state ^= state << 13; state ^= state >> 7; state ^= state << 17;
    return (unsigned)((state >> 20) % n);
}
static void line(const char *text) {
    char *end; unsigned long low; unsigned short high; errno = 0;
    long double value = strtold(text, &end); int number = errno;
    memcpy(&low, &value, 8); memcpy(&high, (char *)&value + 8, 2);
    printf("%s: %04x %016lx to %d errno %d %La %.*La\n", text, high, low, (int)(end - text), number, value, (int)below(18), value);
}
int main(void) {
    static const char *const texts[] = {
        "0", "-0", "1.5", " +2.5e3x", "x", ".", "-", "1e", "1e+", "0x", "0x.8", "0x1p", "inf", "-Infinity", "nan", "1e4932", "1.2e4932", "-1e5000", "1e-5000", "1e999999999999", "0e9999",
        "0x1p16383", "0x1p16384", "0x1p-16382", "0x1p-16445", "0x1p-16446", "0x1.8p-16446", "0x1.8p-16445", "0x0p99999", "3.3621031431120935063e-4932", "3.362103143112093506e-4932", "1e-4940", "2.5e-4951", "1.8e-4951",
        "1.189731495357231765e+4932", "1.18973149535723176508575932662800702e+4932", "1.00000000000000000005421010862427522170037264004349708557128906250", "1.00000000000000000005421010862427522170037264004349708557128906251",
        "1.00000000000000000016263032587282566510111792013049125671386718750", "1.00000000000000000016263032587282566510111792013049125671386718749", "0x1.00000000000000010000000000000000000000000000000000000000000000000001", "0x1.0000000000000001", "0x1.0000000000000003",
        "0x0.ffffffffffffffffp-16382", "0x0.ffffffffffffffff7p-16382", "0x0.ffffffffffffffff8p-16382", "0x0.ffffffffffffffffcp-16382", "0x0.fffffffffffffffep-16382", "0x0.fffffffffffffffdp-16382", "3.36210314311209350617e-4932", "3.36210314311209350608e-4932",
    };
    for (unsigned i = 0; i < sizeof texts / sizeof *texts; i++) line(texts[i]);
    for (int i = 0; i < 20000; i++) {
        char text[200]; int at = 0, digits = 1 + below(below(2) ? 20 : 90), hexadecimal = below(6) == 0;
        if (hexadecimal) at = sprintf(text, "0x%x", 1 + below(15));
        else text[at++] = '1' + below(9);
        text[at++] = '.';
        while (digits--) text[at++] = "0123456789abcdef"[below(hexadecimal ? 16 : 10)];
        if (hexadecimal) sprintf(text + at, "p%d", below(2) ? (int)below(33000) - 16500 : (int)below(80) - 16450);
        else if (below(3)) sprintf(text + at, "e%d", below(2) ? (int)below(60) - 30 : below(2) ? (int)below(30) - 4956 : (int)below(9900) - 4950);
        else text[at] = 0;
        line(text);
    }
    return 0;
}

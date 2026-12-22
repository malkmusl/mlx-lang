/* Unary plus promotes its operand (C11 6.5.3.3p2): +c is an int. */
#include <stdio.h>
#include <stdbool.h>
#define KIND(e) _Generic((e), char: "char", signed char: "schar", unsigned char: "uchar", short: "short", \
    unsigned short: "ushort", bool: "bool", int: "int", unsigned: "unsigned", long: "long", float: "float", \
    double: "double", char *: "char *", default: "other")
struct Bits { unsigned five : 5; unsigned all : 32; } bits = { 31, ~0u };
enum Color { Red, Green } color = Green;
static const int whole = +'a' + +(unsigned char)200;
char room[+3];
int main(void) {
    volatile unsigned char byte = 200;
    volatile short word = -129;
    char text[4] = "abc";
    unsigned char c = byte;
    printf("%s %s %s %s %s\n", KIND(+c), KIND(+word), KIND(+(bool)1), KIND(+(signed char)1), KIND(+(unsigned short)1));
    printf("%s %s %s %s %s %s\n", KIND(+1u), KIND(+1L), KIND(+1.5f), KIND(+1.5), KIND(+bits.five), KIND(+bits.all));
    printf("%d %d %d %d\n", (int)sizeof(+c), (int)sizeof(+word), (int)sizeof(+(bool)1), (int)sizeof(+color));
    printf("%d %d %d %d\n", +c << 1, +word, (+c + 100) / 2, whole);
    __typeof__(+c) sum = c;
    sum += 100;
    printf("%d %d\n", sum, (int)sizeof room);
    printf("%d %g %d\n", +bits.five - 32 < 0, +0.5f, +text[1]);
    return 0;
}

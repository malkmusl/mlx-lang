// The constants of an equality chain (`x == a || x == b || ...`, tested
// as one set, ir.equalitySet) each have the value of their own type
// before they are converted to the comparison's: `-1u` is 4294967295
// where a long is compared with it, `(_Bool)256` is 1.
#include <stdio.h>
#define NOINLINE __attribute__((noinline))

NOINLINE static int isUnsigned(long x) { return x == -1u || x == -2u; }
NOINLINE static int isNone(unsigned long x) { return x != -1u && x != -2u; }
NOINLINE static int isHalf(long x) { return x == -0x80000000 || x == -0x7fffffff; } // 2147483648, -2147483647
NOINLINE static int isTruth(int x) { return x == (_Bool)256 || x == 3 || x == 5; }
NOINLINE static int isTwo(int x) { return x == (_Bool)2 || x == 3 || x == 5; }
NOINLINE static int isByte(int x) { return x == (unsigned char)-1 || x == (signed char)255 || x == (short)65537; } // 255, -1, 1
NOINLINE static int isNarrow(unsigned x) { return x == (unsigned short)-1 || x == (unsigned)(short)-2 || x == -(unsigned short)3; }
NOINLINE static int isWide(unsigned long x) { return x == -1l || x == -(unsigned long)2 || x == -3; }
NOINLINE static int isCharacter(char c) { return c == -1 || c == 'a' || c == (char)200; }

int main(void) {
    printf("%d %d %d %d\n", isUnsigned(4294967295L), isUnsigned(-1L), isUnsigned(4294967294L), isUnsigned(-2L));
    printf("%d %d\n", isNone(4294967295UL), isNone(-1UL));
    printf("%d %d %d\n", isHalf(2147483648L), isHalf(-2147483648L), isHalf(-2147483647L));
    printf("%d %d %d %d\n", isTruth(1), isTruth(0), isTwo(1), isTwo(2));
    printf("%d %d %d %d\n", isByte(255), isByte(-1), isByte(1), isByte(0));
    printf("%d %d %d %d\n", isNarrow(65535), isNarrow(-2u), isNarrow(-3u), isNarrow(65533));
    printf("%d %d %d %d\n", isWide(-1ul), isWide(-2ul), isWide(-3ul), isWide(4294967295ul));
    printf("%d %d %d %d\n", isCharacter(-1), isCharacter('a'), isCharacter((char)200), isCharacter(0));
    return 0;
}

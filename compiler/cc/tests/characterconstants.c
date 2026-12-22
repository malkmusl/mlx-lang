// Character constants of several characters (C11 6.4.4.4p10, as gcc and
// clang have them: eight bits each, the first the highest, the last four
// of more), escapes in them, and prefixed ones; the same in #if.
#include <stdio.h>
#include <wchar.h>
#include <uchar.h>
enum { RIFF = 'RIFF', LIST = 'LIST' };
static const char *chunk(unsigned tag) {
    switch (tag) {
    case RIFF: return "riff";
    case LIST: return "list";
    case 'fmt ': return "fmt";
    case '\0ab\n': return "escapes";
    }
    return "none";
}
#define TAG(a, b, c, d) ((unsigned)(a) << 24 | (b) << 16 | (c) << 8 | (d))
#if 'ab' == 0x6162 && 'RIFF' == 0x52494646 && '\xff' < 0 && '\377a' == 0xff61
#define AGREES "#if agrees"
#else
#define AGREES "#if differs"
#endif
int main(void) {
    printf("%x %x %x %x\n", 'ab', 'abc', 'abcd', 'RIFF');
    printf("%d %d %d %d\n", '\xff', '\377', '\xff\xff', '\xff\xff\xff\xff');
    printf("%x %x %x %x\n", '\0a', '\'"', '\\\?', 'a\x41\101');
    printf("%s %s %s %s %s\n", chunk('RIFF'), chunk(TAG('L', 'I', 'S', 'T')), chunk('fmt '), chunk(0x61620a), chunk('data'));
    printf("%x %x %x %x\n", (unsigned)L'\xffffffff', (unsigned)u'\u20ac', (unsigned)U'\U0001f600', (unsigned)L'é');
    printf("%d %d %d\n", L'\xffffffff' < 0, u'\xffff' > 0, (int)sizeof 'ab');
    puts(AGREES);
    return 0;
}

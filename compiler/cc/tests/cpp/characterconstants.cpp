// In C++ a constant of one character is a char, one of several an int
// ([lex.ccon]).
#include <stdio.h>
static const char *which(char) { return "char"; }
static const char *which(int) { return "int"; }
static const char *which(wchar_t) { return "wchar_t"; }
static const char *which(char16_t) { return "char16_t"; }
static const char *which(char32_t) { return "char32_t"; }
template <int Tag> struct Chunk { static constexpr int size = sizeof('ab') + (Tag == 'data'); };
constexpr unsigned tag(const char (&s)[5]) { return (unsigned)s[0] << 24 | s[1] << 16 | s[2] << 8 | s[3]; }
static_assert(tag("RIFF") == 'RIFF' && 'ab' == 24930 && '\xff' == -1);
int main() {
    auto one = 'a';
    auto two = 'ab';
    printf("%s %s %s %s %s %s %s\n", which('a'), which('ab'), which('\xff'), which('\0\1'), which(L'a'), which(u'a'), which(U'a'));
    printf("%d %d %d %x %d %d\n", (int)sizeof one, (int)sizeof two, one, two, Chunk<'data'>::size, Chunk<'dat'>::size);
    return 0;
}

// A call whose arguments are more than 64 words (structs passed by value
// are their words), and the values it reads past the 64th: WebCore's
// TimingFunction::cssText makes `cubic-bezier(x1, y1, x2, y2)` with
// makeString("cubic-bezier("_s, FormattedCSSNumber::create(x1), ", "_s,
// ...), four numbers of 336 bytes (42 words) each by value. The register
// pass read only the first 64 operands of an instruction, so the last
// ", "_s (its characters' address, read in its strlen loop and then only
// as a word on the stack after the numbers) seemed dead after the loop:
// it was kept in r11 across the calls making the numbers, and Voyager
// crashed copying from the length of the first number (0x3, 0x4). The
// optimizer's dropExtends read as few: an unsigned sum passed after such
// structs lost its extend (4294967297 for 0xffffffff + 2).
#include <cstdio>
#include <cstddef>
#include <string>

struct Text {
    const char* characters;
    size_t length;
};

// As WTF's ASCIILiteral::fromLiteralUnsafe: the length counted by a
// loop of an inline function (std::char_traits<char>::length).
inline Text text(const char* characters) { return Text { characters, std::char_traits<char>::length(characters) }; }

// FormattedCSSNumber's shape: a buffer of 329 bytes and its length.
struct Number {
    char digits[329];
    unsigned length;
};

__attribute__((noinline)) Number number(double value)
{
    Number result;
    result.length = snprintf(result.digits, sizeof result.digits, "%g", value);
    return result;
}

static size_t written = 0;
static char out[512];

static void put(const Text& t)
{
    if (t.characters == nullptr || (size_t)t.characters < 4096) {
        written += snprintf(out + written, sizeof out - written, "<bad text %zu>", t.length);
        return;
    }
    written += snprintf(out + written, sizeof out - written, "%.*s", (int)t.length, t.characters);
}
static void put(const Number& n) { written += snprintf(out + written, sizeof out - written, "%.*s", (int)n.length, n.digits); }
static void put(char c) { written += snprintf(out + written, sizeof out - written, "%c", c); }

// A result returned through memory (the hidden first argument), as
// WTF::String is: one register fewer for the arguments.
struct Result {
    Result() { }
    Result(const Result&) { }
    ~Result() { }
};

// As WTF::makeString(StringTypes... strings): the pack by value.
template<typename... Parts>
__attribute__((noinline)) Result makeString(Parts... parts)
{
    written = 0;
    (put(parts), ...);
    puts(out);
    return Result();
}

// The same in C's terms: two numbers, the last text on the stack.
__attribute__((noinline)) void show(int first, Text a, Number b, Text c, Number d, Text e)
{
    printf("%d %s|%s|%s|%s|%s\n", first, a.characters, b.digits, c.characters, d.digits, e.characters);
}

// Values past the 64th word that the optimizer extends: unsigned
// arithmetic wraps at 32 bits.
__attribute__((noinline)) void wide(long r1, long r2, long r3, long r4, long r5, long r6, Number a, Number b, long sum, long product)
{
    printf("%ld %ld %ld %ld %ld %ld %s %s %ld %ld\n", r1, r2, r3, r4, r5, r6, a.digits, b.digits, sum, product);
}

int main(int argc, char**)
{
    makeString(text("cubic-bezier("), number(0.4), text(", "), number(0), text(", "), number(0.2), text(", "), number(1), ')');
    makeString(text("a"), number(0.33), text(", "), number(0.68), text(", "));
    show(7, text("a"), number(1), text(", "), number(2), text("end"));
    unsigned v = (unsigned)argc + 0xfffffffeu;
    wide(1, 2, 3, 4, 5, 6, number(7), number(8), v + 2, v * 3u);
    return 0;
}

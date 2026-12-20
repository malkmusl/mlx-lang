// manyargumentwords.cpp's shape for every kind of call: arguments of
// more than 64 words (two numbers of 336 bytes before the last text, three
// of 2 KiB in huges), where the last text's characters are read in its
// strlen loop and then only as a word past the 64th, after the calls that
// make the numbers. The register pass left such a read out of the value's
// span and kept the address in r11 across those calls (epoch 133): direct,
// through a pointer, virtual, a lambda's, a member function's, a
// constructor's, parameters passed on, in a loop. g++'s output.
#include <cstdio>
#include <cstddef>
#include <string>

struct Text { const char* characters; size_t length; };
inline Text text(const char* c) { return Text { c, std::char_traits<char>::length(c) }; }
struct Number { char digits[329]; unsigned length; };
__attribute__((noinline)) Number number(double v)
{
    Number r;
    r.length = snprintf(r.digits, sizeof r.digits, "%g", v);
    return r;
}
struct Huge { long words[256]; };
__attribute__((noinline)) Huge huge(long seed)
{
    Huge h;
    for (int i = 0; i < 256; i++) h.words[i] = seed * 1000 + i;
    return h;
}
struct Result { Result() { } Result(const Result&) { } ~Result() { } };
static bool good(const char* p) { return p != nullptr && (size_t)p >= 4096; }
static void say(const Text& t)
{
    if (!good(t.characters)) { printf(" <bad %zu>", t.length); return; }
    printf(" %.*s", (int)t.length, t.characters);
}
#define SHOW(tag) do { printf("%s", tag); say(a); printf(" %s", x.digits); say(b); printf(" %s", y.digits); say(c); printf(" %s\n", z.digits); } while (0)

__attribute__((noinline)) Result direct(Text a, Number x, Text b, Number y, Text c, Number z) { SHOW("direct"); return Result(); }
__attribute__((noinline)) long directLong(Text a, Number x, Text b, Number y, Text c, Number z) { SHOW("long"); return 1; }
typedef Result (*Pointer)(Text, Number, Text, Number, Text, Number);
struct Base { virtual Result take(Text, Number, Text, Number, Text, Number) = 0; virtual ~Base() { } };
struct Derived : Base { Result take(Text a, Number x, Text b, Number y, Text c, Number z) override { SHOW("virtual"); return Result(); } };
__attribute__((noinline)) Base* make() { return new Derived; }
struct Holder { Holder(Text a, Number x, Text b, Number y, Text c, Number z) { SHOW("new"); } };
struct Member { int k; __attribute__((noinline)) Result take(Text a, Number x, Text b, Number y, Text c, Number z) { printf("%d ", k); SHOW("member"); return Result(); } };
__attribute__((noinline)) Result huges(Text a, Huge x, Text b, Huge y, Text c, Huge z)
{
    printf("huges"); say(a); printf(" %ld", x.words[255]); say(b); printf(" %ld", y.words[255]); say(c); printf(" %ld\n", z.words[255]);
    return Result();
}

__attribute__((noinline)) void callDirect() { direct(text("a"), number(1), text("pq"), number(2), text("xyz"), number(3)); }
__attribute__((noinline)) void callLong() { directLong(text("a"), number(1), text("pq"), number(2), text("xyz"), number(3)); }
__attribute__((noinline)) void callPointer(int argc) { Pointer p = argc > 0 ? direct : nullptr; p(text("a"), number(4), text("pq"), number(5), text("xyz"), number(6)); }
__attribute__((noinline)) void callVirtual() { Base* b = make(); b->take(text("a"), number(7), text("pq"), number(8), text("xyz"), number(9)); delete b; }
__attribute__((noinline)) void callLambda(int argc)
{
    auto l = [argc](Text a, Number x, Text b, Number y, Text c, Number z) { printf("%d ", argc); SHOW("lambda"); return Result(); };
    l(text("a"), number(1), text("pq"), number(2), text("xyz"), number(3));
}
__attribute__((noinline)) void callNew() { Holder* h = new Holder(text("a"), number(1), text("pq"), number(2), text("xyz"), number(3)); delete h; }
__attribute__((noinline)) void callMember(int argc) { Member m { argc }; m.take(text("a"), number(1), text("pq"), number(2), text("xyz"), number(3)); }
__attribute__((noinline)) void callHuge() { huges(text("a"), huge(1), text("pq"), huge(2), text("xyz"), huge(3)); }
__attribute__((noinline)) void callParameters(const char* p, const char* q, size_t n) { direct(text("a"), number(1), Text { p, n }, number(2), Text { q, n }, number(3)); }
__attribute__((noinline)) void callLoop(int argc)
{
    for (int i = 0; i <= argc; i++) direct(text("a"), number(i), text("pq"), number(i + 1), text("xyz"), number(i + 2));
}
__attribute__((noinline)) void callAfterLoop(int argc)
{
    const char* p = "loop";
    size_t n = 0;
    for (int i = 0; i < argc + 3; i++) n += p[i % 4] == 'o';
    direct(text("a"), number(1), text("pq"), number(2), Text { p, n }, number(3));
}

int main(int argc, char**)
{
    callDirect();
    callLong();
    callPointer(argc);
    callVirtual();
    callLambda(argc);
    callNew();
    callMember(argc);
    callHuge();
    callParameters("param", "other", 5);
    callLoop(argc);
    callAfterLoop(argc);
    return 0;
}

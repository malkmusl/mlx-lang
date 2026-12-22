// Packed structures by value: one with a field that is not at a multiple
// of its size is passed and returned in memory, whatever its size
// (System V 3.2.3), as gcc and clang do. A field across the first and
// the second eightbyte (`char; double`) gave the second one the class of
// an SSE register and one byte, and the code for that wrote over the
// stack. In functions the LIR lowers and in ones only the stack machine
// does (a long double), through ... and va_arg, nested and in arrays;
// fields at multiples of their size and bit-fields stay in registers.
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#pragma pack(push, 1)
struct Nine { char c; double d; };
struct Ten { short s; long l; };
struct Five { char c; int i; };
struct Floats { char c; float f, g; };
struct Pointer { short s; const char *p; };
struct Nested { char c; struct { long l; } in; };
struct Elements { char c; short s[3]; };
struct Repeated { struct Five each[3]; };
struct Tail { long l; char c; };           // aligned: rdi and rsi
struct Chars { char a[9]; };               // aligned
struct Bits { char c; unsigned b : 9, d : 7; };
union Either { char c[9]; long l; };       // aligned
#pragma pack(pop)

#define NOINLINE __attribute__((noinline))
#define FORMS(T) \
    NOINLINE static struct T same##T(int before, struct T v, int after) { if (before + after != 3) memset(&v, 0, sizeof v); return v; } \
    NOINLINE static struct T stack##T(struct T v, long double unused) { return unused > 0 ? v : (struct T){ 0 }; } \
    NOINLINE static int check##T(struct T v, long double unused) { struct T a = same##T(1, v, 2), b = stack##T(a, unused); return memcmp(&a, &v, sizeof v) == 0 && memcmp(&b, &v, sizeof v) == 0; } \
    NOINLINE static int plain##T(struct T v) { struct T a = same##T(1, v, 2), b = stack##T(a, 1.0L); return memcmp(&a, &v, sizeof v) == 0 && memcmp(&b, &v, sizeof v) == 0; } \
    NOINLINE static int listed##T(int count, ...) { \
        struct T v; int equal = 1; va_list list; va_start(list, count); \
        struct T first = va_arg(list, struct T); \
        while (--count > 0) { v = va_arg(list, struct T); if (memcmp(&v, &first, sizeof v)) equal = 0; } \
        equal = equal && va_arg(list, int) == 77; va_end(list); return equal; }
FORMS(Nine) FORMS(Ten) FORMS(Five) FORMS(Floats) FORMS(Pointer) FORMS(Nested) FORMS(Elements) FORMS(Repeated) FORMS(Tail) FORMS(Chars) FORMS(Bits)
#define TRY(T, ...) do { struct T v = __VA_ARGS__; printf(#T " %d: %d %d %d\n", (int)sizeof v, check##T(v, 1.0L), plain##T(v), listed##T(5, v, v, v, v, v, 77)); } while (0)

NOINLINE static union Either either(union Either v) { v.c[8]++; return v; }

int main(void) {
    struct Nine nine = { 7, 2.5 };
    nine = sameNine(1, nine, 2);
    printf("%d %g\n", nine.c, nine.d);
    struct Ten ten = sameTen(1, (struct Ten){ 9, 123456789012345L }, 2);
    printf("%d %ld\n", ten.s, ten.l);
    printf("%s\n", samePointer(1, (struct Pointer){ 1, "pointer" }, 2).p);
    TRY(Nine, { 7, 2.5 });
    TRY(Ten, { 9, 123456789012345L });
    TRY(Five, { 1, -2 });
    TRY(Floats, { 1, 2.5f, -3.5f });
    TRY(Pointer, { 1, "pointer" });
    TRY(Nested, { 1, { 0x1122334455667788 } });
    TRY(Elements, { 1, { 2, 3, 4 } });
    TRY(Repeated, { { { 1, 2 }, { 3, 4 }, { 5, 6 } } });
    TRY(Tail, { 0x1122334455667788, 5 });
    TRY(Chars, { "chars789" });
    TRY(Bits, { 1, 300, 70 });
    union Either u = { "12345678" };
    u = either(either(u));
    printf("%.8s %d\n", u.c, u.c[8]);
    return 0;
}

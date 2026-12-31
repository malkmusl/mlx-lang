// Members read narrow and written wide, one beside the other: two loads
// from neighbouring places are not one load when what is stored has more
// (or fewer) bytes than was read.
#include <stdio.h>
#include <string.h>

#define PAIR(NAME, FROM, TO) \
    __attribute__((noinline)) static void NAME(TO* to, const FROM* from) { TO a = (TO)from[1], b = (TO)from[2]; to[0] = a; to[1] = b; } \
    __attribute__((noinline)) static void NAME##_back(TO* to, const FROM* from) { TO a = (TO)from[1], b = (TO)from[2]; to[1] = b; to[0] = a; } \
    __attribute__((noinline)) static void NAME##_four(TO* to, const FROM* from) { TO a = (TO)from[0], b = (TO)from[1], c = (TO)from[2], d = (TO)from[3]; to[0] = a; to[1] = b; to[2] = c; to[3] = d; } \
    __attribute__((noinline)) static void NAME##_eight(TO* to, const FROM* from) { for (int i = 0; i < 8; i++) to[i] = (TO)from[i]; }

#define ALL(X) \
    X(u8_u8, unsigned char, unsigned char) X(u8_u16, unsigned char, unsigned short) X(u8_u32, unsigned char, unsigned) X(u8_u64, unsigned char, unsigned long) \
    X(s8_s16, signed char, short) X(s8_s32, signed char, int) X(s8_s64, signed char, long) \
    X(u16_u8, unsigned short, unsigned char) X(u16_u16, unsigned short, unsigned short) X(u16_u32, unsigned short, unsigned) X(u16_u64, unsigned short, unsigned long) \
    X(s16_s8, short, signed char) X(s16_s32, short, int) X(s16_s64, short, long) \
    X(u32_u8, unsigned, unsigned char) X(u32_u16, unsigned, unsigned short) X(u32_u32, unsigned, unsigned) X(u32_u64, unsigned, unsigned long) \
    X(s32_s16, int, short) X(s32_s64, int, long) X(u64_u32, unsigned long, unsigned) X(u64_u8, unsigned long, unsigned char) \
    X(s32_f32, int, float) X(f32_f32, float, float) X(f32_f64, float, double) X(f64_f32, double, float) X(f32_s32, float, int)
ALL(PAIR)

// What an instruction's operands are taken apart to.
struct Operands { int callee, self; unsigned count, first, id; };
__attribute__((noinline)) static void decode(struct Operands* to, const unsigned char* at) {
    to->callee = (signed char)at[1];
    to->self = (signed char)at[2];
    to->count = at[3];
    to->first = at[4];
    to->id = at[5];
}

static unsigned hash(const void* p, unsigned long bytes) {
    unsigned h = 2166136261u;
    for (unsigned long i = 0; i < bytes; i++) h = (h ^ ((const unsigned char*)p)[i]) * 16777619u;
    return h;
}

int main(void) {
#define RUN(NAME, FROM, TO) { \
    FROM from[8]; TO to[8]; \
    for (int i = 0; i < 8; i++) from[i] = (FROM)(i % 2 ? 100 - 37 * i : 11 + 13 * i); \
    memset(to, 0x55, sizeof to); NAME(to, from); printf(#NAME " %08x", hash(to, sizeof to)); \
    memset(to, 0x55, sizeof to); NAME##_back(to, from); printf(" %08x", hash(to, sizeof to)); \
    memset(to, 0x55, sizeof to); NAME##_four(to, from); printf(" %08x", hash(to, sizeof to)); \
    memset(to, 0x55, sizeof to); NAME##_eight(to, from); printf(" %08x\n", hash(to, sizeof to)); }
    ALL(RUN)
    const unsigned char code[] = { 7, 0xF0, 5, 3, 200, 9 };
    struct Operands o;
    decode(&o, code);
    printf("%d %d %u %u %u\n", o.callee, o.self, o.count, o.first, o.id);
    return 0;
}

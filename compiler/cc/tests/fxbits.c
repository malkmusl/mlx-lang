// One bit asked by a count nobody knows: `bt` in the fast back end where
// all the bits the count can name are in the register, a shift and a test
// where not (tools/check_fx_select.sh looks at the machine code).
#include <stdio.h>

#define APART __attribute__((noinline))

// The bit of 64.
APART int b_long(unsigned long v, unsigned long c) { return v & (1ul << (c & 63)) ? 5 : 9; }
APART int b_long_down(unsigned long v, unsigned long c) { return (v >> (c & 63)) & 1 ? 5 : 9; }
APART int b_long_signed(long v, unsigned long c) { return (v >> (c & 63)) & 1 ? 5 : 9; }
APART int b_value(unsigned long v, unsigned long c) { return (v & (1ul << (c & 63))) != 0; }
APART int b_value_not(unsigned long v, unsigned long c) { return !((v >> (c & 63)) & 1); }
// That of 32, by a count of 0 to 31.
APART int b_word(unsigned v, unsigned c) { return v & (1u << (c & 31)) ? 5 : 9; }
APART int b_word_down(unsigned v, unsigned c) { return (v >> (c & 31)) & 1 ? 5 : 9; }
APART int b_word_signed(int v, unsigned c) { return (v >> (c & 31)) & 1 ? 5 : 9; }
// The mask is of 64 bits, the value of 32: above it there is nothing. The
// lower half alone is asked: the bits above do not count.
APART int b_mixed(unsigned v, unsigned long c) { return v & (1ul << (c & 63)) ? 5 : 9; }
APART int b_low_half(unsigned long v, unsigned long c) { return (unsigned)(v & (1ul << (c & 63))) ? 5 : 9; }
APART int b_byte(unsigned char v, unsigned c) { return (v >> (c & 31)) & 1 ? 5 : 9; }
APART int b_signed_byte(signed char v, unsigned c) { return (v >> (c & 31)) & 1 ? 5 : 9; }
// The mask is wanted for something else as well, or is another one.
APART int b_kept(unsigned long v, unsigned long c, unsigned long *mask) { unsigned long m = 1ul << (c & 63); *mask = m; return v & m ? 5 : 9; }
APART int b_two_bits(unsigned long v, unsigned long c) { return v & (3ul << (c & 63)) ? 5 : 9; }
APART int b_two_down(unsigned long v, unsigned long c) { return (v >> (c & 63)) & 3 ? 5 : 9; }
// A set in memory: the word is loaded, then its bit is asked.
APART int b_set(const unsigned long *set, unsigned i) { return set[i / 64] & (1ul << (i % 64)) ? 5 : 9; }
APART unsigned long b_run(const unsigned long *set, const unsigned char *p, const unsigned char *end) {
    const unsigned char *from = p;
    while (p < end && set[*p >> 6] & (1ul << (*p & 63))) p++;
    return p - from;
}

int main(void) {
    static const unsigned long values[] = { 0, 1, 0x8000000000000000ul, 0x80000000ul, 0x100000000ul, 0x5a5a5a5a5a5a5a5aul, 0xfffffffffffffffful, 0xffffffff7ffffffful, 0x80ul, 0x8080ul };
    for (unsigned i = 0; i < sizeof values / sizeof *values; i++) {
        const unsigned long v = values[i];
        unsigned sums[17] = { 0 };
        unsigned long masks = 0;
        for (unsigned c = 0; c < 130; c++) {
            unsigned long mask;
#define ADD(at, what) sums[at] = sums[at] * 31 + (what)
            ADD(0, b_long(v, c)); ADD(1, b_long_down(v, c)); ADD(2, b_long_signed((long)v, c)); ADD(3, b_value(v, c));
            ADD(4, b_value_not(v, c)); ADD(5, b_word((unsigned)v, c)); ADD(6, b_word_down((unsigned)v, c)); ADD(7, b_word_signed((int)v, c));
            ADD(8, b_mixed((unsigned)v, c)); ADD(9, b_low_half(v, c)); ADD(10, b_byte((unsigned char)v, c)); ADD(11, b_signed_byte((signed char)v, c));
            ADD(12, b_kept(v, c, &mask)); masks = masks * 31 + mask; ADD(13, b_two_bits(v, c)); ADD(14, b_two_down(v, c));
            ADD(15, b_set(values, c * 4)); ADD(16, b_long(v, c + (v << 6)));
        }
        for (unsigned k = 0; k < 17; k++) printf("%x ", sums[k]);
        printf("%lx\n", masks);
    }
    static const unsigned long spaces[4] = { 1ul << ' ' | 1ul << '\t' | 1ul << '\n', 0, 1ul << (0xa0 - 0x80), 0 };
    const unsigned char text[] = " \t\n\xa0  x ", none[] = "x ", all[] = "    ";
    printf("%lu %lu %lu %lu\n", b_run(spaces, text, text + sizeof text - 1), b_run(spaces, none, none + 2), b_run(spaces, all, all + 4), b_run(spaces, all, all));
    return 0;
}

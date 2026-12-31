// A change of what is in memory (`shr`, `sar`, `and`, `or` with a place)
// where the value changed is the place's own only as far as an extension
// between the load and the operation says: a shift down brings in what
// the extension above it is, whatever the load's own type, and a place
// wider than the value read of it is a load and a store of its own. The
// functions with w_ are looked at by tools/check_fx_select.sh.
int printf(const char *, ...);
#define PLAIN __attribute__((noinline))

// Shifted down as the other sign than the place has.
PLAIN void w_level_as_word(int *p) { *p = (int)((unsigned)*p >> 3); }
PLAIN void w_word_as_level(unsigned *p) { *p = (unsigned)((int)*p >> 3); }
PLAIN void w_short_as_half(short *p) { *p = (short)((unsigned short)*p >> 4); }
PLAIN void w_half_as_short(unsigned short *p) { *p = (unsigned short)((short)*p >> 4); }
PLAIN void w_byte_as_level(unsigned char *p) { *p = (unsigned char)((signed char)*p >> 2); }
PLAIN void w_level_as_byte(signed char *p) { *p = (signed char)((unsigned char)*p >> 2); }
// (What comes down is the sign the int has in all its bits, or not its own.)
PLAIN void short_as_word(short *p) { *p = (short)((unsigned)*p >> 4); }
PLAIN void level_as_long(int *p) { *p = (int)((long)(unsigned)*p >> 1); }
PLAIN void level_masked(int *p) { *p = (*p & 0x7fffffff) >> 1; }
PLAIN void short_masked(short *p) { *p = (short)((*p & 0xff) >> 4); }
PLAIN void level_byte(int *p) { *p = (int)((unsigned)(unsigned char)*p >> 3); }

// The low part of a wider place, changed and stored as the whole.
PLAIN void w_low_shifted(unsigned long *p) { *p = (unsigned long)(unsigned)*p >> 1; }
PLAIN void w_low_level_shifted(long *p) { *p = (long)(int)*p >> 1; }
PLAIN void w_low_set(unsigned long *p) { *p = (unsigned)*p | 5ul; }
PLAIN void w_low_turned(unsigned long *p) { *p = (unsigned)*p ^ 5ul; }
PLAIN void w_low_with(unsigned long *p, unsigned with) { *p = (unsigned)*p ^ with; }
PLAIN void w_low_added(unsigned long *p) { *p = (unsigned)*p + 1ul; }
PLAIN void w_low_up(unsigned long *p) { *p = (unsigned long)(unsigned)*p << 1; }
PLAIN void w_low_not(unsigned long *p) { *p = ~(unsigned long)(unsigned)*p; }
PLAIN void w_low_negated(unsigned long *p) { *p = -(unsigned long)(unsigned)*p; }
PLAIN void low_level_set(long *p) { *p = (long)(int)*p | 1; }
PLAIN void low_and(unsigned long *p, unsigned with) { *p = (unsigned long)(unsigned)*p & (with | 0xff00000000000000ul); }
PLAIN void low_part_up(unsigned long *p) { *p = (*p & 0x7fffffff) << 1; }
PLAIN void word_part_up(unsigned *p) { *p = (*p & 0x7fff) << 1; }

// The whole place, narrowed behind the operation.
PLAIN void whole_byte(unsigned *p) { *p = (unsigned char)(*p ^ 0u); }
PLAIN void whole_half(unsigned long *p, unsigned long with) { *p = (unsigned short)(*p ^ with); }
PLAIN void whole_word(unsigned long *p, unsigned long with) { *p = (unsigned)(*p | with); }
PLAIN void whole_sum(unsigned long *p) { *p = (unsigned)(*p + 1); }
PLAIN void whole_down(unsigned long *p) { *p = (unsigned)(*p >> 1); }
PLAIN void half_sum(unsigned short *p) { *p = (unsigned char)(*p + 1); }
PLAIN void in_loop(unsigned long *p, unsigned long with) { for (int i = 0; i < 3; i++) *p = (unsigned short)(*p ^ with); }

int main(void) {
    static const unsigned long values[] = {0xfedcba9876543210ul, 0xfffffffffffffffful, 0x80000000ul, 0x1234567887658321ul, 0x8080808080808080ul, 0x7f7f7f7f7f7f7f7ful};
#define SHOW(f, ...) for (int i = 0; i < 6; i++) { union { unsigned long all; int level; unsigned word; short s; unsigned short half; unsigned char byte; signed char c; long l; } place = {values[i]}; f((void *)&place, ##__VA_ARGS__); printf("%lx%c", place.all, i == 5 ? '\n' : ' '); }
    SHOW(w_level_as_word) SHOW(w_word_as_level) SHOW(w_short_as_half) SHOW(w_half_as_short) SHOW(w_byte_as_level) SHOW(w_level_as_byte)
    SHOW(short_as_word) SHOW(level_as_long) SHOW(level_masked) SHOW(short_masked) SHOW(level_byte)
    SHOW(w_low_shifted) SHOW(w_low_level_shifted) SHOW(w_low_set) SHOW(w_low_turned) SHOW(w_low_with, 77u) SHOW(w_low_added) SHOW(w_low_up) SHOW(w_low_not) SHOW(w_low_negated)
    SHOW(low_level_set) SHOW(low_and, 0x77777777u) SHOW(low_part_up) SHOW(word_part_up)
    SHOW(whole_byte) SHOW(whole_half, 0x123456789abcdef1ul) SHOW(whole_word, 5ul) SHOW(whole_sum) SHOW(whole_down) SHOW(half_sum) SHOW(in_loop, 0x5555555555555ul)
    return 0;
}

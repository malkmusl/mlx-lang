/* The arithmetic of #if (C11 6.10.1p4): every operand is of intmax_t or
   uintmax_t, unsigned by its suffix or its size, and the usual
   arithmetic conversions hold. */
#include <limits.h>
#include <stdint.h>
#include <stdio.h>
#define SAY(what) puts(what)
int main(void) {
#if ULONG_MAX > 0xffffffff && SIZE_MAX > UINT_MAX && UINTPTR_MAX > 0xFFFFFFFFu
    SAY("64 bits");
#else
    SAY("32 bits");
#endif
#if -1 < 0u
    SAY("-1 < 0u");
#else
    SAY("-1 >= 0u");
#endif
#if -1 < 0 && -1 > 0U && -1 > 0ul && -1 > 0Lu && -1 > 0llu && -1 < 0L && -1 < 0x0ll
    SAY("suffixes");
#endif
#if 0x8000000000000000 > 0 && 0x7fffffffffffffff + 1 < 0 && 18446744073709551615u == -1
    SAY("by size");
#endif
#if 5u - 6 > 0 && 5 - 6 < 0 && -5 / 2u == 0x7ffffffffffffffd && -5 / 2 == -2 && -5 % 3 == -2 && -5 % 3u == 2
    SAY("- / %");
#endif
#if -0u == 0 && ~0u > 0 && ~0 < 0 && -1u > 0 && +5u - 6 > 0 && !5u == 0
    SAY("unary");
#endif
#if -8 >> 1 == -4 && -8u >> 1 == 0x7ffffffffffffffc && 1u << 63 > 0 && 1 << 63 < 0 && -8 >> 1u < 0
    SAY("shifts");
#endif
#if 1 << 64 == 0 && -1 >> 64 == -1 && -1u >> 64 == 0 && 8 << -1 == 4 && 8 >> -1 == 16
    SAY("counts");
#endif
#if (1 ? -1 : 0u) > 0 && (0 ? 0u : -1) > 0 && (1 ? -1 : 0) < 0 && (1u ? -1 : 0) < 0
    SAY("?:");
#endif
#if (-1 & 1u) - 2 > 0 && (-1 | 0u) > 0 && (-1 ^ 0u) > 0 && (-1 & -1) < 0
    SAY("bits");
#endif
#if (1u < 2u) - 2 < 0 && (1u == 1u) - 2 < 0 && (1u && 1u) - 2 < 0 && (0u || 1u) - 2 < 0 && !0u - 2 < 0
    SAY("truth is signed");
#endif
#if UINT64_MAX / 10 == 1844674407370955161 && UINT64_MAX % 10 == 5 && INTMAX_MIN < 0 && UINTMAX_MAX > INTMAX_MAX
    SAY("limits");
#endif
#if 'a' - 98 < 0
    SAY("characters");
#endif
    return 0;
}

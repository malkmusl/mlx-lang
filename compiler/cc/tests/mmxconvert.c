// _mm_cvtps_pi16 and _mm_cvtps_pi8 saturate what cvtps2pi gives: a float no
// int holds is 0x80000000 there, so 3e9 ends as the least number, 1e9 as the
// largest.
#include <stdio.h>
#include <string.h>
#include <xmmintrin.h>

int main(void) {
    static const float in[] = {0, 1.5f, 2.5f, -1.5f, 126.5f, 127.5f, -128.5f, -129, 32766.5f, 32767, 32768, -32768, -32769, 1e9f, 2147483520.0f, 2147483648.0f, 3e9f, 1e30f, -2147483648.0f, -3e9f};
    for (unsigned i = 0; i + 4 <= sizeof in / sizeof *in; i += 4) {
        short words[4];
        signed char bytes[8];
        __m64 m = _mm_cvtps_pi16(_mm_loadu_ps(in + i));
        memcpy(words, &m, 8);
        m = _mm_cvtps_pi8(_mm_loadu_ps(in + i));
        memcpy(bytes, &m, 8);
        _mm_empty();
        for (int k = 0; k < 4; k++) { printf("%g %d %d\n", in[i + k], words[k], bytes[k]); }
    }
    return 0;
}

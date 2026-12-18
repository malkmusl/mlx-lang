/* A C program on brixOS's builds of the libraries in Mlx
 * (tools/check_brix_libc.sh): linked by soname with -L mlx-out/lib/brix
 * -l:libmlxz.so.1 -lm, so it needs libmlxz.so.1 and libm.so.6 (mlx-out/lib/
 * brix, build step brix-libraries), which mlxlibc's loader maps beside it.
 * zlib's compress2 and uncompress give the text back byte for byte, its
 * crc32 is zlib's, and libm's sin and cos are the host's. */
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <zlib.h>

int main(void) {
    static char text[4096];
    static unsigned char packed[4096];
    static char back[4096];
    size_t length = 0;
    for (int line = 0; line < 64; line++) {
        length += (size_t)snprintf(text + length, sizeof text - length, "line %d of a zlib round trip on brixOS\n", line);
    }
    uLongf packedLength = sizeof packed;
    if (compress2(packed, &packedLength, (const Bytef *)text, (uLong)length, Z_BEST_COMPRESSION) != Z_OK) {
        puts("compress2 failed");
        return 1;
    }
    uLongf backLength = sizeof back;
    if (uncompress((Bytef *)back, &backLength, packed, packedLength) != Z_OK) {
        puts("uncompress failed");
        return 2;
    }
    if (backLength != length || memcmp(back, text, length) != 0) {
        puts("the text came back otherwise");
        return 3;
    }
    printf("zlib round trip: %lu bytes, packed smaller: %d\n", (unsigned long)length, packedLength < length);
    printf("crc32 %08lx\n", (unsigned long)crc32(0, (const Bytef *)text, (uInt)length));
    volatile double half = 0.5, two = 2.0;
    printf("sin(0.5) %.12f cos(0.5) %.12f\n", sin(half), cos(half));
    printf("sin(2) %.12f cos(2) %.12f\n", sin(two), cos(two));
    printf("sin^2 + cos^2 = %.12f\n", sin(two) * sin(two) + cos(two) * cos(two));
    puts("zlib and libm ok");
    return 0;
}

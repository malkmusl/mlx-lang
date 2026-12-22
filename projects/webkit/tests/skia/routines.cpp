// The port's versions of Skia's raster routines (port/platform/graphics/
// mlx/SkiaRoutinesMlx.cpp) and of its blur (blur.cpp) against Skia's
// portable ones, which they replace: both run on the same input, the
// pixels are compared. Prints a line a routine, compared with
// routines.expected by check.sh here (which builds it); with --times, each
// routine's CPU time a pixel, before and after.
#include "config.h"
#include "MlxSkiaRoutines.h"
#include "test.h"

#include "include/core/SkColor.h"
#include "src/core/SkBlitMask.h"
#include <string.h>
#include <time.h>
#include <vector>

static uint32_t state = 1;
uint32_t random32()
{
    state = state * 1664525 + 1013904223;
    return state ^ (state >> 15);
}

void setRandom(uint32_t seed) { state = seed; }

double milliseconds()
{
    timespec time;
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time);
    return time.tv_sec * 1e3 + time.tv_nsec / 1e6;
}

static int failures;
void fail() { ++failures; }
void report(const char* what, long different, long pixels)
{
    printf("%s: %ld of %ld pixels differ\n", what, different, pixels);
    if (different)
        fail();
}

using BlitMask = void (*)(SkPMColor*, size_t, const SkAlpha*, size_t, SkColor, int, int);
static BlitMask skiaBlitMask;

// Every coverage with every alpha of the colour, over random colours and
// pixels (any bytes, not only premultiplied ones), then glyphs of any size
// and place in rows of their own strides, a mask of one row repeated
// among them: nothing beside them may change.
void testMasks()
{
    static uint32_t expected[256], got[256];
    static uint8_t coverage[256];
    for (int i = 0; i < 256; ++i)
        coverage[i] = i;
    long different[3] = {}, pixels[3] = {};
    for (int round = 0; round < 12000; ++round) {
        // (The colour's alpha: each of 0 to 254 in turn, then 255.)
        int kind = round < 8000 ? 0 : round < 11500 ? 1 : 2;
        SkColor color = kind == 2 ? SK_ColorBLACK : SkColorSetA(random32(), kind ? 255 : round % 255);
        for (int i = 0; i < 256; ++i)
            expected[i] = got[i] = round % 4 ? SkPreMultiplyColor(random32()) : random32();
        skiaBlitMask(expected, sizeof(expected), coverage, 256, color, 256, 1);
        SkOpts::blit_mask_d32_a8(got, sizeof(got), coverage, 256, color, 256, 1);
        for (int i = 0; i < 256; ++i)
            different[kind] += expected[i] != got[i];
        pixels[kind] += 256;
    }
    report("glyph masks, translucent colours", different[0], pixels[0]);
    report("glyph masks, opaque colours", different[1], pixels[1]);
    report("glyph masks, black", different[2], pixels[2]);

    long beside = 0, count = 0;
    static uint32_t area[2][48 * 48];
    static uint8_t mask[48 * 48];
    for (int round = 0; round < 2000; ++round) {
        for (int i = 0; i < 48 * 48; ++i) {
            area[0][i] = area[1][i] = random32();
            mask[i] = random32() % 3 ? random32() : random32() % 2 * 255;
        }
        int width = random32() % 40, height = random32() % 12, left = random32() % 8, top = random32() % 8;
        size_t maskRowBytes = round % 7 ? 40 + round % 8 : 0;
        SkColor color = round % 3 ? random32() | 0xFF000000 : random32();
        skiaBlitMask(area[0] + top * 48 + left, 48 * 4, mask, maskRowBytes, color, width, height);
        SkOpts::blit_mask_d32_a8(area[1] + top * 48 + left, 48 * 4, mask, maskRowBytes, color, width, height);
        for (int i = 0; i < 48 * 48; ++i)
            beside += area[0][i] != area[1][i];
        count += 48 * 48;
    }
    report("glyph masks, sizes and strides", beside, count);
}

void time(const char* what, double before, double after)
{
    printf("%-56s %8.2f -> %6.2f ns/px\n", what, before * 1e6, after * 1e6);
}

void timeMasks()
{
    static uint8_t mask[32 * 32];
    for (int i = 0; i < 32 * 32; ++i) {
        int part = i * 37 % 100;
        mask[i] = part < 55 ? 0 : part < 70 ? 255 : i * 91;
    }
    std::vector<uint32_t> target(1000 * 1000, 0xFFFFFFFF);
    for (SkColor color : { 0xFF1F2328, 0xFF000000, 0xB01F2328 }) {
        double times[2];
        long pixels = 0;
        for (BlitMask blit : { skiaBlitMask, SkOpts::blit_mask_d32_a8 }) {
            bool ours = blit != skiaBlitMask;
            int rounds = ours ? 400 : 8;
            pixels = 0;
            double start = milliseconds();
            for (int round = 0; round < rounds; ++round) {
                for (int y = 0; y + 14 < 1000; y += 20) {
                    for (int x = 0; x + 10 < 1000; x += 10) {
                        blit(target.data() + y * 1000 + x, 4000, mask, 32, color, 9, 13);
                        pixels += 9 * 13;
                    }
                }
            }
            times[ours] = (milliseconds() - start) / pixels;
        }
        time(color == 0xFF000000 ? "glyph mask, black" : color >> 24 == 255 ? "glyph mask, opaque" : "glyph mask, translucent", times[0], times[1]);
    }
}

int main(int count, char** arguments)
{
    SkOpts::Init_BlitMask();
    skiaBlitMask = SkOpts::blit_mask_d32_a8;
    WebCore::installMlxSkiaRoutines();
    if (count > 1 && !strcmp(arguments[1], "--times")) {
        timeMasks();
        timeBlurs();
        timePipelines();
        return 0;
    }
    testMasks();
    testBlurs();
    testPipelines();
    return failures != 0;
}

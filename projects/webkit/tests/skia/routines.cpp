// The port's versions of Skia's raster routines (port/platform/graphics/
// mlx/SkiaRoutinesMlx.cpp: glyph masks, row blends and fills), of its blur
// (blur.cpp) and of its pipeline (pipeline.cpp) against Skia's
// portable ones, which they replace: both run on the same input, the
// pixels are compared. Prints a line a routine, compared with
// routines.expected by check.sh here (which builds it); with --times, each
// routine's CPU time a pixel, before and after.
#include "config.h"
#include "MlxSkiaRoutines.h"
#include "test.h"

#include "include/core/SkColor.h"
#include "src/core/SkBlitMask.h"
#include "src/core/SkBlitRow.h"
#include "src/core/SkMemset.h"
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

static decltype(SkOpts::blit_row_color32) skiaColorRow;
static decltype(SkOpts::blit_row_s32a_opaque) skiaPixelRow;

// Rows of any length and place, over any bytes: a colour (each alpha but 0
// and 255, which SkBlitRow::Color32 keeps to itself), and pixels.
static void testRows()
{
    long different[2] = {}, pixels = 0;
    uint32_t expected[128], got[128], source[128];
    for (int round = 0; round < 60000; ++round) {
        const int left = random32() % 8, count = random32() % 110;
        for (int i = 0; i < 128; ++i) {
            expected[i] = got[i] = round % 4 ? SkPreMultiplyColor(random32()) : random32();
            uint32_t alpha = random32() % 4 ? random32() % 2 * 255 : random32() % 256;
            source[i] = SkPreMultiplyColor(SkColorSetA(random32(), alpha));
        }
        const SkPMColor color = SkPreMultiplyColor(SkColorSetA(random32(), 1 + round % 254));
        skiaColorRow(expected + left, count, color);
        SkOpts::blit_row_color32(got + left, count, color);
        for (int i = 0; i < 128; ++i)
            different[0] += expected[i] != got[i];
        skiaPixelRow(expected + left, source, count, 255);
        SkOpts::blit_row_s32a_opaque(got + left, source, count, 255);
        for (int i = 0; i < 128; ++i)
            different[1] += expected[i] != got[i];
        pixels += 128;
    }
    report("rows of a colour", different[0], pixels);
    report("rows of pixels", different[1], pixels);
}

// Fills of numbers of T, all bytes the same or not: a row and a rectangle
// of any length, place and stride. Nothing beside them may change.
template<typename T> static void testFills(const char* what, void (*skiaRow)(T[], T, int), void (*row)(T[], T, int), void (*skiaRectangle)(T[], T, int, size_t, int), void (*rectangle)(T[], T, int, size_t, int))
{
    long different = 0, count = 0;
    static T expected[1024], got[1024];
    for (int round = 0; round < 20000; ++round) {
        for (T& each : expected)
            each = random32();
        memcpy(got, expected, sizeof(got));
        T value = round % 3 ? static_cast<T>(static_cast<uint64_t>(random32()) << 32 | random32()) : static_cast<T>(random32() % 256 * 0x0101010101010101);
        const int left = random32() % 9, width = random32() % 60, stride = width + random32() % 5, height = random32() % 14;
        skiaRow(expected + left, value, width);
        row(got + left, value, width);
        skiaRectangle(expected + 100 + left, value, width, stride * sizeof(T), height);
        rectangle(got + 100 + left, value, width, stride * sizeof(T), height);
        for (int i = 0; i < 1024; ++i)
            different += expected[i] != got[i];
        count += 1024;
    }
    report(what, different, count);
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
    SkOpts::Init_BlitRow();
    SkOpts::Init_Memset();
    skiaBlitMask = SkOpts::blit_mask_d32_a8;
    skiaColorRow = SkOpts::blit_row_color32;
    skiaPixelRow = SkOpts::blit_row_s32a_opaque;
    auto* fill16 = SkOpts::memset16;
    auto* fill32 = SkOpts::memset32;
    auto* fill64 = SkOpts::memset64;
    auto* fillRectangle16 = SkOpts::rect_memset16;
    auto* fillRectangle32 = SkOpts::rect_memset32;
    auto* fillRectangle64 = SkOpts::rect_memset64;
    watchFloats();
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
    testRows();
    testFills<uint16_t>("fills of 16 bits", fill16, SkOpts::memset16, fillRectangle16, SkOpts::rect_memset16);
    testFills<uint32_t>("fills of 32 bits", fill32, SkOpts::memset32, fillRectangle32, SkOpts::rect_memset32);
    testFills<uint64_t>("fills of 64 bits", fill64, SkOpts::memset64, fillRectangle64, SkOpts::rect_memset64);
    return failures != 0;
}

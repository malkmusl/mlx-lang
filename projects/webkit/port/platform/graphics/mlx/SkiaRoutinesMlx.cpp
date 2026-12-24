// Skia's hottest raster routines for the port (PORT.md, "Compositing").
// Skia is built with its portable paths (projects/webkit/skia.mlx: mlx-cc
// has no vector registers), where a row blend or a fill goes through
// SkVx's vectors as arrays: each lane of each operation a call of
// templates nested a few levels deep. A translucent box composited each
// frame took 65 ms of an 800x600 frame that way (the compositor's profile:
// `mlx-profile --thread MlxCompositor`, in SkOpts's blit_row_color32),
// and a pixel of a glyph 540 ns, 44 % of the painting of a page of text.
// Skia chooses these routines at run time through the function pointers
// of SkOpts (SkOpts.h: what its SSE, AVX and NEON versions replace); the
// port sets them, once, to the same arithmetic (SkColorPriv.h's SkAlphaMulQ)
// on the processor's vector registers, which are libmlxpixels.so's
// (port/MlxWebPixels.h), and to fills of whole words. The results are the
// portable routines', bit for bit (tests/skia/check.sh compares them).
#include "config.h"
#include "MlxSkiaRoutines.h"

#include "MlxSkiaPipeline.h"

#if USE(SKIA)
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include "src/core/SkBlitMask.h"
#include "src/core/SkBlitRow.h"
#include "src/core/SkColorPriv.h"
#include "src/core/SkMemset.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include "port/MlxWebPixels.h"
#include <algorithm>
#include <climits>
#include <cstring>

namespace WebCore {

// A premultiplied COLOR over COUNT pixels (SkBlitRow_opts.h's
// blit_row_color32: the pixel scaled by 256 - alpha's complement, the colour
// added).
static void blitRowColor32(SkPMColor* destination, int count, SkPMColor color)
{
    if (count > 0)
        mlxweb_pixels_row_color(destination, count, 256 - SkGetPackedA32(color), color);
}

// Premultiplied SOURCE pixels over DESTINATION's (SkPMSrcOver).
static void blitRowS32AOpaque(SkPMColor* destination, const SkPMColor* source, int count, U8CPU)
{
    if (count > 0)
        mlxweb_pixels_row_over(destination, source, count);
}

// COLOR through a MASK of coverage (a glyph's, 0 to 255 a pixel) over
// DESTINATION (SkBlitMask_opts.h's blit_mask_d32_a8): the colour scaled by
// the coverage, over the pixel. Its three cases are one: for an opaque
// colour, black among them, the scaled colour's alpha is the coverage
// itself.
static void blitMaskD32A8(SkPMColor* destination, size_t destinationRowBytes, const SkAlpha* mask, size_t maskRowBytes, SkColor color, int width, int height)
{
    if (width > 0 && height > 0)
        mlxweb_pixels_row_mask(destination, destinationRowBytes, mask, maskRowBytes, width, height, SkPreMultiplyColor(color));
}

template<typename T>
static void fill(T* buffer, T value, int count)
{
    if (count <= 0)
        return;
    // (Bytes all the same: memset.)
    bool sameBytes = true;
    for (size_t i = 1; i < sizeof(T); ++i)
        sameBytes &= static_cast<uint8_t>(value >> (8 * i)) == static_cast<uint8_t>(value);
    if (sameBytes) {
        memset(buffer, static_cast<uint8_t>(value), static_cast<size_t>(count) * sizeof(T));
        return;
    }
    // (Of a long run only the start is written word by word, the rest
    // copied from it: memcpy stores 32 bytes where a word is 8. A dark
    // ground is to cost what a white one does.)
    constexpr int start = 1024 / sizeof(T);
    if (count >= 2 * start) {
        fill(buffer, value, start);
        int block = start;
        for (int filled = start; filled < count; filled += block) {
            if (filled == 2 * block && block < 4 * start)
                block = filled;
            memcpy(buffer + filled, buffer, static_cast<size_t>(std::min(block, count - filled)) * sizeof(T));
        }
        return;
    }
    int i = 0;
    if constexpr (sizeof(T) < 8) {
        uint64_t wide = value;
        for (size_t width = sizeof(T); width < 8; width *= 2)
            wide |= wide << (8 * width);
        constexpr int perWord = 8 / sizeof(T);
        for (; i < count && reinterpret_cast<uintptr_t>(buffer + i) % 8; ++i)
            buffer[i] = value;
        for (; i + perWord <= count; i += perWord)
            memcpy(buffer + i, &wide, 8);
    }
    for (; i < count; ++i)
        buffer[i] = value;
}

static void memset16(uint16_t buffer[], uint16_t value, int count) { fill(buffer, value, count); }
static void memset32(uint32_t buffer[], uint32_t value, int count) { fill(buffer, value, count); }
static void memset64(uint64_t buffer[], uint64_t value, int count) { fill(buffer, value, count); }

template<typename T>
static void rectFill(T buffer[], T value, int count, size_t rowBytes, int height)
{
    if (count <= 0 || height <= 0)
        return;
    const size_t bytes = static_cast<size_t>(count) * sizeof(T);
    if (rowBytes == bytes && bytes * height <= INT_MAX) {
        fill(buffer, value, count * height);
        return;
    }
    fill(buffer, value, count);
    for (auto* row = reinterpret_cast<char*>(buffer); --height > 0;) {
        row += rowBytes;
        if (bytes >= 64)
            memcpy(row, buffer, bytes);
        else
            fill(reinterpret_cast<T*>(row), value, count);
    }
}

static void rectMemset16(uint16_t buffer[], uint16_t value, int count, size_t rowBytes, int height) { rectFill(buffer, value, count, rowBytes, height); }
static void rectMemset32(uint32_t buffer[], uint32_t value, int count, size_t rowBytes, int height) { rectFill(buffer, value, count, rowBytes, height); }
static void rectMemset64(uint64_t buffer[], uint64_t value, int count, size_t rowBytes, int height) { rectFill(buffer, value, count, rowBytes, height); }

void installMlxSkiaRoutines()
{
    static bool installed = [] {
        // (Skia's own choice first, so that a later SkGraphics::Init keeps
        // the port's.)
        SkOpts::Init_BlitMask();
        SkOpts::Init_BlitRow();
        SkOpts::Init_Memset();
        SkOpts::blit_mask_d32_a8 = blitMaskD32A8;
        SkOpts::blit_row_color32 = blitRowColor32;
        SkOpts::blit_row_s32a_opaque = blitRowS32AOpaque;
        SkOpts::memset16 = memset16;
        SkOpts::memset32 = memset32;
        SkOpts::memset64 = memset64;
        SkOpts::rect_memset16 = rectMemset16;
        SkOpts::rect_memset32 = rectMemset32;
        SkOpts::rect_memset64 = rectMemset64;
        installMlxSkiaPipeline();
        return true;
    }();
    (void)installed;
}

} // namespace WebCore

#endif // USE(SKIA)

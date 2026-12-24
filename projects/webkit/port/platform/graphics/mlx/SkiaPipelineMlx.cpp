// Skia's raster pipeline in integers for the port (PORT.md,
// "Compositing"). What Skia does not blit with a routine of its own
// (SkiaRoutinesMlx.cpp) it paints with a pipeline of stages: coordinates, a
// picture's pixels or a gradient's colours at them, coverage, a blend, the
// store. Its processors' versions have two of each stage, in floats and in
// 16 bits a channel ("lowp"); built for no vector registers
// (projects/webkit/skia.mlx) it has the floats alone, a pixel at a time and
// a call a stage: 200 to 500 ns a pixel.
//
// These are the port's lowp stages: those that the pages of the web ask
// for most, on up to 64 pixels at a time. A pipeline with any other stage
// runs in Skia's floats as before (SkRasterPipeline::buildLowpPipeline),
// and so do the pixels of one whose numbers these do not cover
// (Batch::unsupported).
//
// The colour a pipeline stores is the floats' or, where the rounding to
// bytes lies between the two, 1 of 255 beside it: the places in a picture
// and in a gradient's stops come from the same floats and are equal, a
// stage rounds a channel by 2^-16 of 1.0 at most and the weights of
// bilinear pixels by 2^-12, which after a dozen stages is a tenth of 1 of
// 255. Bytes blended over bytes are the floats' own. That is one pipeline:
// what is painted with several, a layer or an image filter's picture, adds
// theirs up, and a blend that makes much of little (the hue of a grey, a
// dodge) shows more of it. (tests/skia/check.sh compares them.)
#include "config.h"
#include "MlxSkiaPipeline.h"

#if USE(SKIA)
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include "src/core/SkOpts.h"
#include "src/core/SkRasterPipeline.h"
#include "src/core/SkRasterPipelineOpContexts.h"
#include "src/core/SkRasterPipelineOpList.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include <algorithm>
#include <bit>
#include <cfloat>
#include <cmath>
#include <cstring>
#include <memory>

namespace WebCore {

namespace {

using namespace SkRasterPipelineContexts;

// A colour between two stages: four channels of 32 bits, two a word, 1.0
// is 2^15. A channel times a factor (1.0 at most) fits its 32 bits, a
// channel itself 17: a sum may pass 1.0, as the floats' does where a pixel
// is not premultiplied, until clamp_01 or the store takes it back; such a
// one is not added to again (blend()). An alpha never does.
struct Channels {
    uint64_t redBlue;
    uint64_t greenAlpha;

    uint32_t alpha() const { return greenAlpha >> 32; }
};

static constexpr uint32_t one = 1 << 15;
static constexpr uint64_t each = 0x0000000100000001;
static constexpr uint64_t channelMask = 0x1FFFF * each;

// A word of products of 15 bits as channels again.
static inline uint64_t rounded(uint64_t products) { return ((products + one / 2 * each) >> 15) & channelMask; }

// Bytes, two in a word, as channels: times 2^15 / 255.
static inline uint64_t fromBytes(uint64_t bytes) { return ((bytes * 0x8081 + 0x40 * each) >> 8) & channelMask; }

static inline Channels fromPixel(uint32_t pixel)
{
    uint64_t wide = pixel;
    return { fromBytes((wide | wide << 16) & 0xFF * each), fromBytes((wide >> 8 | wide << 8) & 0xFF * each) };
}

// The bytes, two in a word, of channels times 255: beyond 1.0 it is 255.
static inline uint64_t toBytes(uint64_t scaled)
{
    uint64_t bytes = ((scaled + one / 2 * each) >> 15) & channelMask;
    if (uint64_t over = (bytes >> 8) & 0x1FF * each) [[unlikely]] {
        for (int shift = 0; shift < 64; shift += 32) {
            if (over >> shift & 0x1FF)
                bytes = (bytes & ~(static_cast<uint64_t>(0xFFFFFFFF) << shift)) | static_cast<uint64_t>(255) << shift;
        }
    }
    return bytes;
}

static inline uint32_t toPixel(uint64_t redBlue, uint64_t greenAlpha)
{
    uint64_t halves = redBlue | greenAlpha << 8;
    return static_cast<uint32_t>(halves | halves >> 16);
}

static inline uint32_t exchangeRedBlue(uint32_t pixel)
{
    return (pixel & 0xFF00FF00) | (pixel >> 16 & 0xFF) | (pixel & 0xFF) << 16;
}

static inline uint32_t fixed(float value) { return static_cast<uint32_t>(value * one + 0.5f); }

// One of the two colours of a batch (Skia's r g b a and dr dg db da): as
// the pixels are in memory, or as channels, one for all pixels (STEP 0) or
// one each.
struct BatchColor {
    const uint32_t* pixels { nullptr };
    const Channels* channels { nullptr };
    size_t step { 0 };
    // Red and blue are to be exchanged still.
    bool exchanged { false };

    Channels at(size_t i) const { return pixels ? fromPixel(pixels[i]) : channels[i * step]; }
    uint32_t alphaAt(size_t i) const { return pixels ? static_cast<uint32_t>((pixels[i] >> 24) * 0x8081 + 0x40) >> 8 : channels[i * step].alpha(); }
};

// The pixels a pipeline works on at once: some of a row.
struct Batch {
    static constexpr size_t maximum = 64;

    size_t x;
    size_t y;
    size_t count;
    BatchColor source;
    BatchColor destination;
    // The numbers are none that these stages compute with: this batch and
    // what follows it go to Skia's floats.
    bool unsupported { false };
    // The coordinates: while SEEDED, pixel I's are X + I + 0.5 and Y + 0.5,
    // SCALED or not, moved by the translation; else they are in the arrays.
    bool seeded { false };
    bool scaled { false };
    float scaleX { 1 };
    float scaleY { 1 };
    float translateX { 0 };
    float translateY { 0 };
    float across[maximum];
    float down[maximum];
    // The two colours, each in one of these (move_src_dst makes the source
    // of before the destination).
    Channels channels[2][maximum];
    uint32_t pixels[2][maximum];
    Channels constants[2];

    // Where the next source goes; it may be where the present one is.
    Channels* channelTarget() { return channels[destination.channels == channels[0]]; }
    uint32_t* pixelTarget() { return pixels[destination.pixels == pixels[0]]; }

    // Skia's floats, in their order: the coordinates are the same bits.
    float seedX(size_t i) const { return moved(static_cast<uint32_t>(x + i), scaleX, translateX); }
    float seedY() const { return moved(static_cast<uint32_t>(y), scaleY, translateY); }
    float moved(uint32_t pixel, float scale, float translate) const
    {
        const float middle = static_cast<float>(pixel) + 0.5f;
        return scaled ? translate + middle * scale : middle + translate;
    }
    // As the shader's seed has them.
    bool areAtPixels() const { return seeded && !scaled && !translateX && !translateY; }
    void computeCoordinates()
    {
        if (!seeded)
            return;
        seeded = false;
        const float row = seedY();
        for (size_t i = 0; i < count; ++i) {
            across[i] = seedX(i);
            down[i] = row;
        }
    }
};

using Program = const SkRasterPipelineStage*;

template<typename Context> static const Context& contextOf(Program stage) { return *static_cast<const Context*>(stage->ctx); }

template<typename Pixel> static Pixel* rowOf(Program stage, const Batch& batch)
{
    const auto& memory = contextOf<MemoryCtx>(stage);
    return static_cast<Pixel*>(memory.pixels) + static_cast<ptrdiff_t>(batch.y) * memory.stride + batch.x;
}

// Coordinates.

static void seedShader(Batch& batch, Program&)
{
    batch.seeded = true;
    batch.scaled = false;
    batch.translateX = batch.translateY = 0;
}

static void matrixTranslate(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    if (batch.areAtPixels()) {
        batch.translateX = matrix[0];
        batch.translateY = matrix[1];
        return;
    }
    batch.computeCoordinates();
    for (size_t i = 0; i < batch.count; ++i) {
        batch.across[i] += matrix[0];
        batch.down[i] += matrix[1];
    }
}

static void matrixScaleTranslate(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    if (batch.areAtPixels()) {
        batch.scaled = true;
        batch.scaleX = matrix[0];
        batch.scaleY = matrix[1];
        batch.translateX = matrix[2];
        batch.translateY = matrix[3];
        return;
    }
    batch.computeCoordinates();
    for (size_t i = 0; i < batch.count; ++i) {
        batch.across[i] = matrix[2] + batch.across[i] * matrix[0];
        batch.down[i] = matrix[3] + batch.down[i] * matrix[1];
    }
}

static void matrix2x3(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    batch.computeCoordinates();
    for (size_t i = 0; i < batch.count; ++i) {
        float x = batch.across[i], y = batch.down[i];
        batch.across[i] = (matrix[2] + y * matrix[1]) + x * matrix[0];
        batch.down[i] = (matrix[5] + y * matrix[4]) + x * matrix[3];
    }
}

static inline float clamped(float value, float least, float most)
{
    value = value > least ? value : least;
    return value < most ? value : most;
}

static void clampX1(Batch& batch, Program&)
{
    batch.computeCoordinates();
    for (size_t i = 0; i < batch.count; ++i)
        batch.across[i] = clamped(batch.across[i], 0, 1);
}

static void xyToRadius(Batch& batch, Program&)
{
    batch.computeCoordinates();
    for (size_t i = 0; i < batch.count; ++i) {
        float x = batch.across[i], y = batch.down[i];
        batch.across[i] = std::sqrt(x * x + y * y);
    }
}

// A picture's pixels.

// The place of coordinates in a picture of SIZE pixels one way, as Skia's
// ix_and_ptr() has it: within the picture, and with DOWN the pixel before
// at a whole number.
class Places {
public:
    Places(float size, bool down)
        : m_most(std::bit_cast<float>(std::bit_cast<uint32_t>(size) - 1))
        , m_last(static_cast<int>(size) - 1)
        , m_down(down)
    {
    }

    int of(float value) const
    {
        value = clamped(value, FLT_MIN, m_most);
        return static_cast<int>(std::bit_cast<float>(std::bit_cast<uint32_t>(value) - m_down));
    }
    int within(int place) const { return place < 0 ? 0 : place > m_last ? m_last : place; }
    int last() const { return m_last; }

    // Whether the coordinates of BATCH moved by OFFSET are each one place
    // after the last: then sets FIRST, the first one's (perhaps outside the
    // picture). The floats round, which matters close to a whole number:
    // below 8192 they are exact for a translation of whole 2048ths, and
    // otherwise a 64th is far enough.
    bool areConsecutive(const Batch& batch, double offset, int& first) const
    {
        if (!batch.seeded || batch.scaled)
            return false;
        double start = static_cast<double>(batch.x) + 0.5 + batch.translateX + offset;
        if (!(start > -8192 && start + batch.count < 8191))
            return false;
        double whole = std::floor(start), rest = start - whole;
        double steps = static_cast<double>(batch.translateX) * 2048;
        if (!(rest > 1 / 64.0 && rest < 63 / 64.0) && steps != std::floor(steps))
            return false;
        first = static_cast<int>(whole) - (m_down && !rest);
        return true;
    }

private:
    float m_most;
    int m_last;
    uint32_t m_down;
};

static void gather8888(Batch& batch, Program& stage)
{
    const auto& picture = contextOf<GatherCtx>(stage);
    const auto* pixels = static_cast<const uint32_t*>(picture.pixels);
    const Places columns(picture.width, picture.roundDownAtInteger), rows(picture.height, picture.roundDownAtInteger);
    const size_t count = batch.count;
    int first;
    if (columns.areConsecutive(batch, 0, first)) {
        const uint32_t* row = pixels + static_cast<ptrdiff_t>(rows.of(batch.seedY())) * picture.stride;
        if (first >= 0 && first + static_cast<int>(count) - 1 <= columns.last()) {
            batch.source = { row + first };
            return;
        }
        uint32_t* target = batch.pixelTarget();
        for (size_t i = 0; i < count; ++i)
            target[i] = row[columns.within(first + static_cast<int>(i))];
        batch.source = { target };
        return;
    }
    uint32_t* target = batch.pixelTarget();
    if (batch.seeded) {
        const uint32_t* row = pixels + static_cast<ptrdiff_t>(rows.of(batch.seedY())) * picture.stride;
        for (size_t i = 0; i < count; ++i)
            target[i] = row[columns.of(batch.seedX(i))];
        batch.source = { target };
        return;
    }
    batch.computeCoordinates();
    for (size_t i = 0; i < count; ++i)
        target[i] = pixels[static_cast<ptrdiff_t>(rows.of(batch.down[i])) * picture.stride + columns.of(batch.across[i])];
    batch.source = { target };
}

// Between two words of two channels each, by a weight of 15 bits: FROM
// times the rest and TO times the weight, not rounded yet. (With the
// difference of the two, which may borrow from one channel to the other:
// the product borrows as much, and the sum has it back.)
static inline uint64_t between(uint64_t from, uint64_t to, uint64_t weight) { return (from << 15) + (to - from) * weight; }

// Two pixels one above the other, mixed: 8 bits of fraction a channel.
static inline Channels mixedColumn(uint32_t topPixel, uint32_t bottomPixel, uint64_t weight)
{
    const uint64_t above = topPixel, below = bottomPixel;
    auto mixed = [weight](uint64_t above, uint64_t below) {
        return ((between(above, below, weight) + 64 * each) >> 7) & 0xFFFF * each;
    };
    return { mixed((above | above << 16) & 0xFF * each, (below | below << 16) & 0xFF * each),
        mixed((above >> 8 | above << 8) & 0xFF * each, (below >> 8 | below << 8) & 0xFF * each) };
}

// Two such columns beside each other, mixed: as channels, and as a pixel.
static inline Channels mixed(const Channels& left, const Channels& right, uint64_t weight)
{
    auto channels = [weight](uint64_t left, uint64_t right) {
        uint64_t both = ((between(left, right, weight) + one / 2 * each) >> 15) & 0xFFFF * each;
        return ((both * 0x8081 + 0x8000 * each) >> 16) & 0xFFFF * each;
    };
    return { channels(left.redBlue, right.redBlue), channels(left.greenAlpha, right.greenAlpha) };
}
static inline uint32_t mixedPixel(const Channels& left, const Channels& right, uint64_t weight)
{
    auto bytes = [weight](uint64_t left, uint64_t right) {
        return ((between(left, right, weight) + (1 << 22) * each) >> 23) & 0xFF * each;
    };
    return toPixel(bytes(left.redBlue, right.redBlue), bytes(left.greenAlpha, right.greenAlpha));
}

// COUNT columns of two rows from FIRST on (those beside the picture are its
// first and its last), mixed into TARGET. The answer has the bits that all
// their pixels have.
static uint32_t mixColumns(const uint32_t* top, const uint32_t* bottom, const Places& places, int first, int count, uint32_t weight, Channels* target)
{
    const int inside = std::clamp(-first, 0, count), outside = std::clamp(places.last() + 1 - first, inside, count);
    uint32_t all = 0xFFFFFFFF;
    if (inside) {
        all &= top[0] & bottom[0];
        std::fill(target, target + inside, mixedColumn(top[0], bottom[0], weight));
    }
    if (outside < count) {
        const int last = places.last();
        all &= top[last] & bottom[last];
        std::fill(target + outside, target + count, mixedColumn(top[last], bottom[last], weight));
    }
    const uint32_t* above = top + first + inside;
    const uint32_t* below = bottom + first + inside;
    Channels* const end = target + outside;
    for (target += inside; target < end; ++target, ++above, ++below) {
        all &= *above & *below;
        *target = mixedColumn(*above, *below, weight);
    }
    return all;
}

// Whether two rows have nothing (0: transparent) in COUNT columns from FIRST
// on, asked of all of them only when it is likely.
static bool areEmpty(const uint32_t* top, const uint32_t* bottom, const Places& places, int first, int count)
{
    const int from = places.within(first), to = places.within(first + count - 1);
    if (top[from] | bottom[from] | top[to] | bottom[to])
        return false;
    uint32_t any = 0;
    for (int i = from; i < to; ++i)
        any |= top[i] | bottom[i];
    return !any;
}

static bool isStoredAsItIs(Program);
static bool isPaintedOver(Program);
static Program lastOf(Program);

// (Of a coordinate beyond the floats' range it is no number, and neither
// is the colour there: the floats' to paint.)
static inline float fraction(float value) { return value - std::floor(value); }

// A row of a picture that is upright, scaled down to half at most, up or
// not at all: the two rows that it lies between are mixed first, column by
// column, then the columns. The places go in steps of 2^-32: a pixel's
// colour goes over into the next one's, so that it does not matter whether
// the floats have rounded to this side of a whole number or that one. False
// for the coordinates this is not for.
static bool bilerpRow(Batch& batch, Program& stage, const GatherCtx& picture, const uint32_t* top, const uint32_t* bottom, uint32_t weightDown)
{
    static constexpr double farthest = 1 << 30;
    static constexpr int mostColumns = 2 * Batch::maximum + 2;
    const double step = batch.scaled ? batch.scaleX : 1;
    const double start = (static_cast<double>(batch.x) + 0.5) * step + batch.translateX + 0.5;
    if (!(step >= 0 && step <= 2 && start > -farthest && start < farthest))
        return false;
    // (Half of a weight's last bit more: they are rounded.)
    const int64_t from = static_cast<int64_t>(start * 0x1p32) + (1 << 16);
    const int first = static_cast<int>(from >> 32) - 1;
    uint64_t place = from & 0xFFFFFFFF;
    const uint64_t steps = static_cast<uint64_t>(step * 0x1p32);
    const int columns = static_cast<int>((place + steps * (batch.count - 1)) >> 32) + 2;
    const Places places(picture.width, false);
    // (Where a layer has nothing, as most of what lies over a page has, what
    // is below stays.)
    if (areEmpty(top, bottom, places, first, columns) && isPaintedOver(stage)) {
        stage = lastOf(stage);
        return true;
    }
    Channels mixedColumns[mostColumns];
    const uint32_t all = mixColumns(top, bottom, places, first, columns, weightDown, mixedColumns);
    // Opaque pixels, whose channels nothing works with before they are
    // stored, are rounded to bytes at once.
    if (all >> 24 == 0xFF && isStoredAsItIs(stage)) {
        uint32_t* target = batch.pixelTarget();
        batch.source = { target };
        for (uint32_t* const end = target + batch.count; target < end; ++target, place += steps) {
            const Channels* left = mixedColumns + (place >> 32);
            *target = mixedPixel(left[0], left[1], place >> 17 & (one - 1));
        }
    } else {
        Channels* target = batch.channelTarget();
        batch.source = { nullptr, target, 1 };
        for (Channels* const end = target + batch.count; target < end; ++target, place += steps) {
            const Channels* left = mixedColumns + (place >> 32);
            *target = mixed(left[0], left[1], place >> 17 & (one - 1));
        }
    }
    return true;
}

static void bilerpClamp8888(Batch& batch, Program& stage)
{
    const auto& picture = contextOf<GatherCtx>(stage);
    const auto* pixels = static_cast<const uint32_t*>(picture.pixels);
    const Places columns(picture.width, picture.roundDownAtInteger), rows(picture.height, picture.roundDownAtInteger);
    const size_t count = batch.count;
    if (batch.seeded && !picture.roundDownAtInteger) {
        const float y = batch.seedY(), down = fraction(y + 0.5f);
        if (!(down >= 0)) {
            batch.unsupported = true;
            return;
        }
        const uint32_t* top = pixels + static_cast<ptrdiff_t>(rows.of(y - 0.5f)) * picture.stride;
        const uint32_t* bottom = pixels + static_cast<ptrdiff_t>(rows.of(y + 0.5f)) * picture.stride;
        if (bilerpRow(batch, stage, picture, top, bottom, fixed(down)))
            return;
    }
    Channels* target = batch.channelTarget();
    batch.computeCoordinates();
    for (size_t i = 0; i < count; ++i) {
        const float x = batch.across[i], y = batch.down[i];
        const uint32_t* top = pixels + static_cast<ptrdiff_t>(rows.of(y - 0.5f)) * picture.stride;
        const uint32_t* bottom = pixels + static_cast<ptrdiff_t>(rows.of(y + 0.5f)) * picture.stride;
        const float down = fraction(y + 0.5f), across = fraction(x + 0.5f);
        if (!(down + across >= 0)) [[unlikely]] {
            batch.unsupported = true;
            return;
        }
        const uint32_t weightDown = fixed(down);
        const int left = columns.of(x - 0.5f), right = columns.of(x + 0.5f);
        target[i] = mixed(mixedColumn(top[left], bottom[left], weightDown), mixedColumn(top[right], bottom[right], weightDown), fixed(across));
    }
    batch.source = { nullptr, target, 1 };
}

// Gradients: the colour at T, FACTOR * T + BIAS a channel. One out of 0 to
// 1 by more than the floats' rounding (a wide gamut's) is left to the
// floats, which keep it as it is up to clamp_01.
class GradientColor {
public:
    bool set(float t, const float* const factors[4], const float* const biases[4], size_t stop)
    {
        uint32_t channels[4];
        for (int i = 0; i < 4; ++i) {
            // (Asked of the float: a colour that is no number, at a place
            // beyond the floats' range, has no integer.)
            float value = (t * factors[i][stop] + biases[i][stop]) * one + 0.5f;
            if (!(value > -8 && value < one + 9)) [[unlikely]]
                return false;
            int channel = static_cast<int>(value);
            channels[i] = channel < 0 ? 0 : channel > static_cast<int>(one) ? one : channel;
        }
        color = { channels[0] | static_cast<uint64_t>(channels[2]) << 32, channels[1] | static_cast<uint64_t>(channels[3]) << 32 };
        return true;
    }

    Channels color;
};

// The colours at BATCH's x coordinates; STOPAT gives the stop before one.
template<typename StopAt> static void paintGradient(Batch& batch, const float* const factors[4], const float* const biases[4], StopAt stopAt)
{
    batch.computeCoordinates();
    Channels* target = batch.channelTarget();
    GradientColor gradient;
    for (size_t i = 0; i < batch.count; ++i) {
        const float t = batch.across[i];
        // (Across the gradient's direction one colour is the next's.)
        if ((!i || t != batch.across[i - 1]) && !gradient.set(t, factors, biases, stopAt(t))) {
            batch.unsupported = true;
            return;
        }
        target[i] = gradient.color;
    }
    batch.source = { nullptr, target, 1 };
}

static void gradient(Batch& batch, Program& stage)
{
    const auto& stops = contextOf<GradientCtx>(stage);
    size_t stop = 0;
    paintGradient(batch, stops.factors, stops.biases, [&](float t) {
        // (The stops ascend; the next pixel's is close to the last one's.)
        while (stop + 1 < stops.stopCount && t >= stops.ts[stop + 1])
            ++stop;
        while (stop && !(t >= stops.ts[stop]))
            --stop;
        return stop;
    });
}

static void evenlySpacedGradient(Batch& batch, Program& stage)
{
    const auto& stops = contextOf<GradientCtx>(stage);
    const float last = static_cast<float>(stops.stopCount - 1);
    paintGradient(batch, stops.factors, stops.biases, [last](float t) { return static_cast<size_t>(t * last); });
}

static void evenlySpaced2StopGradient(Batch& batch, Program& stage)
{
    const auto& stops = contextOf<EvenlySpaced2StopGradientCtx>(stage);
    const float* const factors[4] = { &stops.factor[0], &stops.factor[1], &stops.factor[2], &stops.factor[3] };
    const float* const biases[4] = { &stops.bias[0], &stops.bias[1], &stops.bias[2], &stops.bias[3] };
    paintGradient(batch, factors, biases, [](float) { return 0; });
}

// Colours.

static void setConstant(Batch& batch, Channels color)
{
    Channels& constant = batch.constants[batch.destination.channels == &batch.constants[0]];
    constant = color;
    batch.source = { nullptr, &constant, 0 };
}

static void blackColor(Batch& batch, Program&) { setConstant(batch, { 0, static_cast<uint64_t>(one) << 32 }); }
static void whiteColor(Batch& batch, Program&) { setConstant(batch, { one * each, one * each }); }

// (One out of 0 to 1 has a stage of its own, the floats' alone.)
static void uniformColor(Batch& batch, Program& stage)
{
    const auto& color = contextOf<UniformColorCtx>(stage);
    setConstant(batch, { fixed(color.r) | static_cast<uint64_t>(fixed(color.b)) << 32, fixed(color.g) | static_cast<uint64_t>(fixed(color.a)) << 32 });
}

static void swapRb(Batch& batch, Program&) { batch.source.exchanged = !batch.source.exchanged; }
static void swapRbDst(Batch& batch, Program&) { batch.destination.exchanged = !batch.destination.exchanged; }
static void moveSrcDst(Batch& batch, Program&) { batch.destination = batch.source; }
static void load8888(Batch& batch, Program& stage) { batch.source = { rowOf<const uint32_t>(stage, batch) }; }
static void load8888Dst(Batch& batch, Program& stage) { batch.destination = { rowOf<const uint32_t>(stage, batch) }; }

// Not 0 if one of WORD's channels is above 2^15 (with 2^15 - 1 more it has
// bit 16 or 17).
static inline uint64_t aboveOne(uint64_t word) { return (word + (one - 1) * each) & 0x30000 * each; }

static inline uint64_t atMostOne(uint64_t word)
{
    if (aboveOne(word)) [[unlikely]] {
        uint64_t low = std::min<uint64_t>(word & 0xFFFFFFFF, one), high = std::min<uint64_t>(word >> 32, one);
        return low | high << 32;
    }
    return word;
}

static void clamp01(Batch& batch, Program&)
{
    const BatchColor source = batch.source;
    if (source.pixels || !source.step)
        return;
    Channels* target = batch.channelTarget();
    for (size_t i = 0; i < batch.count; ++i)
        target[i] = { atMostOne(source.channels[i].redBlue), atMostOne(source.channels[i].greenAlpha) };
    batch.source.channels = target;
}

// Coverage: the source times a factor a pixel (SCALEAT gives it), or
// between the destination and the source by it.

template<typename ScaleAt> static void scale(Batch& batch, ScaleAt scaleAt)
{
    const BatchColor source = batch.source;
    Channels* target = batch.channelTarget();
    for (size_t i = 0; i < batch.count; ++i) {
        const Channels color = source.at(i);
        const uint32_t factor = scaleAt(i);
        target[i] = { rounded(color.redBlue * factor), rounded(color.greenAlpha * factor) };
    }
    batch.source = { nullptr, target, 1, source.exchanged };
}

// The word of a colour whose red and blue are exchanged against another's.
static inline uint64_t turned(uint64_t redBlue, bool exchanged)
{
    return exchanged ? redBlue << 32 | redBlue >> 32 : redBlue;
}

template<typename ScaleAt> static void lerp(Batch& batch, ScaleAt scaleAt)
{
    const BatchColor source = batch.source, destination = batch.destination;
    const bool exchanged = source.exchanged != destination.exchanged;
    Channels* target = batch.channelTarget();
    for (size_t i = 0; i < batch.count; ++i) {
        const Channels from = destination.at(i), to = source.at(i);
        const uint32_t factor = scaleAt(i);
        target[i] = { rounded(turned(from.redBlue, exchanged) * (one - factor) + to.redBlue * factor), rounded(from.greenAlpha * (one - factor) + to.greenAlpha * factor) };
    }
    batch.source = { nullptr, target, 1, source.exchanged };
}

static inline uint32_t byteScale(uint8_t byte) { return (byte * 0x8081u + 0x40) >> 8; }

static void scale1Float(Batch& batch, Program& stage)
{
    scale(batch, [factor = fixed(contextOf<float>(stage))](size_t) { return factor; });
}
static void lerp1Float(Batch& batch, Program& stage)
{
    lerp(batch, [factor = fixed(contextOf<float>(stage))](size_t) { return factor; });
}
static void scaleU8(Batch& batch, Program& stage)
{
    scale(batch, [mask = rowOf<const uint8_t>(stage, batch)](size_t i) { return byteScale(mask[i]); });
}
static void lerpU8(Batch& batch, Program& stage)
{
    lerp(batch, [mask = rowOf<const uint8_t>(stage, batch)](size_t i) { return byteScale(mask[i]); });
}

// A clip's coverage, from the first of these stages to the others in the
// pipeline's memory: room for kMaxStride numbers of 32 bits.
static void storeSrcA(Batch& batch, Program& stage)
{
    auto* alphas = static_cast<uint32_t*>(stage->ctx);
    for (size_t i = 0; i < batch.count; ++i)
        alphas[i] = batch.source.alphaAt(i);
}
static void scaleNative(Batch& batch, Program& stage)
{
    scale(batch, [alphas = &contextOf<uint32_t>(stage)](size_t i) { return alphas[i]; });
}
static void lerpNative(Batch& batch, Program& stage)
{
    lerp(batch, [alphas = &contextOf<uint32_t>(stage)](size_t i) { return alphas[i]; });
}

static void premul(Batch& batch, Program&)
{
    const BatchColor source = batch.source;
    Channels* target = batch.channelTarget();
    for (size_t i = 0; i < batch.count; ++i) {
        const Channels color = source.at(i);
        const uint64_t alpha = color.alpha();
        target[i] = { rounded(color.redBlue * alpha), ((color.greenAlpha & 0xFFFFFFFF) * alpha + one / 2) >> 15 | alpha << 32 };
    }
    batch.source = { nullptr, target, 1, source.exchanged };
}

// Blends.

// Each pixel's source and destination through BLEND, red and blue in the
// source's order. One that ADDS makes up to 3.0 of channels of 1.0, which
// are as many bits as there are: of more than 1.0 (pixels that are not
// premultiplied, blended before) it is left to the floats.
template<bool adds = false, typename Blend> static void blend(Batch& batch, Blend blend)
{
    const BatchColor source = batch.source, destination = batch.destination;
    const bool exchanged = source.exchanged != destination.exchanged;
    Channels* target = batch.channelTarget();
    uint64_t sums = 0;
    for (size_t i = 0; i < batch.count; ++i) {
        const Channels above = source.at(i);
        Channels below = destination.at(i);
        below.redBlue = turned(below.redBlue, exchanged);
        if constexpr (adds)
            sums |= aboveOne(above.redBlue) | aboveOne(above.greenAlpha) | aboveOne(below.redBlue) | aboveOne(below.greenAlpha);
        target[i] = blend(above, below);
    }
    if (sums) [[unlikely]] {
        batch.unsupported = true;
        return;
    }
    batch.source = { nullptr, target, 1, source.exchanged };
}

// The source times the destination's alpha.
static void srcin(Batch& batch, Program&)
{
    scale(batch, [destination = batch.destination](size_t i) { return destination.alphaAt(i); });
}

static void dstin(Batch& batch, Program&)
{
    blend(batch, [](const Channels& source, const Channels& destination) -> Channels {
        return { rounded(destination.redBlue * source.alpha()), rounded(destination.greenAlpha * source.alpha()) };
    });
}

static void dstout(Batch& batch, Program&)
{
    blend(batch, [](const Channels& source, const Channels& destination) -> Channels {
        const uint32_t rest = one - source.alpha();
        return { rounded(destination.redBlue * rest), rounded(destination.greenAlpha * rest) };
    });
}

// Two words' channels, each times the other's: at most 1.0 * 1.0 each.
static inline uint64_t product(uint64_t first, uint64_t second)
{
    return (first & 0xFFFFFFFF) * (second & 0xFFFFFFFF) + ((first >> 32) * (second >> 32) << 32);
}

static void multiply(Batch& batch, Program&)
{
    blend<true>(batch, [](const Channels& source, const Channels& destination) -> Channels {
        const uint32_t sourceRest = one - source.alpha(), destinationRest = one - destination.alpha();
        return { rounded(product(source.redBlue, destination.redBlue) + source.redBlue * destinationRest + destination.redBlue * sourceRest),
            rounded(product(source.greenAlpha, destination.greenAlpha) + source.greenAlpha * destinationRest + destination.greenAlpha * sourceRest) };
    });
}

static void screen(Batch& batch, Program&)
{
    blend<true>(batch, [](const Channels& source, const Channels& destination) -> Channels {
        return { rounded((source.redBlue + destination.redBlue) * one - product(source.redBlue, destination.redBlue)),
            rounded((source.greenAlpha + destination.greenAlpha) * one - product(source.greenAlpha, destination.greenAlpha)) };
    });
}

// The store, by itself and with the blend before it.

static void store8888(Batch& batch, Program& stage)
{
    const BatchColor source = batch.source;
    auto* pixels = rowOf<uint32_t>(stage, batch);
    if (source.pixels) {
        if (!source.exchanged)
            memmove(pixels, source.pixels, batch.count * sizeof(uint32_t));
        else {
            for (size_t i = 0; i < batch.count; ++i)
                pixels[i] = exchangeRedBlue(source.pixels[i]);
        }
        return;
    }
    for (size_t i = 0; i < batch.count; ++i) {
        const Channels color = source.at(i);
        pixels[i] = toPixel(toBytes(turned(color.redBlue, source.exchanged) * 255), toBytes(color.greenAlpha * 255));
    }
}

// SOURCE over PIXELS, whose red and blue are its own exchanged with
// EXCHANGED.
static void storeOver(const BatchColor& source, bool exchanged, uint32_t* pixels, size_t count)
{
    if (source.pixels) {
        // Bytes: 16 bits a channel hold the product, rounded as the floats
        // round it (a 255th is never halfway).
        constexpr uint64_t bytes = 0x00FF00FF00FF00FF;
        auto wide = [](uint32_t pixel) { return (pixel & 0xFF00FFull) | (pixel & 0xFF00FF00ull) << 24; };
        for (size_t i = 0; i < count; ++i) {
            uint32_t pixel = source.pixels[i];
            if (!pixel)
                continue;
            if (exchanged)
                pixel = exchangeRedBlue(pixel);
            const uint32_t rest = 255 - (pixel >> 24);
            if (!rest) {
                pixels[i] = pixel;
                continue;
            }
            uint64_t below = wide(pixels[i]) * rest + 0x0080008000800080;
            uint64_t sum = ((below + (below >> 8 & bytes)) >> 8 & bytes) + wide(pixel);
            if (uint64_t over = sum & 0x0100010001000100) [[unlikely]]
                sum = (sum | (over - (over >> 8))) & bytes;
            pixels[i] = static_cast<uint32_t>(sum | sum >> 24);
        }
        return;
    }
    for (size_t i = 0; i < count; ++i) {
        const Channels color = source.at(i);
        const uint64_t below = pixels[i];
        const uint32_t rest = one - color.alpha();
        pixels[i] = toPixel(toBytes(turned(color.redBlue, exchanged) * 255 + ((below | below << 16) & 0xFF * each) * rest),
            toBytes(color.greenAlpha * 255 + ((below >> 8 | below << 8) & 0xFF * each) * rest));
    }
}

static void srcoverRgba8888(Batch& batch, Program& stage)
{
    storeOver(batch.source, batch.source.exchanged, rowOf<uint32_t>(stage, batch), batch.count);
}

static bool isStage(Program, SkRasterPipelineOp);
static bool isLast(Program);

static void srcover(Batch& batch, Program& stage)
{
    // Over the pixels that the pipeline ends with a store to, as most do:
    // one step.
    const bool exchanged = isStage(stage + 1, SkRasterPipelineOp::swap_rb);
    const Program store = stage + 1 + exchanged;
    if (isStage(store, SkRasterPipelineOp::store_8888) && isLast(store) && batch.destination.pixels == rowOf<const uint32_t>(store, batch) && batch.destination.exchanged == exchanged) {
        storeOver(batch.source, batch.source.exchanged != exchanged, rowOf<uint32_t>(store, batch), batch.count);
        stage = store;
        return;
    }
    blend<true>(batch, [](const Channels& source, const Channels& destination) -> Channels {
        const uint32_t rest = one - source.alpha();
        return { source.redBlue + rounded(destination.redBlue * rest), source.greenAlpha + rounded(destination.greenAlpha * rest) };
    });
}

// A stage as a pipeline has it: Skia keeps a function for each, the port
// the address of one of these.
struct Stage {
    SkRasterPipelineOp op;
    void (*run)(Batch&, Program&);
    // It keeps numbers for others in memory for kMaxStride pixels.
    bool isNarrow { false };
};

static const Stage stages[] = {
    { SkRasterPipelineOp::seed_shader, seedShader },
    { SkRasterPipelineOp::matrix_translate, matrixTranslate },
    { SkRasterPipelineOp::matrix_scale_translate, matrixScaleTranslate },
    { SkRasterPipelineOp::matrix_2x3, matrix2x3 },
    { SkRasterPipelineOp::clamp_x_1, clampX1 },
    { SkRasterPipelineOp::xy_to_radius, xyToRadius },
    { SkRasterPipelineOp::gather_8888, gather8888 },
    { SkRasterPipelineOp::bilerp_clamp_8888, bilerpClamp8888 },
    { SkRasterPipelineOp::gradient, gradient },
    { SkRasterPipelineOp::evenly_spaced_gradient, evenlySpacedGradient },
    { SkRasterPipelineOp::evenly_spaced_2_stop_gradient, evenlySpaced2StopGradient },
    { SkRasterPipelineOp::black_color, blackColor },
    { SkRasterPipelineOp::white_color, whiteColor },
    { SkRasterPipelineOp::uniform_color, uniformColor },
    { SkRasterPipelineOp::swap_rb, swapRb },
    { SkRasterPipelineOp::swap_rb_dst, swapRbDst },
    { SkRasterPipelineOp::move_src_dst, moveSrcDst },
    { SkRasterPipelineOp::load_8888, load8888 },
    { SkRasterPipelineOp::load_8888_dst, load8888Dst },
    { SkRasterPipelineOp::clamp_01, clamp01 },
    { SkRasterPipelineOp::premul, premul },
    { SkRasterPipelineOp::scale_1_float, scale1Float },
    { SkRasterPipelineOp::lerp_1_float, lerp1Float },
    { SkRasterPipelineOp::scale_u8, scaleU8 },
    { SkRasterPipelineOp::lerp_u8, lerpU8 },
    { SkRasterPipelineOp::store_src_a, storeSrcA, true },
    { SkRasterPipelineOp::scale_native, scaleNative, true },
    { SkRasterPipelineOp::lerp_native, lerpNative, true },
    { SkRasterPipelineOp::srcin, srcin },
    { SkRasterPipelineOp::dstin, dstin },
    { SkRasterPipelineOp::dstout, dstout },
    { SkRasterPipelineOp::srcover, srcover },
    { SkRasterPipelineOp::multiply, multiply },
    { SkRasterPipelineOp::screen, screen },
    { SkRasterPipelineOp::srcover_rgba_8888, srcoverRgba8888 },
    { SkRasterPipelineOp::store_8888, store8888 },
};
// (just_return.)
static const Stage endStage { SkRasterPipelineOp::seed_shader, nullptr };

static const Stage& stageOf(Program stage) { return *reinterpret_cast<const Stage*>(stage->fn); }
static SkOpts::StageFn functionOf(const Stage& stage) { return reinterpret_cast<SkOpts::StageFn>(const_cast<Stage*>(&stage)); }
static bool isStage(Program stage, SkRasterPipelineOp op) { return stageOf(stage).run && stageOf(stage).op == op; }
static bool isLast(Program stage) { return !stageOf(stage + 1).run; }

// Whether the stages after STAGE do no more with an opaque pixel than put
// it where it goes.
static bool isStoredAsItIs(Program stage)
{
    while (stageOf(++stage).run) {
        switch (stageOf(stage).op) {
        case SkRasterPipelineOp::clamp_01:
        case SkRasterPipelineOp::swap_rb:
        case SkRasterPipelineOp::swap_rb_dst:
        case SkRasterPipelineOp::load_8888_dst:
        case SkRasterPipelineOp::srcover:
        case SkRasterPipelineOp::srcover_rgba_8888:
        case SkRasterPipelineOp::store_8888:
            break;
        default:
            return false;
        }
    }
    return true;
}

static Program lastOf(Program stage)
{
    while (!isLast(stage))
        ++stage;
    return stage;
}

// Whether they lay it over the pixels that they store to, so that a
// transparent one changes nothing. (It may be laid over what the stages
// before have made instead, a gradient, which is to be stored then.)
static bool isPaintedOver(Program stage)
{
    if (!isStoredAsItIs(stage))
        return false;
    const MemoryCtx* loaded = nullptr;
    bool isOver = false, exchanged = false;
    while (stageOf(++stage).run) {
        switch (stageOf(stage).op) {
        case SkRasterPipelineOp::load_8888_dst:
            loaded = &contextOf<MemoryCtx>(stage);
            exchanged = false;
            break;
        case SkRasterPipelineOp::swap_rb_dst:
            exchanged ^= !isOver;
            break;
        case SkRasterPipelineOp::swap_rb:
            exchanged ^= isOver;
            break;
        case SkRasterPipelineOp::srcover:
            if (!loaded || isOver)
                return false;
            isOver = true;
            break;
        case SkRasterPipelineOp::store_8888: {
            const auto& stored = contextOf<MemoryCtx>(stage);
            return isLast(stage) && isOver && !exchanged && loaded->pixels == stored.pixels && loaded->stride == stored.stride;
        }
        case SkRasterPipelineOp::srcover_rgba_8888:
            return isLast(stage) && !isOver;
        default:
            break;
        }
    }
    return false;
}

// The same pipeline in Skia's floats.
static void runInFloats(size_t left, size_t top, size_t right, size_t bottom, Program program, size_t length, SkSpan<MemoryCtxPatch> patches, uint8_t* tail)
{
    if (left >= right || top >= bottom)
        return;
    std::unique_ptr<SkRasterPipelineStage[]> copy(new SkRasterPipelineStage[length + 1]);
    for (size_t i = 0; i < length; ++i)
        copy[i] = { SkOpts::ops_highp[static_cast<int>(stageOf(program + i).op)], program[i].ctx };
    copy[length] = { SkOpts::just_return_highp, nullptr };
    SkOpts::start_pipeline_highp(left, top, right, bottom, copy.get(), patches, tail);
}

// What a pipeline paints: PROGRAM's LENGTH stages, WIDTH pixels at a time.
struct Area {
    size_t left;
    size_t top;
    size_t right;
    size_t bottom;
    Program program;
    size_t length;
    size_t width;
};

struct Place {
    size_t x;
    size_t y;
};

// Paints the rows from TOP to BOTTOM of AREA. The answer is where the floats
// have to go on, in the row BOTTOM when they do not.
static Place paintRows(const Area& area, size_t top, size_t bottom)
{
    static constexpr Channels transparent { 0, 0 };
    const Program end = area.program + area.length;
    for (size_t y = top; y < bottom; ++y) {
        for (size_t x = area.left; x < area.right; x += area.width) {
            Batch batch;
            batch.x = x;
            batch.y = y;
            batch.count = std::min(area.width, area.right - x);
            batch.source = batch.destination = { nullptr, &transparent, 0 };
            for (Program stage = area.program; stage < end && !batch.unsupported; ++stage)
                stageOf(stage).run(batch, stage);
            if (batch.unsupported)
                return { x, y };
        }
    }
    return { area.left, bottom };
}

static MlxSkiaWorkSharer s_shareWork;

// The rows in parts of about so many pixels, an eighth of a millisecond's to
// half a one's, when there are several of them.
static constexpr size_t pixelsOfPart = 32 * 1024;
static constexpr size_t mostParts = 32;

struct Parts {
    const Area& area;
    size_t count;
    Place ends[mostParts];

    size_t top(size_t part) const { return area.top + (area.bottom - area.top) * part / count; }
    static void paint(void* parts, size_t part)
    {
        auto& self = *static_cast<Parts*>(parts);
        self.ends[part] = paintRows(self.area, self.top(part), self.top(part + 1));
    }
};

static void startPipeline(size_t left, size_t top, size_t right, size_t bottom, SkRasterPipelineStage* program, SkSpan<MemoryCtxPatch> patches, uint8_t* tail)
{
    if (left >= right || top >= bottom)
        return;
    Area area { left, top, right, bottom, program, 0, Batch::maximum };
    for (; stageOf(program + area.length).run; ++area.length) {
        if (stageOf(program + area.length).isNarrow)
            area.width = kMaxStride;
    }
    // (Numbers kept in the pipeline's memory are one row's at a time.)
    Parts parts { area, 1 };
    if (s_shareWork && area.width == Batch::maximum)
        parts.count = std::clamp<size_t>((right - left) * (bottom - top) / pixelsOfPart, 1, std::min(mostParts, bottom - top));
    if (parts.count == 1)
        Parts::paint(&parts, 0);
    else
        s_shareWork(parts.count, Parts::paint, &parts);
    for (size_t part = 0; part < parts.count; ++part) {
        const auto [x, y] = parts.ends[part];
        const size_t end = parts.top(part + 1);
        if (y >= end)
            continue;
        runInFloats(x, y, right, y + 1, program, area.length, patches, tail);
        runInFloats(left, y + 1, right, end, program, area.length, patches, tail);
    }
}

} // namespace

void installMlxSkiaPipeline()
{
    for (const Stage& stage : stages)
        SkOpts::ops_lowp[static_cast<int>(stage.op)] = functionOf(stage);
    SkOpts::just_return_lowp = functionOf(endStage);
    SkOpts::start_pipeline_lowp = startPipeline;
}

void setMlxSkiaWorkSharer(MlxSkiaWorkSharer shareWork) { s_shareWork = shareWork; }

} // namespace WebCore

#endif // USE(SKIA)

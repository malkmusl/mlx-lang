// Skia's raster pipeline in integers for the port (PORT.md,
// "Compositing"). What Skia does not blit with a routine of its own
// (SkiaRoutinesMlx.cpp) it paints with a pipeline of stages: coordinates, a
// picture's pixels or a gradient's colours at them, coverage, a blend, the
// store. Its processors' versions have two of each stage, in floats and in
// 16 bits a channel ("lowp"); built for no vector registers
// (projects/webkit/skia.mlx) it has the floats alone, a pixel at a time and
// a call a stage: 200 to 500 ns a pixel.
//
// These are the port's stages: those that the pages of the web ask for
// most, on up to 256 pixels at a time, each a call or a few into
// libmlxpixels.so (port/MlxWebPixels.h), whose loops are the processor's
// vector registers': 1 to 4 ns a pixel, a pipeline. A stage does little by
// itself: a picture's pixels are a place in memory until something works
// with them, coordinates in a row a line, one colour one number.
//
// A pipeline with any other stage runs in Skia's floats as before, and so
// do the pixels of one whose numbers these do not cover
// (Batch::unsupported). Skia has some of the stages in floats alone (a
// picture repeated): the pipelines it starts in floats come here too.
//
// The colour a pipeline stores is the floats' or, where the rounding to
// bytes lies between the two, 1 of 255 beside it: the places in a picture
// and in a gradient's stops come from the same floats and are equal, a
// stage rounds a channel by 2^-16 of 1.0 at most and bilinear pixels by
// 2^-14, which after a dozen stages is a tenth of 1 of 255. Bytes blended
// over bytes are the floats' own. That is one pipeline: what is painted
// with several, a layer or an image filter's picture, adds theirs up, and a
// blend that makes much of little (the hue of a grey, a dodge) shows more
// of it. (tests/skia/check.sh compares them.)
#include "config.h"
#include "MlxSkiaPipeline.h"

#if USE(SKIA)
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include "src/core/SkMemset.h"
#include "src/core/SkOpts.h"
#include "src/core/SkRasterPipeline.h"
#include "src/core/SkRasterPipelineOpContexts.h"
#include "src/core/SkRasterPipelineOpList.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include "port/MlxWebPixels.h"
#include <algorithm>
#include <bit>
#include <cfloat>
#include <cmath>
#include <cstring>
#include <memory>

// (Skia's: every pipeline in floats, for its tests and the port's.)
extern bool gForceHighPrecisionRasterPipeline;

namespace WebCore {

namespace {

using namespace SkRasterPipelineContexts;

// A colour between two stages: four channels of 16 bits in the order that a
// pixel's bytes have, 1.0 is 2^15. A sum may pass 1.0, as the floats' does
// where a pixel is not premultiplied, until clamp_01 or the store takes it
// back.
static constexpr uint32_t one = 1 << 15;
static constexpr uint64_t each = 0x0001000100010001;
static constexpr int alphaShift = 48;

static inline uint32_t fixed(float value) { return static_cast<uint32_t>(value * one + 0.5f); }

static inline uint64_t exchangeRedBlue(uint64_t color)
{
    return (color & 0xFFFF0000FFFF0000) | (color >> 32 & 0xFFFF) | (color & 0xFFFF) << 32;
}

// One of the two colours of a batch (Skia's r g b a and dr dg db da): as
// the pixels are in memory, as channels, or one for all pixels.
struct BatchColor {
    const uint32_t* pixels { nullptr };
    const uint64_t* channels { nullptr };
    uint64_t constant { 0 };
    // Red and blue are to be exchanged still.
    bool exchanged { false };
    // What is known of it: each alpha is 1.0; a channel may be above 1.0.
    bool opaque { false };
    bool mayExceed { false };

    bool isConstant() const { return !pixels && !channels; }
};

// The coordinates of a batch one way: a line's, STEP times a pixel's middle
// and BASE, which are the same bits as those of Skia's stages, or the
// batch's array.
struct Axis {
    float base { 0 };
    float step { 0 };
    bool isLine { true };
    // They never go back, so that the first and the last one bound them.
    bool ascends { true };
    // They are from 0 to 1.
    bool isUnit { false };
    // (Those of a line.) They are to be repeated in a picture still.
    const TileCtx* repeated { nullptr };

    bool isConstant() const { return isLine && !step; }
};

// The pixels a pipeline works on at once: some of a row.
struct Batch {
    static constexpr size_t maximum = 256;
    static constexpr size_t room = maximum + MLXWEB_PIXELS_ROOM;

    size_t x;
    size_t y;
    size_t count;
    BatchColor source;
    BatchColor destination;
    // The numbers are none that these stages compute with: this batch and
    // what follows it go to Skia's floats.
    bool unsupported { false };
    Axis across;
    Axis down;
    // Whose coverage CLIP is: the memory that Skia's stages would have it in.
    const void* clipped { nullptr };

    // The two colours, each in one of these (move_src_dst makes the source
    // of before the destination), and what is between two steps of a stage.
    uint64_t channels[2][room];
    uint32_t pixels[2][room];
    uint64_t between[2][room];
    // (Four factors have a colour's bytes, and are filled as one.)
    static constexpr size_t factorsRoom = maximum + 4 * MLXWEB_PIXELS_ROOM;
    uint16_t factors[factorsRoom];
    uint16_t clip[factorsRoom];
    float acrosses[room];
    float downs[room];

    // Where the next source goes; it may be where the present one is.
    uint64_t* channelTarget() { return channels[destination.channels == channels[0]]; }
    uint32_t* pixelTarget() { return pixels[destination.pixels == pixels[0]]; }

    float first(const Axis& axis) const { return axis.base + (static_cast<float>(static_cast<uint32_t>(x)) + 0.5f) * axis.step; }

    // The coordinates of an axis as numbers.
    float* compute(Axis& axis, float* numbers)
    {
        if (axis.isLine) {
            mlxweb_pixels_ramp(numbers, x, count, axis.base, axis.step);
            axis.isLine = false;
            axis.ascends = axis.step >= 0;
            if (const TileCtx* tile = axis.repeated) {
                axis.repeated = nullptr;
                repeat(axis, numbers, *tile);
            }
        }
        return numbers;
    }
    float* computeAcross() { return compute(across, acrosses); }
    float* computeDown() { return compute(down, downs); }

    void repeat(Axis& axis, float* numbers, const TileCtx& tile)
    {
        for (size_t i = 0; i < count; ++i)
            numbers[i] = numbers[i] - std::floor(numbers[i] * tile.invScale) * tile.scale;
        axis.ascends = false;
    }

    // COLOR's channels, red and blue exchanged against what is to be with
    // EXCHANGED: where they are, or made in ROOM.
    const uint64_t* channelsOf(const BatchColor& color, bool exchanged, uint64_t* room) const
    {
        const bool turn = color.exchanged != exchanged;
        if (color.pixels)
            mlxweb_pixels_widen(room, color.pixels, count, turn);
        else if (!color.channels)
            mlxweb_pixels_fill(room, turn ? exchangeRedBlue(color.constant) : color.constant, count);
        else if (turn) {
            for (size_t i = 0; i < count; ++i)
                room[i] = exchangeRedBlue(color.channels[i]);
        } else
            return color.channels;
        return room;
    }

    // COLOR's alphas as factors, or with REST what they lack to 1.0.
    const uint16_t* alphasOf(const BatchColor& color, bool rest, uint16_t* target)
    {
        isInRange(color);
        if (color.isConstant() || color.opaque) {
            const uint32_t alpha = color.opaque ? one : static_cast<uint32_t>(color.constant >> alphaShift);
            return setFactors(rest ? one - alpha : alpha, target);
        }
        mlxweb_pixels_alpha_factors(target, channelsOf(color, color.exchanged, between[1]), count, rest);
        return target;
    }
    const uint16_t* setFactors(uint32_t factor, uint16_t* target)
    {
        mlxweb_pixels_fill(reinterpret_cast<uint64_t*>(target), factor * each, (count + 3) / 4);
        return target;
    }

    // Whether the stages can multiply COLOR: with channels of 1.0 at most.
    // (A sum of rounded ones may be a little above that; it is made 1.0.)
    bool isInRange(const BatchColor& color)
    {
        if (color.mayExceed && color.channels && mlxweb_pixels_exceeds(color.channels, count)) [[unlikely]] {
            constexpr uint64_t highest = 0x7FFF * each;
            for (size_t i = 0; i < count; ++i) {
                const uint64_t above = color.channels[i] & 0x8000 * each, rest = color.channels[i] & highest;
                // (4 or more in a channel that has 1.0.)
                unsupported |= !!((above - (above >> 15)) & rest & ~(3 * each));
            }
            mlxweb_pixels_at_most_one(const_cast<uint64_t*>(color.channels), count);
        }
        return !unsupported;
    }
};

using Program = const SkRasterPipelineStage*;

template<typename Context> static const Context& contextOf(Program stage) { return *static_cast<const Context*>(stage->ctx); }

template<typename Pixel> static Pixel* rowOf(Program stage, size_t x, size_t y)
{
    const auto& memory = contextOf<MemoryCtx>(stage);
    return static_cast<Pixel*>(memory.pixels) + static_cast<ptrdiff_t>(y) * memory.stride + x;
}
template<typename Pixel> static Pixel* rowOf(Program stage, const Batch& batch) { return rowOf<Pixel>(stage, batch.x, batch.y); }

// Coordinates.

static void seedShader(Batch& batch, Program&)
{
    batch.across = { 0, 1 };
    batch.down = { static_cast<float>(static_cast<uint32_t>(batch.y)) + 0.5f, 0 };
}

// As the shader's seed has them.
static bool isSeed(const Axis& across) { return across.isLine && !across.base && across.step == 1 && !across.repeated; }

static void matrixTranslate(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    if (isSeed(batch.across))
        batch.across.base = matrix[0];
    else {
        float* across = batch.computeAcross();
        for (size_t i = 0; i < batch.count; ++i)
            across[i] += matrix[0];
        batch.across.isUnit = false;
    }
    if (batch.down.isConstant())
        batch.down.base += matrix[1];
    else {
        float* down = batch.computeDown();
        for (size_t i = 0; i < batch.count; ++i)
            down[i] += matrix[1];
    }
}

static void matrixScaleTranslate(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    if (isSeed(batch.across))
        batch.across = { matrix[2], matrix[0] };
    else {
        float* across = batch.computeAcross();
        for (size_t i = 0; i < batch.count; ++i)
            across[i] = matrix[2] + across[i] * matrix[0];
        batch.across.ascends = batch.across.isUnit = false;
    }
    if (batch.down.isConstant())
        batch.down.base = matrix[3] + batch.down.base * matrix[1];
    else {
        float* down = batch.computeDown();
        for (size_t i = 0; i < batch.count; ++i)
            down[i] = matrix[3] + down[i] * matrix[1];
    }
}

static void matrix2x3(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    if (isSeed(batch.across) && batch.down.isConstant()) {
        const float y = batch.down.base;
        batch.across = { matrix[2] + y * matrix[1], matrix[0] };
        batch.down = { matrix[5] + y * matrix[4], matrix[3] };
        return;
    }
    float* across = batch.computeAcross();
    float* down = batch.computeDown();
    for (size_t i = 0; i < batch.count; ++i) {
        const float x = across[i], y = down[i];
        across[i] = (matrix[2] + y * matrix[1]) + x * matrix[0];
        down[i] = (matrix[5] + y * matrix[4]) + x * matrix[3];
    }
    batch.across.ascends = batch.across.isUnit = false;
}

static void matrixPerspective(Batch& batch, Program& stage)
{
    const float* matrix = &contextOf<float>(stage);
    float* across = batch.computeAcross();
    float* down = batch.computeDown();
    for (size_t i = 0; i < batch.count; ++i) {
        const float x = across[i], y = down[i];
        const float far = 1 / ((matrix[8] + y * matrix[7]) + x * matrix[6]);
        across[i] = ((matrix[2] + y * matrix[1]) + x * matrix[0]) * far;
        down[i] = ((matrix[5] + y * matrix[4]) + x * matrix[3]) * far;
    }
    batch.across.ascends = batch.across.isUnit = false;
}

static inline float clamped(float value, float least, float most)
{
    value = value > least ? value : least;
    return value < most ? value : most;
}

template<uint32_t how> static void unitX(Batch& batch, Program&)
{
    // (From 2^23 on each float is a whole number, which the floats know.)
    static constexpr float most = 1 << 23;
    if (batch.across.isConstant()) {
        float number[1 + MLXWEB_PIXELS_ROOM] = { batch.across.base };
        batch.unsupported = how != MLXWEB_PIXELS_CLAMPED && !(number[0] > -most && number[0] < most);
        mlxweb_pixels_unit(number, 1, how);
        batch.across.base = number[0];
        return;
    }
    float* across = batch.computeAcross();
    if (how != MLXWEB_PIXELS_CLAMPED) {
        const size_t last = batch.count - 1;
        if (batch.across.ascends ? !(across[0] > -most && across[last] < most) : mlxweb_pixels_within(across, batch.count, -most, most) <= last) {
            batch.unsupported = true;
            return;
        }
    }
    mlxweb_pixels_unit(across, batch.count, how);
    if (how != MLXWEB_PIXELS_CLAMPED)
        batch.across.ascends = false;
    batch.across.isUnit = true;
}

// (Within one row the coordinate is a batch's own, one and the same.)
static float repeatedAt(float value, const TileCtx& tile) { return value - std::floor(value * tile.invScale) * tile.scale; }

static float mirroredAt(float value, const TileCtx& tile)
{
    const float there = value - std::floor(value * tile.invScale * 0.5f) * 2 * tile.scale;
    const float back = std::floor(there * tile.invScale);
    const float place = there - 2 * back * (there - tile.scale);
    return std::bit_cast<float>(std::bit_cast<uint32_t>(place) + tile.mirrorBiasDir * static_cast<int>(back));
}

template<float (*tiled)(float, const TileCtx&)> static void tile(Batch& batch, Axis& axis, float* numbers, const TileCtx& context)
{
    if (axis.isConstant()) {
        axis.base = tiled(axis.base, context);
        return;
    }
    batch.compute(axis, numbers);
    for (size_t i = 0; i < batch.count; ++i)
        numbers[i] = tiled(numbers[i], context);
    axis.ascends = false;
}

static void repeatX(Batch& batch, Program& stage)
{
    const auto& context = contextOf<TileCtx>(stage);
    if (batch.across.isLine && batch.across.step == 1 && !batch.across.repeated)
        batch.across.repeated = &context;
    else
        tile<repeatedAt>(batch, batch.across, batch.acrosses, context);
}
static void repeatY(Batch& batch, Program& stage) { tile<repeatedAt>(batch, batch.down, batch.downs, contextOf<TileCtx>(stage)); }
static void mirrorX(Batch& batch, Program& stage) { tile<mirroredAt>(batch, batch.across, batch.acrosses, contextOf<TileCtx>(stage)); }
static void mirrorY(Batch& batch, Program& stage) { tile<mirroredAt>(batch, batch.down, batch.downs, contextOf<TileCtx>(stage)); }

static void xyToRadius(Batch& batch, Program&)
{
    mlxweb_pixels_radius(batch.computeAcross(), batch.computeDown(), batch.count);
    batch.across.ascends = batch.across.isUnit = false;
}

static void xyToUnitAngle(Batch& batch, Program&)
{
    mlxweb_pixels_angle(batch.computeAcross(), batch.computeDown(), batch.count);
    batch.across.ascends = false;
    batch.across.isUnit = true;
}

// A picture's pixels.

enum class Tiling : uint8_t { Clamped, Repeated, Mirrored };

// The place of coordinates in a picture of SIZE pixels one way, as Skia's
// ix_and_ptr() has it: within the picture, and with DOWN the pixel before
// at a whole number.
class Places {
public:
    Places(float size, bool down)
        : m_most(std::bit_cast<float>(std::bit_cast<uint32_t>(size) - 1))
        , m_size(static_cast<int>(size))
        , m_down(down)
    {
    }

    int of(float value) const
    {
        value = clamped(value, FLT_MIN, m_most);
        return static_cast<int>(std::bit_cast<float>(std::bit_cast<uint32_t>(value) - m_down));
    }
    float most() const { return m_most; }
    int size() const { return m_size; }

    // Where PLACE, a whole number, is in a picture that goes on with TILING.
    int tiled(int64_t place, Tiling tiling) const
    {
        if (tiling == Tiling::Clamped)
            return static_cast<int>(std::clamp<int64_t>(place, 0, m_size - 1));
        const int64_t period = tiling == Tiling::Mirrored ? 2 * static_cast<int64_t>(m_size) : m_size;
        int64_t within = place % period;
        if (within < 0)
            within += period;
        return static_cast<int>(within < m_size ? within : period - 1 - within);
    }

    // Whether the coordinates of BATCH are each one place after the last:
    // then sets FIRST, the first one's (perhaps outside the picture). The
    // floats round, which matters close to a whole number: below 8192 they
    // are exact for a translation of whole 2048ths, and otherwise a 64th is
    // far enough. (Repeated ones are divided too: there it has to be.)
    bool areConsecutive(const Batch& batch, int& first) const
    {
        const Axis& across = batch.across;
        if (!across.isLine || across.step != 1)
            return false;
        double start = static_cast<double>(batch.x) + 0.5 + across.base;
        if (!(start > -8192 && start + batch.count < 8191))
            return false;
        double whole = std::floor(start), rest = start - whole;
        double steps = static_cast<double>(across.base) * 2048;
        if (!(rest > 1 / 64.0 && rest < 63 / 64.0) && (across.repeated || steps != std::floor(steps)))
            return false;
        first = static_cast<int>(whole) - (m_down && !rest);
        return true;
    }

private:
    float m_most;
    int m_size;
    uint32_t m_down;
};

// COUNT pixels of ROW from FIRST on, beside the picture what TILING says: in
// the picture, or in ROOM.
static const uint32_t* consecutive(const uint32_t* row, const Places& places, Tiling tiling, int64_t first, size_t count, uint32_t* room)
{
    const int size = places.size();
    if (first >= 0 && first + static_cast<int64_t>(count) <= size)
        return row + first;
    if (tiling == Tiling::Clamped) {
        const size_t before = std::clamp<int64_t>(-first, 0, count), until = std::clamp<int64_t>(size - first, before, count);
        std::fill(room, room + before, row[0]);
        memcpy(room + before, row + (first + static_cast<int64_t>(before)), (until - before) * sizeof(uint32_t));
        std::fill(room + until, room + count, row[size - 1]);
        return room;
    }
    if (tiling == Tiling::Mirrored) {
        for (size_t i = 0; i < count; ++i)
            room[i] = row[places.tiled(first + i, tiling)];
        return room;
    }
    const int start = places.tiled(first, tiling);
    if (start + static_cast<int64_t>(count) <= size)
        return row + start;
    size_t done = size - start;
    memcpy(room, row + start, done * sizeof(uint32_t));
    while (done < count) {
        const size_t part = std::min<size_t>(size, count - done);
        memcpy(room + done, row, part * sizeof(uint32_t));
        done += part;
    }
    return room;
}

static const uint32_t* rowAt(const GatherCtx& picture, int row)
{
    return static_cast<const uint32_t*>(picture.pixels) + static_cast<ptrdiff_t>(row) * picture.stride;
}

static void gather8888(Batch& batch, Program& stage)
{
    const auto& picture = contextOf<GatherCtx>(stage);
    const Places columns(picture.width, picture.roundDownAtInteger), rows(picture.height, picture.roundDownAtInteger);
    const size_t count = batch.count;
    uint32_t* target = batch.pixelTarget();
    const uint32_t* row = batch.down.isConstant() ? rowAt(picture, rows.of(batch.down.base)) : nullptr;
    int first;
    if (row && columns.areConsecutive(batch, first) && (!batch.across.repeated || batch.across.repeated->scale == picture.width)) {
        batch.source = { consecutive(row, columns, batch.across.repeated ? Tiling::Repeated : Tiling::Clamped, first, count, target) };
        return;
    }
    int32_t acrosses[Batch::room], downs[Batch::room];
    mlxweb_pixels_places(acrosses, batch.computeAcross(), count, columns.most(), picture.roundDownAtInteger);
    if (row) {
        for (size_t i = 0; i < count; ++i)
            target[i] = row[acrosses[i]];
    } else {
        mlxweb_pixels_places(downs, batch.computeDown(), count, rows.most(), picture.roundDownAtInteger);
        for (size_t i = 0; i < count; ++i)
            target[i] = rowAt(picture, downs[i])[acrosses[i]];
    }
    batch.source = { target };
}

static bool isStoredAsItIs(Program);
static bool isPaintedOver(Program);
static Program lastOf(Program);

// A row of a picture that is upright, scaled down to half at most, up or
// not at all: the two rows that it lies between are mixed first, column by
// column, then the columns. The places go in steps of 2^-32: a pixel's
// colour goes over into the next one's, so that it does not matter whether
// the floats have rounded to this side of a whole number or that one. False
// for the coordinates this is not for.
static bool bilinearRow(Batch& batch, Program& stage, const GatherCtx& picture, Tiling tilingX, Tiling tilingY)
{
    static constexpr double farthest = 1 << 30;
    static constexpr size_t mostColumns = 2 * Batch::maximum + 2;
    if (!batch.across.isLine || batch.across.repeated || !batch.down.isConstant() || picture.roundDownAtInteger)
        return false;
    const double step = batch.across.step, y = static_cast<double>(batch.down.base) + 0.5;
    const double start = (static_cast<double>(batch.x) + 0.5) * step + batch.across.base + 0.5;
    if (!(step >= 0 && step <= 2 && start > -farthest && start < farthest && y > -farthest && y < farthest))
        return false;
    const Places places(picture.width, false), rows(picture.height, false);
    // (Half of a weight's last bit more: they are rounded.)
    const int64_t from = static_cast<int64_t>(start * 0x1p32) + (1 << 16), down = std::llrint(y * one);
    const uint64_t place = from & 0xFFFFFFFF, steps = static_cast<uint64_t>(step * 0x1p32);
    const size_t columns = static_cast<size_t>((place + steps * (batch.count - 1)) >> 32) + 2;
    uint32_t beside[2][mostColumns];
    auto pixelsOf = [&](int64_t row, uint32_t* room) {
        return consecutive(rowAt(picture, rows.tiled(row, tilingY)), places, tilingX, (from >> 32) - 1, columns, room);
    };
    const uint32_t* top = pixelsOf((down >> 15) - 1, beside[0]);
    const uint32_t* bottom = pixelsOf(down >> 15, beside[1]);
    const uint64_t bits = mlxweb_pixels_look(top, bottom, columns);
    // (Where a layer has nothing, as most of what lies over a page has, what
    // is below stays.)
    if (!(bits >> 32) && isPaintedOver(stage)) {
        stage = lastOf(stage);
        return true;
    }
    uint64_t mixed[mostColumns + MLXWEB_PIXELS_ROOM];
    mlxweb_pixels_mix_rows(mixed, top, bottom, columns, down & (one - 1));
    // Opaque pixels, whose channels nothing works with before they are
    // stored, are rounded to bytes at once.
    const bool opaque = (bits >> 24 & 0xFF) == 0xFF, asBytes = opaque && isStoredAsItIs(stage);
    uint32_t* pixels = asBytes ? batch.pixelTarget() : nullptr;
    uint64_t* channels = asBytes ? nullptr : batch.channelTarget();
    void* target = asBytes ? static_cast<void*>(pixels) : channels;
    if (step == 1)
        mlxweb_pixels_mix_next(target, mixed, batch.count, place >> 17, asBytes);
    else
        mlxweb_pixels_mix_steps(target, mixed, batch.count, place, steps, asBytes);
    batch.source = { pixels, channels };
    batch.source.opaque = opaque;
    return true;
}

static void bilerpClamp8888(Batch& batch, Program& stage)
{
    const auto& picture = contextOf<GatherCtx>(stage);
    if (bilinearRow(batch, stage, picture, Tiling::Clamped, Tiling::Clamped))
        return;
    const float most[] = { Places(picture.width, false).most(), Places(picture.height, false).most() };
    uint64_t* target = batch.channelTarget();
    // (A coordinate beyond the floats' range is no number, and neither is
    // the colour there: the floats' to paint. The pixel before at a whole
    // number is for nearest pixels, Skia asks for it with no others.)
    if (picture.roundDownAtInteger || !mlxweb_pixels_mix_at(target, batch.computeAcross(), batch.computeDown(), batch.count, static_cast<const uint32_t*>(picture.pixels), picture.stride, most)) {
        batch.unsupported = true;
        return;
    }
    batch.source = { nullptr, target };
}

// A picture that goes on beside its pixels, bilinear: two dozen stages of
// Skia's, four times coordinates, tiling, pixels and their share of the sum.
struct TiledPicture {
    const GatherCtx* picture;
    Tiling across;
    Tiling down;
    bool exchanged;
};

static void bilinearTiled(Batch& batch, Program& stage)
{
    const auto& tiled = contextOf<TiledPicture>(stage);
    if (!bilinearRow(batch, stage, *tiled.picture, tiled.across, tiled.down)) {
        batch.unsupported = true;
        return;
    }
    batch.source.exchanged = tiled.exchanged;
    batch.destination = batch.source;
}

// Gradients: the colour at T, FACTOR * T + BIAS a channel.

struct Stops {
    const float* factors[4];
    const float* biases[4];
};

// The colours at COUNT of the coordinates TS, which lie between LOW and HIGH,
// behind stop STOP. False if they are out of 0 to 1 by more than the floats
// round (a wide gamut's): the floats keep such a one up to clamp_01.
static bool paintStop(uint64_t* target, const float* ts, size_t count, const Stops& stops, size_t stop, float low, float high)
{
    float numbers[8];
    for (int i = 0; i < 4; ++i) {
        const float factor = stops.factors[i][stop], bias = stops.biases[i][stop];
        // (Between two stops that are close together the factor is large, and
        // so is what the floats round.)
        const float slack = (8 / 32768.0f) + std::abs(factor) * 0x1p-22f;
        for (float t : { low, high }) {
            const float value = t * factor + bias;
            if (!(value > -slack && value < 1 + slack)) [[unlikely]]
                return false;
        }
        numbers[i] = factor * one;
        numbers[i + 4] = bias * one - one;
    }
    mlxweb_pixels_gradient(target, ts, count, numbers);
    return true;
}

// Before the first stop, and behind the last one.
static constexpr float farthest = FLT_MAX;

static bool isFlat(const Stops& stops, size_t stop)
{
    return !stops.factors[0][stop] && !stops.factors[1][stop] && !stops.factors[2][stop] && !stops.factors[3][stop];
}

// The colours at BATCH's x coordinates. STOPAT gives the stop before one of
// them and the coordinates that it reaches from and to (not that one).
template<typename StopAt> static void paintGradient(Batch& batch, const Stops& stops, StopAt stopAt)
{
    // (Across the gradient's direction there is one colour a row.)
    const bool constant = batch.across.isConstant();
    float number[1 + MLXWEB_PIXELS_ROOM] = { batch.across.base };
    const float* ts = constant ? number : batch.computeAcross();
    const size_t count = constant ? 1 : batch.count;
    const bool ascends = constant || batch.across.ascends;
    uint64_t* target = batch.channelTarget();
    for (size_t done = 0; done < count;) {
        float low, high;
        const size_t stop = stopAt(ts[done], low, high);
        const size_t rest = count - done;
        size_t part = 0;
        if (ascends && ts[done] >= low && ts[count - 1] < high)
            part = rest;
        else
            part = mlxweb_pixels_within(ts + done, rest, low, high);
        // (A coordinate that is no number is within nothing.)
        if (!part) [[unlikely]] {
            batch.unsupported = true;
            return;
        }
        if (isFlat(stops, stop))
            low = high = 0;
        else if (ascends) {
            low = ts[done];
            high = ts[done + part - 1];
        } else if (batch.across.isUnit) {
            low = std::max(low, 0.0f);
            high = std::min(high, 1.0f);
        } else if (low == -farthest || high == farthest) {
            const auto [least, most] = std::minmax_element(ts + done, ts + done + part);
            low = *least;
            high = *most;
        }
        if (!paintStop(target + done, ts + done, part, stops, stop, low, high)) {
            batch.unsupported = true;
            return;
        }
        done += part;
    }
    batch.source = { nullptr, constant ? nullptr : target, constant ? target[0] : 0 };
}

static void gradient(Batch& batch, Program& stage)
{
    const auto& context = contextOf<GradientCtx>(stage);
    size_t stop = 0;
    paintGradient(batch, { { context.factors[0], context.factors[1], context.factors[2], context.factors[3] }, { context.biases[0], context.biases[1], context.biases[2], context.biases[3] } }, [&](float t, float& low, float& high) {
        // (The stops ascend; the next pixel's is close to the last one's.)
        while (stop + 1 < context.stopCount && t >= context.ts[stop + 1])
            ++stop;
        while (stop && !(t >= context.ts[stop]))
            --stop;
        low = stop ? context.ts[stop] : -farthest;
        high = stop + 1 < context.stopCount ? context.ts[stop + 1] : farthest;
        return stop;
    });
}

// The least number that makes STOP or more of LAST: Skia's stop is the whole
// part of that product.
static float beginOf(size_t stop, float last)
{
    float t = stop / last;
    while (t * last >= stop)
        t = std::bit_cast<float>(std::bit_cast<uint32_t>(t) - 1);
    while (t * last < stop)
        t = std::bit_cast<float>(std::bit_cast<uint32_t>(t) + 1);
    return t;
}

static void evenlySpacedGradient(Batch& batch, Program& stage)
{
    const auto& context = contextOf<GradientCtx>(stage);
    const size_t last = context.stopCount - 1;
    paintGradient(batch, { { context.factors[0], context.factors[1], context.factors[2], context.factors[3] }, { context.biases[0], context.biases[1], context.biases[2], context.biases[3] } }, [&](float t, float& low, float& high) -> size_t {
        // (Within 0 to 1 they are, or none.)
        if (!(t >= 0 && t <= 1)) {
            low = high = 0;
            return 0;
        }
        const size_t stop = std::min(static_cast<size_t>(t * last), last);
        low = stop ? beginOf(stop, last) : 0;
        high = stop < last ? beginOf(stop + 1, last) : 1.5f;
        return stop;
    });
}

static void evenlySpaced2StopGradient(Batch& batch, Program& stage)
{
    const auto& context = contextOf<EvenlySpaced2StopGradientCtx>(stage);
    paintGradient(batch, { { &context.factor[0], &context.factor[1], &context.factor[2], &context.factor[3] }, { &context.bias[0], &context.bias[1], &context.bias[2], &context.bias[3] } }, [](float, float& low, float& high) -> size_t {
        low = -farthest;
        high = farthest;
        return 0;
    });
}

// Colours.

static void setConstant(Batch& batch, uint32_t red, uint32_t green, uint32_t blue, uint32_t alpha)
{
    batch.source = { nullptr, nullptr, red | static_cast<uint64_t>(green) << 16 | static_cast<uint64_t>(blue) << 32 | static_cast<uint64_t>(alpha) << alphaShift };
    batch.source.opaque = alpha == one;
}

static void blackColor(Batch& batch, Program&) { setConstant(batch, 0, 0, 0, one); }
static void whiteColor(Batch& batch, Program&) { setConstant(batch, one, one, one, one); }

// (One out of 0 to 1 has a stage of its own, the floats' alone.)
static void uniformColor(Batch& batch, Program& stage)
{
    const auto& color = contextOf<UniformColorCtx>(stage);
    setConstant(batch, fixed(color.r), fixed(color.g), fixed(color.b), fixed(color.a));
}

static void swapRb(Batch& batch, Program&) { batch.source.exchanged = !batch.source.exchanged; }
static void swapRbDst(Batch& batch, Program&) { batch.destination.exchanged = !batch.destination.exchanged; }
static void moveSrcDst(Batch& batch, Program&) { batch.destination = batch.source; }
static void moveDstSrc(Batch& batch, Program&) { batch.source = batch.destination; }
static void swapSrcDst(Batch& batch, Program&) { std::swap(batch.source, batch.destination); }
static void load8888(Batch& batch, Program& stage) { batch.source = { rowOf<const uint32_t>(stage, batch) }; }
static void load8888Dst(Batch& batch, Program& stage) { batch.destination = { rowOf<const uint32_t>(stage, batch) }; }

// CHANNELS, made of the source: the next one.
static void setSource(Batch& batch, const uint64_t* channels, bool mayExceed = false)
{
    const bool exchanged = batch.source.exchanged;
    batch.source = { nullptr, channels, 0, exchanged, false, mayExceed };
}

static void clamp01(Batch& batch, Program&)
{
    if (!batch.source.mayExceed || !batch.source.channels)
        return;
    uint64_t* target = batch.channelTarget();
    if (target != batch.source.channels)
        memcpy(target, batch.source.channels, batch.count * sizeof(uint64_t));
    mlxweb_pixels_at_most_one(target, batch.count);
    setSource(batch, target);
}

static void premul(Batch& batch, Program&)
{
    if (batch.source.opaque || !batch.isInRange(batch.source))
        return;
    uint64_t* target = batch.channelTarget();
    mlxweb_pixels_premultiply(target, batch.channelsOf(batch.source, batch.source.exchanged, target), batch.count);
    setSource(batch, target);
}

// Coverage: the source times a factor a pixel, or between the destination
// and the source by it.

static void scale(Batch& batch, const uint16_t* factors)
{
    if (!batch.isInRange(batch.source))
        return;
    uint64_t* target = batch.channelTarget();
    mlxweb_pixels_scale(target, batch.channelsOf(batch.source, batch.source.exchanged, target), factors, batch.count);
    setSource(batch, target);
}

static void lerp(Batch& batch, const uint16_t* factors)
{
    if (!batch.isInRange(batch.source) || !batch.isInRange(batch.destination))
        return;
    uint64_t* target = batch.channelTarget();
    const uint64_t* below = batch.channelsOf(batch.destination, batch.source.exchanged, batch.between[0]);
    mlxweb_pixels_mix(target, below, batch.channelsOf(batch.source, batch.source.exchanged, target), factors, batch.count);
    setSource(batch, target);
}

static void scale1Float(Batch& batch, Program& stage)
{
    const uint32_t factor = fixed(contextOf<float>(stage));
    if (factor != one)
        scale(batch, batch.setFactors(factor, batch.factors));
}
static void lerp1Float(Batch& batch, Program& stage)
{
    const uint32_t factor = fixed(contextOf<float>(stage));
    if (factor != one)
        lerp(batch, batch.setFactors(factor, batch.factors));
}

static const uint16_t* maskOf(Batch& batch, Program stage)
{
    mlxweb_pixels_byte_factors(batch.factors, rowOf<const uint8_t>(stage, batch), batch.count);
    return batch.factors;
}
static void scaleU8(Batch& batch, Program& stage) { scale(batch, maskOf(batch, stage)); }
static void lerpU8(Batch& batch, Program& stage) { lerp(batch, maskOf(batch, stage)); }

// A clip's coverage, from the first of these stages to the others. (Skia's
// keep it in the pipeline's memory, which has room for few pixels.)
static void storeSrcA(Batch& batch, Program& stage)
{
    batch.alphasOf(batch.source, false, batch.clip);
    batch.clipped = stage->ctx;
}
static const uint16_t* clipOf(Batch& batch, Program stage)
{
    if (batch.clipped != stage->ctx)
        batch.unsupported = true;
    return batch.clip;
}
static void scaleNative(Batch& batch, Program& stage) { scale(batch, clipOf(batch, stage)); }
static void lerpNative(Batch& batch, Program& stage) { lerp(batch, clipOf(batch, stage)); }

// Blends.

// The two colours of one, red and blue in the source's order, and what a
// blend is made of. (Its last step alone writes the target: the source may
// be there.)
class Blend {
public:
    explicit Blend(Batch& batch)
        : m_batch(batch)
        , m_target(batch.channelTarget())
    {
        if (!batch.isInRange(batch.source) || !batch.isInRange(batch.destination))
            return;
        source = batch.channelsOf(batch.source, batch.source.exchanged, m_target);
        destination = batch.channelsOf(batch.destination, batch.source.exchanged, m_below);
    }

    explicit operator bool() const { return !!source; }

    // COLOR times the alpha of WHOSE, or what that lacks to 1.0.
    enum Whose { Source, SourceRest, Destination, DestinationRest };
    const uint64_t* times(uint64_t* target, const uint64_t* color, Whose whose)
    {
        mlxweb_pixels_alpha_factors(m_batch.factors, whose <= SourceRest ? source : destination, m_batch.count, whose & 1);
        mlxweb_pixels_scale(target, color, m_batch.factors, m_batch.count);
        return target;
    }
    const uint64_t* combined(uint64_t* target, const uint64_t* first, const uint64_t* second, uint32_t how)
    {
        mlxweb_pixels_combine(target, first, second, m_batch.count, how);
        return target;
    }
    const uint64_t* sum(uint64_t* target, const uint64_t* first, const uint64_t* second) { return combined(target, first, second, MLXWEB_PIXELS_SUM); }
    const uint64_t* product(uint64_t* target, const uint64_t* first, const uint64_t* second) { return combined(target, first, second, MLXWEB_PIXELS_PRODUCT); }
    const uint64_t* difference(uint64_t* target, const uint64_t* first, const uint64_t* second) { return combined(target, first, second, MLXWEB_PIXELS_DIFFERENCE); }

    // COLOR without its alpha.
    const uint64_t* withoutAlpha(uint64_t* target, const uint64_t* color)
    {
        for (size_t i = 0; i < m_batch.count; ++i)
            target[i] = color[i] & ~(0xFFFFull << alphaShift);
        return target;
    }

    uint64_t* first() { return m_batch.between[0]; }
    uint64_t* second() { return m_batch.between[1]; }
    uint64_t* target() { return m_target; }
    void finish(bool mayExceed = false) { setSource(m_batch, m_target, mayExceed); }

    const uint64_t* source { nullptr };
    const uint64_t* destination { nullptr };

private:
    Batch& m_batch;
    uint64_t* m_target;
    uint64_t m_below[Batch::room];
};

static void clear(Batch& batch, Program&)
{
    batch.source = { nullptr, nullptr, 0, batch.source.exchanged };
}

// The source times the destination's alpha, and the other three of these.
static void srcin(Batch& batch, Program&) { scale(batch, batch.alphasOf(batch.destination, false, batch.factors)); }
static void srcout(Batch& batch, Program&) { scale(batch, batch.alphasOf(batch.destination, true, batch.factors)); }

template<bool rest> static void destinationTimes(Batch& batch)
{
    const uint16_t* factors = batch.alphasOf(batch.source, rest, batch.factors);
    if (!batch.isInRange(batch.destination))
        return;
    uint64_t* target = batch.channelTarget();
    mlxweb_pixels_scale(target, batch.channelsOf(batch.destination, batch.source.exchanged, target), factors, batch.count);
    setSource(batch, target);
}
static void dstin(Batch& batch, Program&) { destinationTimes<false>(batch); }
static void dstout(Batch& batch, Program&) { destinationTimes<true>(batch); }

// One colour times an alpha and the other times another one.
template<Blend::Whose sourceTimes, Blend::Whose destinationTimes> static void both(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        const uint64_t* above = blend.times(blend.first(), blend.source, sourceTimes);
        blend.sum(blend.target(), above, blend.times(blend.second(), blend.destination, destinationTimes));
        blend.finish(true);
    }
}

static void dstover(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        blend.sum(blend.target(), blend.times(blend.first(), blend.source, Blend::DestinationRest), blend.destination);
        blend.finish(true);
    }
}

static void modulate(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        blend.product(blend.target(), blend.source, blend.destination);
        blend.finish();
    }
}

static void multiply(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        const uint64_t* above = blend.times(blend.first(), blend.source, Blend::DestinationRest);
        const uint64_t* rests = blend.sum(blend.first(), above, blend.times(blend.second(), blend.destination, Blend::SourceRest));
        blend.sum(blend.target(), rests, blend.product(blend.second(), blend.source, blend.destination));
        blend.finish(true);
    }
}

static void plus(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        blend.sum(blend.target(), blend.source, blend.destination);
        mlxweb_pixels_at_most_one(blend.target(), batch.count);
        blend.finish();
    }
}

static void screen(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        const uint64_t* rest = blend.difference(blend.first(), blend.destination, blend.product(blend.first(), blend.source, blend.destination));
        blend.sum(blend.target(), blend.source, rest);
        blend.finish(true);
    }
}

// The sum less one of the two products with the other's alpha, the greater
// or the lesser one; for `difference` twice that, but not of the alpha.
template<uint32_t how, bool twice> static void compared(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        const uint64_t* above = blend.times(blend.first(), blend.source, Blend::Destination);
        const uint64_t* less = blend.combined(blend.first(), above, blend.times(blend.second(), blend.destination, Blend::Source), how);
        const uint64_t* sum = blend.difference(blend.target(), blend.sum(blend.second(), blend.source, blend.destination), less);
        if (twice)
            blend.difference(blend.target(), sum, blend.withoutAlpha(blend.first(), less));
        blend.finish(true);
    }
}

static void exclusion(Batch& batch, Program&)
{
    if (Blend blend(batch); blend) {
        const uint64_t* less = blend.product(blend.first(), blend.source, blend.destination);
        const uint64_t* sum = blend.difference(blend.target(), blend.sum(blend.second(), blend.source, blend.destination), less);
        blend.difference(blend.target(), sum, blend.withoutAlpha(blend.first(), less));
        blend.finish(true);
    }
}

// The store, by itself and with the blend before it.

// SOURCE as PIXELS, whose red and blue are its own exchanged with EXCHANGED.
static void store(const BatchColor& source, bool exchanged, uint32_t* pixels, size_t count)
{
    if (source.pixels) {
        if (exchanged)
            mlxweb_pixels_exchange(pixels, source.pixels, count);
        else
            memmove(pixels, source.pixels, count * sizeof(uint32_t));
    } else if (source.channels)
        mlxweb_pixels_narrow(pixels, source.channels, count, exchanged);
    else {
        uint32_t pixel;
        mlxweb_pixels_narrow(&pixel, &source.constant, 1, exchanged);
        SkOpts::memset32(pixels, pixel, count);
    }
}

static void store8888(Batch& batch, Program& stage)
{
    store(batch.source, batch.source.exchanged, rowOf<uint32_t>(stage, batch), batch.count);
}

// SOURCE over PIXELS.
static void storeOver(Batch& batch, bool exchanged, uint32_t* pixels)
{
    // (What is above 1.0 is so after the sum too.)
    Program none { nullptr };
    clamp01(batch, none);
    const BatchColor& source = batch.source;
    if (source.opaque)
        store(source, exchanged, pixels, batch.count);
    else if (source.pixels)
        mlxweb_pixels_over_pixels(pixels, source.pixels, batch.count, exchanged);
    else
        mlxweb_pixels_over_colors(pixels, batch.channelsOf(source, source.exchanged, batch.between[0]), batch.count, exchanged);
}

static void srcoverRgba8888(Batch& batch, Program& stage)
{
    storeOver(batch, batch.source.exchanged, rowOf<uint32_t>(stage, batch));
}

static bool isStage(Program, SkRasterPipelineOp);
static bool isLast(Program);

static void srcover(Batch& batch, Program& stage)
{
    // Over the pixels that the pipeline ends with a store to, as most do:
    // one step.
    const bool exchanged = isStage(stage + 1, SkRasterPipelineOp::swap_rb);
    const Program target = stage + 1 + exchanged;
    if (isStage(target, SkRasterPipelineOp::store_8888) && isLast(target) && batch.destination.pixels == rowOf<const uint32_t>(target, batch) && batch.destination.exchanged == exchanged) {
        storeOver(batch, batch.source.exchanged != exchanged, rowOf<uint32_t>(target, batch));
        stage = target;
        return;
    }
    if (batch.source.opaque)
        return;
    if (Blend blend(batch); blend) {
        blend.sum(blend.target(), blend.source, blend.times(blend.first(), blend.destination, Blend::SourceRest));
        blend.finish(true);
    }
}

// A stage as a pipeline has it: Skia keeps a function for each, the port
// the address of one of these, all of Skia's among them.
struct Stage {
    SkRasterPipelineOp op;
    // The port's, or none.
    void (*run)(Batch&, Program&);
    // Skia's.
    SkOpts::StageFn floats;
};

static constexpr struct {
    SkRasterPipelineOp op;
    void (*run)(Batch&, Program&);
} ours[] = {
    { SkRasterPipelineOp::seed_shader, seedShader },
    { SkRasterPipelineOp::matrix_translate, matrixTranslate },
    { SkRasterPipelineOp::matrix_scale_translate, matrixScaleTranslate },
    { SkRasterPipelineOp::matrix_2x3, matrix2x3 },
    { SkRasterPipelineOp::matrix_perspective, matrixPerspective },
    { SkRasterPipelineOp::clamp_x_1, unitX<MLXWEB_PIXELS_CLAMPED> },
    { SkRasterPipelineOp::repeat_x_1, unitX<MLXWEB_PIXELS_REPEATED> },
    { SkRasterPipelineOp::mirror_x_1, unitX<MLXWEB_PIXELS_MIRRORED> },
    { SkRasterPipelineOp::repeat_x, repeatX },
    { SkRasterPipelineOp::repeat_y, repeatY },
    { SkRasterPipelineOp::mirror_x, mirrorX },
    { SkRasterPipelineOp::mirror_y, mirrorY },
    { SkRasterPipelineOp::xy_to_radius, xyToRadius },
    { SkRasterPipelineOp::xy_to_unit_angle, xyToUnitAngle },
    { SkRasterPipelineOp::gather_8888, gather8888 },
    { SkRasterPipelineOp::bilerp_clamp_8888, bilerpClamp8888 },
    { SkRasterPipelineOp::bilerp_clamp_8888_force_highp, bilerpClamp8888 },
    { SkRasterPipelineOp::gradient, gradient },
    { SkRasterPipelineOp::evenly_spaced_gradient, evenlySpacedGradient },
    { SkRasterPipelineOp::evenly_spaced_2_stop_gradient, evenlySpaced2StopGradient },
    { SkRasterPipelineOp::black_color, blackColor },
    { SkRasterPipelineOp::white_color, whiteColor },
    { SkRasterPipelineOp::uniform_color, uniformColor },
    { SkRasterPipelineOp::swap_rb, swapRb },
    { SkRasterPipelineOp::swap_rb_dst, swapRbDst },
    { SkRasterPipelineOp::move_src_dst, moveSrcDst },
    { SkRasterPipelineOp::move_dst_src, moveDstSrc },
    { SkRasterPipelineOp::swap_src_dst, swapSrcDst },
    { SkRasterPipelineOp::load_8888, load8888 },
    { SkRasterPipelineOp::load_8888_dst, load8888Dst },
    { SkRasterPipelineOp::clamp_01, clamp01 },
    { SkRasterPipelineOp::premul, premul },
    { SkRasterPipelineOp::scale_1_float, scale1Float },
    { SkRasterPipelineOp::lerp_1_float, lerp1Float },
    { SkRasterPipelineOp::scale_u8, scaleU8 },
    { SkRasterPipelineOp::lerp_u8, lerpU8 },
    { SkRasterPipelineOp::store_src_a, storeSrcA },
    { SkRasterPipelineOp::scale_native, scaleNative },
    { SkRasterPipelineOp::lerp_native, lerpNative },
    { SkRasterPipelineOp::clear, clear },
    { SkRasterPipelineOp::srcin, srcin },
    { SkRasterPipelineOp::srcout, srcout },
    { SkRasterPipelineOp::dstin, dstin },
    { SkRasterPipelineOp::dstout, dstout },
    { SkRasterPipelineOp::srcover, srcover },
    { SkRasterPipelineOp::dstover, dstover },
    { SkRasterPipelineOp::srcatop, both<Blend::Destination, Blend::SourceRest> },
    { SkRasterPipelineOp::dstatop, both<Blend::DestinationRest, Blend::Source> },
    { SkRasterPipelineOp::xor_, both<Blend::DestinationRest, Blend::SourceRest> },
    { SkRasterPipelineOp::modulate, modulate },
    { SkRasterPipelineOp::multiply, multiply },
    { SkRasterPipelineOp::plus_, plus },
    { SkRasterPipelineOp::screen, screen },
    { SkRasterPipelineOp::darken, compared<MLXWEB_PIXELS_MOST, false> },
    { SkRasterPipelineOp::lighten, compared<MLXWEB_PIXELS_LEAST, false> },
    { SkRasterPipelineOp::difference, compared<MLXWEB_PIXELS_LEAST, true> },
    { SkRasterPipelineOp::exclusion, exclusion },
    { SkRasterPipelineOp::srcover_rgba_8888, srcoverRgba8888 },
    { SkRasterPipelineOp::store_8888, store8888 },
};

static Stage stages[kNumRasterPipelineHighpOps];
// (just_return.)
static constexpr Stage endStage { SkRasterPipelineOp::seed_shader, nullptr, nullptr };
static constexpr Stage tiledStage { SkRasterPipelineOp::bilinear_setup, bilinearTiled, nullptr };

static const Stage& stageOf(Program stage) { return *reinterpret_cast<const Stage*>(stage->fn); }
static SkOpts::StageFn functionOf(const Stage& stage) { return reinterpret_cast<SkOpts::StageFn>(const_cast<Stage*>(&stage)); }
static bool isStage(Program stage, SkRasterPipelineOp op) { return stageOf(stage).op == op && &stageOf(stage) != &endStage; }
static bool isLast(Program stage) { return &stageOf(stage + 1) == &endStage; }

// Whether the stages after STAGE do no more with an opaque pixel than put
// it where it goes.
static bool isStoredAsItIs(Program stage)
{
    while (!isLast(stage)) {
        switch (stageOf(++stage).op) {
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
    while (!isLast(stage)) {
        switch (stageOf(++stage).op) {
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

// Whether each row that PROGRAM stores is the one before again: nothing in
// it asks for y (a gradient from left to right, one colour).
static bool areRowsAlike(Program program)
{
    for (Program stage = program;; ++stage) {
        switch (stageOf(stage).op) {
        case SkRasterPipelineOp::seed_shader:
        case SkRasterPipelineOp::matrix_translate:
        case SkRasterPipelineOp::matrix_scale_translate:
        case SkRasterPipelineOp::clamp_x_1:
        case SkRasterPipelineOp::repeat_x_1:
        case SkRasterPipelineOp::mirror_x_1:
        case SkRasterPipelineOp::gradient:
        case SkRasterPipelineOp::evenly_spaced_gradient:
        case SkRasterPipelineOp::evenly_spaced_2_stop_gradient:
        case SkRasterPipelineOp::black_color:
        case SkRasterPipelineOp::white_color:
        case SkRasterPipelineOp::uniform_color:
        case SkRasterPipelineOp::swap_rb:
        case SkRasterPipelineOp::clamp_01:
        case SkRasterPipelineOp::premul:
        case SkRasterPipelineOp::scale_1_float:
            break;
        case SkRasterPipelineOp::matrix_2x3:
            if ((&contextOf<float>(stage))[1])
                return false;
            break;
        case SkRasterPipelineOp::store_8888:
            return isLast(stage);
        default:
            return false;
        }
        if (isLast(stage))
            return false;
    }
}

// A pipeline in the port's stages: as Skia has built it, or a copy with some
// of its stages put together.
class Translation {
public:
    explicit Translation(Program program)
    {
        size_t length = 0;
        bool isOurs = true;
        for (; &stageOf(program + length) != &endStage; ++length)
            isOurs &= !!stageOf(program + length).run;
        m_length = length;
        if (!length)
            return;
        if (isOurs) {
            m_program = program;
            return;
        }
        size_t copied = 0;
        for (Program stage = program; stage < program + length; ++stage) {
            if (copied + 1 >= std::size(m_copy))
                return;
            if (stageOf(stage).run) {
                m_copy[copied++] = *stage;
                continue;
            }
            if (!isStage(stage, SkRasterPipelineOp::bilinear_setup) || m_tiledCount == std::size(m_tiled) || !setTiled(stage, m_tiled[m_tiledCount]))
                return;
            m_copy[copied++] = { functionOf(tiledStage), &m_tiled[m_tiledCount++] };
        }
        m_copy[copied] = { functionOf(endStage), nullptr };
        m_program = m_copy;
    }

    // None: it has a stage that is Skia's alone.
    Program program() const { return m_program; }
    // Skia's, how many stages.
    size_t length() const { return m_length; }

private:
    // The stages from STAGE on, if they are SkImageShader's bilinear ones,
    // which it leaves at the last of them.
    static bool setTiled(Program& stage, TiledPicture& tiled)
    {
        static constexpr SkRasterPipelineOp places[][2] = {
            { SkRasterPipelineOp::bilinear_nx, SkRasterPipelineOp::bilinear_ny },
            { SkRasterPipelineOp::bilinear_px, SkRasterPipelineOp::bilinear_ny },
            { SkRasterPipelineOp::bilinear_nx, SkRasterPipelineOp::bilinear_py },
            { SkRasterPipelineOp::bilinear_px, SkRasterPipelineOp::bilinear_py },
        };
        // (Each fourth is as the first one is.)
        Program next = stage + 1;
        size_t length = 0;
        for (const auto& place : places) {
            const Program first = next;
            if (!isStage(next, place[0]) || !isStage(next + 1, place[1]))
                return false;
            next += 2;
            const TileCtx* across = nullptr;
            const TileCtx* down = nullptr;
            tiled.across = tiled.down = Tiling::Clamped;
            if (isStage(next, SkRasterPipelineOp::repeat_x) || isStage(next, SkRasterPipelineOp::mirror_x)) {
                tiled.across = isStage(next, SkRasterPipelineOp::repeat_x) ? Tiling::Repeated : Tiling::Mirrored;
                across = &contextOf<TileCtx>(next++);
            }
            if (isStage(next, SkRasterPipelineOp::repeat_y) || isStage(next, SkRasterPipelineOp::mirror_y)) {
                tiled.down = isStage(next, SkRasterPipelineOp::repeat_y) ? Tiling::Repeated : Tiling::Mirrored;
                down = &contextOf<TileCtx>(next++);
            }
            if (!isStage(next, SkRasterPipelineOp::gather_8888))
                return false;
            tiled.picture = &contextOf<GatherCtx>(next++);
            if ((across && across->scale != tiled.picture->width) || (down && down->scale != tiled.picture->height))
                return false;
            tiled.exchanged = isStage(next, SkRasterPipelineOp::swap_rb);
            next += tiled.exchanged;
            if (!isStage(next++, SkRasterPipelineOp::accumulate) || (length && next - first != static_cast<ptrdiff_t>(length)))
                return false;
            length = next - first;
        }
        if (!isStage(next, SkRasterPipelineOp::move_dst_src))
            return false;
        stage = next;
        return true;
    }

    Program m_program { nullptr };
    size_t m_length;
    SkRasterPipelineStage m_copy[40];
    TiledPicture m_tiled[2];
    size_t m_tiledCount { 0 };
};

static decltype(SkOpts::start_pipeline_highp) s_startFloats;
static SkOpts::StageFn s_endFloats;
static thread_local uint64_t s_pixelsInFloats;

// PROGRAM, LENGTH stages as Skia has built it, in its floats.
static void runInFloats(size_t left, size_t top, size_t right, size_t bottom, Program program, size_t length, SkSpan<MemoryCtxPatch> patches, uint8_t* tail)
{
    if (left >= right || top >= bottom)
        return;
    s_pixelsInFloats += (right - left) * (bottom - top);
    SkRasterPipelineStage few[48];
    std::unique_ptr<SkRasterPipelineStage[]> many;
    SkRasterPipelineStage* copy = few;
    if (length >= std::size(few)) {
        many.reset(new SkRasterPipelineStage[length + 1]);
        copy = many.get();
    }
    for (size_t i = 0; i < length; ++i)
        copy[i] = { stageOf(program + i).floats, program[i].ctx };
    copy[length] = { s_endFloats, nullptr };
    s_startFloats(left, top, right, bottom, copy, patches, tail);
}

// What a pipeline paints.
struct Area {
    size_t left;
    size_t top;
    size_t right;
    size_t bottom;
    Program program;
    bool areRowsAlike;
};

struct Place {
    size_t x;
    size_t y;
};

// Paints the rows from TOP to BOTTOM of AREA. The answer is where the floats
// have to go on, in the row BOTTOM when they do not.
static Place paintRows(const Area& area, size_t top, size_t bottom)
{
    for (size_t y = top; y < bottom; ++y) {
        for (size_t x = area.left; x < area.right; x += Batch::maximum) {
            Batch batch;
            batch.x = x;
            batch.y = y;
            batch.count = std::min(Batch::maximum, area.right - x);
            for (Program stage = area.program;; ++stage) {
                stageOf(stage).run(batch, stage);
                if (batch.unsupported)
                    return { x, y };
                if (isLast(stage))
                    break;
            }
        }
        if (area.areRowsAlike) {
            const Program store = lastOf(area.program);
            const uint32_t* row = rowOf<const uint32_t>(store, area.left, y);
            while (++y < bottom)
                memcpy(rowOf<uint32_t>(store, area.left, y), row, (area.right - area.left) * sizeof(uint32_t));
        }
    }
    return { area.left, bottom };
}

static MlxSkiaWorkSharer s_shareWork;

// The rows in parts of about so many pixels, a tenth of a millisecond's to
// half a one's, when there are several of them: less is done sooner than
// another processor wakes up.
static constexpr size_t pixelsOfPart = 96 * 1024;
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
    const Translation translation(program);
    if (!translation.program() || gForceHighPrecisionRasterPipeline) {
        runInFloats(left, top, right, bottom, program, translation.length(), patches, tail);
        return;
    }
    const Area area { left, top, right, bottom, translation.program(), bottom - top > 1 && areRowsAlike(translation.program()) };
    Parts parts { area, 1 };
    if (s_shareWork)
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
        runInFloats(x, y, right, y + 1, program, translation.length(), patches, tail);
        runInFloats(left, y + 1, right, end, program, translation.length(), patches, tail);
    }
}

} // namespace

void installMlxSkiaPipeline()
{
    // (In place of Skia's floats, which start() finds in the table.)
    if (s_startFloats)
        return;
    s_startFloats = SkOpts::start_pipeline_highp;
    s_endFloats = SkOpts::just_return_highp;
    for (int op = 0; op < kNumRasterPipelineHighpOps; ++op) {
        stages[op] = { static_cast<SkRasterPipelineOp>(op), nullptr, SkOpts::ops_highp[op] };
        SkOpts::ops_highp[op] = functionOf(stages[op]);
    }
    for (const auto& [op, run] : ours) {
        stages[static_cast<int>(op)].run = run;
        if (static_cast<int>(op) < kNumRasterPipelineLowpOps)
            SkOpts::ops_lowp[static_cast<int>(op)] = functionOf(stages[static_cast<int>(op)]);
    }
    SkOpts::just_return_lowp = SkOpts::just_return_highp = functionOf(endStage);
    SkOpts::start_pipeline_lowp = SkOpts::start_pipeline_highp = startPipeline;
}

void setMlxSkiaWorkSharer(MlxSkiaWorkSharer shareWork) { s_shareWork = shareWork; }

uint64_t mlxSkiaPixelsInFloats() { return s_pixelsInFloats; }

} // namespace WebCore

#endif // USE(SKIA)

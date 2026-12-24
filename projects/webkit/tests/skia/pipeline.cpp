// The port's integer stages of Skia's raster pipeline (port/platform/
// graphics/mlx/SkiaPipelineMlx.cpp) against Skia's floats
// (gForceHighPrecisionRasterPipeline): pipelines of every stage the port
// has, as Skia's blitter puts them together, and pictures drawn through a
// canvas. A channel may be 1 of 255 beside the floats', not more.
#include "config.h"
#include "MlxSkiaPipeline.h"
#include "MlxSkiaRoutines.h"
#include "test.h"

#include "include/core/SkBitmap.h"
#include "include/core/SkCanvas.h"
#include "include/core/SkColorFilter.h"
#include "include/core/SkImage.h"
#include "include/core/SkPaint.h"
#include "include/core/SkRRect.h"
#include "include/core/SkShader.h"
#include "include/core/SkSurface.h"
#include "include/effects/SkGradient.h"
#include "src/core/SkArenaAlloc.h"
#include "src/core/SkOpts.h"
#include "src/core/SkRasterPipeline.h"
#include "src/core/SkRasterPipelineOpContexts.h"
#include "src/core/SkRasterPipelineOpList.h"
#include <algorithm>
#include <bit>
#include <cmath>
#include <functional>
#include <string.h>
#include <vector>

extern bool gForceHighPrecisionRasterPipeline;

// The C library's, then the port's in place of them.
static float (*const libraryLeast)(float, float) = fminf;
static float (*const libraryGreatest)(float, float) = fmaxf;
#include "MlxSkiaFloats.h"

using namespace SkRasterPipelineContexts;
using Op = SkRasterPipelineOp;

// How the pipelines ran: the port has both of Skia's ways to start one, and
// goes on to Skia's floats from there, which is counted while they are not
// asked for.
static long runs, inFloats;
static decltype(SkOpts::start_pipeline_lowp) ports;
static decltype(SkOpts::start_pipeline_highp) floats;
static void countRuns(size_t x, size_t y, size_t right, size_t bottom, SkRasterPipelineStage* program, SkSpan<MemoryCtxPatch> patches, uint8_t* tail)
{
    runs += !gForceHighPrecisionRasterPipeline;
    ports(x, y, right, bottom, program, patches, tail);
}
static void countFloats(size_t x, size_t y, size_t right, size_t bottom, SkRasterPipelineStage* program, SkSpan<MemoryCtxPatch> patches, uint8_t* tail)
{
    inFloats += !gForceHighPrecisionRasterPipeline;
    floats(x, y, right, bottom, program, patches, tail);
}

void watchFloats()
{
    floats = SkOpts::start_pipeline_highp;
    SkOpts::start_pipeline_highp = countFloats;
}

struct Comparison {
    long pixels { 0 };
    long different { 0 };
    int most { 0 };

    void add(const uint32_t* floats, const uint32_t* integers, size_t count)
    {
        pixels += count;
        for (size_t i = 0; i < count; ++i) {
            if (floats[i] == integers[i])
                continue;
            ++different;
            for (int shift = 0; shift < 32; shift += 8)
                most = std::max(most, std::abs(static_cast<int>(floats[i] >> shift & 0xFF) - static_cast<int>(integers[i] >> shift & 0xFF)));
        }
    }
    void report(const char* what)
    {
        printf("%s: %ld of %ld pixels beside the floats', by %d at most; %ld runs, %ld on in floats\n", what, different, pixels, most, runs, inFloats);
        if (most > 1)
            fail();
        runs = inFloats = 0;
    }
};

static float unit() { return (random32() >> 8) / 16777216.0f; }
static bool chance(int percent) { return static_cast<int>(random32() % 100) < percent; }

// A premultiplied pixel, often transparent or opaque.
static uint32_t premultiplied()
{
    uint32_t pixel = random32(), kind = random32() % 8;
    uint32_t alpha = !kind ? 0 : kind < 4 ? 255 : random32() & 0xFF, result = alpha << 24;
    for (int shift = 0; shift < 24; shift += 8)
        result |= ((pixel >> shift & 0xFF) * alpha + 127) / 255 << shift;
    return result;
}

static constexpr int width = 150, height = 5, stride = width + 9;
static constexpr int pictureWidth = 61, pictureHeight = 23, pictureStride = 64;

// The memory of a pipeline: a picture's pixels and a target's, a mask's
// coverage, all of them new for each.
struct Memory {
    uint32_t picture[pictureStride * pictureHeight];
    uint32_t loaded[stride * height];
    uint32_t before[stride * height];
    uint32_t target[stride * height];
    uint8_t mask[stride * height];
    float alphas[kMaxStride];

    // An OPAQUE one has now and then a pixel that is not.
    explicit Memory(bool anyBytes, bool opaque = false)
    {
        for (uint32_t& pixel : picture)
            pixel = anyBytes ? random32() : premultiplied();
        if (opaque) {
            const uint32_t seldom = 1 + random32() % 5000;
            for (uint32_t& pixel : picture)
                pixel = random32() % seldom ? 0xFF000000 | random32() : premultiplied();
        }
        for (uint32_t& pixel : loaded)
            pixel = anyBytes ? random32() : premultiplied();
        for (uint32_t& pixel : before)
            pixel = anyBytes ? random32() : premultiplied();
        for (uint8_t& coverage : mask)
            coverage = chance(40) ? (chance(50) ? 255 : 0) : random32();
    }
};

// A gradient's stops as Skia's shader sets them up: F * T + B between two.
static void addStop(GradientCtx& context, size_t stop, float t, const float factor[4], const float bias[4])
{
    context.ts[stop] = t;
    for (int i = 0; i < 4; ++i) {
        context.factors[i][stop] = factor[i];
        context.biases[i][stop] = bias[i];
    }
}

enum Source { Load, Gather, Bilinear, TwoStops, EvenStops, AnyStops, Uniform, TiledNearest, TiledBilinear, SourceCount };

// Some of the coordinates are to be beyond the floats' range.
static bool farAway;

// (With ASIDE none of them moved are at a whole number.)
static void appendCoordinates(SkRasterPipeline& pipeline, SkArenaAlloc& memory, float spreadX, float spreadY, bool aside = false)
{
    pipeline.append(Op::seed_shader);
    float* matrix = memory.makeArrayDefault<float>(6);
    int kind = random32() % 8;
    // (Places a little outside the picture too.)
    float x = (unit() * 1.4f - 0.2f) * spreadX, y = (unit() * 1.4f - 0.2f) * spreadY;
    if (kind < 5) {
        // Moved: by whole pixels, halves, a hair beside them, or anything;
        // by much, where the floats are coarse.
        x -= unit() * width, y -= unit() * height;
        if (kind < 2)
            x = std::floor(x), y = std::floor(y);
        else if (kind == 2)
            x = std::floor(x) + 0.5f, y = std::floor(y) + (chance(50) ? 0.5f : 0.25f);
        else if (kind == 3)
            x = std::floor(x) + (chance(50) ? 0.5f : 0) + (unit() - 0.5f) * 1e-5f, y = std::floor(y) + (unit() - 0.5f) * 1e-5f;
        if (aside)
            x = std::floor(x) + 0.02f + unit() * 0.45f, y = std::floor(y) + 0.02f + unit() * 0.45f;
        matrix[0] = x, matrix[1] = y;
        pipeline.append(Op::matrix_translate, matrix);
    } else if (kind < 7) {
        matrix[0] = (unit() * 2 - (chance(20) ? 1 : 0)) * spreadX / width * 1.3f, matrix[1] = unit() * 2 * spreadY / height;
        matrix[2] = x, matrix[3] = y;
        if (chance(25))
            matrix[0] = spreadX / 64, matrix[2] = std::floor(x);
        pipeline.append(Op::matrix_scale_translate, matrix);
    } else if (chance(20)) {
        // Turned away: a plane in space.
        float* plane = memory.makeArrayDefault<float>(9);
        plane[0] = unit() * spreadX / width, plane[1] = unit() * 0.1f, plane[2] = x;
        plane[3] = unit() * 0.1f, plane[4] = unit() * spreadY / height, plane[5] = y;
        plane[6] = (unit() - 0.5f) / width, plane[7] = unit() / width, plane[8] = 1;
        pipeline.append(Op::matrix_perspective, plane);
    } else {
        float angle = unit() * 6.3f, scale = unit() * 2;
        matrix[0] = std::cos(angle) * scale * spreadX / width, matrix[1] = -std::sin(angle) * scale * spreadX / width, matrix[2] = x;
        matrix[3] = std::sin(angle) * scale * spreadY / width, matrix[4] = std::cos(angle) * scale * spreadY / width, matrix[5] = y;
        if (chance(30))
            matrix[0] = 0;
        pipeline.append(Op::matrix_2x3, matrix);
    }
    if (farAway && chance(50)) {
        float* far = memory.makeArrayDefault<float>(4);
        far[0] = far[1] = 1, far[2] = far[3] = 0;
        far[random32() % 2] = chance(50) ? 1e30f : chance(50) ? 3e38f : -3e38f;
        pipeline.append(Op::matrix_scale_translate, far);
    }
}

static void appendGradient(SkRasterPipeline& pipeline, SkArenaAlloc& memory, Source kind, bool premultiply, bool wide)
{
    // Colours in range, or (WIDE) one that is not.
    auto color = [&](float channels[4]) {
        channels[3] = chance(50) ? 1 : chance(20) ? 0 : unit();
        for (int i = 0; i < 3; ++i)
            channels[i] = (chance(30) ? chance(50) : unit()) * (premultiply ? 1 : channels[3]);
        if (wide)
            channels[random32() % 3] = chance(50) ? 1.2f : -0.1f;
    };
    float last[4], next[4], factor[4], bias[4];
    const float flat[4] = { };
    color(last);
    if (kind == TwoStops) {
        auto* context = memory.make<EvenlySpaced2StopGradientCtx>();
        color(next);
        for (int i = 0; i < 4; ++i)
            context->factor[i] = next[i] - last[i], context->bias[i] = last[i];
        pipeline.append(Op::clamp_x_1);
        pipeline.append(Op::evenly_spaced_2_stop_gradient, context);
    } else {
        auto* context = memory.make<GradientCtx>();
        const int count = kind == EvenStops ? 2 + random32() % 5 : 1 + random32() % 7;
        for (int i = 0; i < 4; ++i) {
            context->factors[i] = memory.makeArrayDefault<float>(count + 3);
            context->biases[i] = memory.makeArrayDefault<float>(count + 3);
        }
        context->ts = memory.makeArrayDefault<float>(count + 3);
        size_t stop = 0;
        float t = 0;
        if (kind == AnyStops)
            addStop(*context, stop++, 0, flat, last);
        for (int i = 0; i < count; ++i) {
            // (Two stops at one place: a hard edge.)
            float until = kind == EvenStops ? static_cast<float>(i + 1) / count : i + 1 == count ? 1 : chance(20) ? t : t + (1 - t) * unit();
            color(next);
            if (until > t) {
                for (int j = 0; j < 4; ++j)
                    factor[j] = (next[j] - last[j]) / (until - t), bias[j] = last[j] - factor[j] * t;
                addStop(*context, stop++, t, factor, bias);
            }
            t = until;
            memcpy(last, next, sizeof(last));
        }
        addStop(*context, stop++, 1, flat, last);
        context->stopCount = stop;
        if (kind == EvenStops)
            pipeline.append(Op::clamp_x_1);
        pipeline.append(kind == EvenStops ? Op::evenly_spaced_gradient : Op::gradient, context);
    }
    if (premultiply)
        pipeline.append(Op::premul);
}

// One pipeline, as SkRasterPipelineBlitter puts them together: a source,
// perhaps a colour filter, coverage, a blend, the store.
static void appendPipeline(SkRasterPipeline& pipeline, SkArenaAlloc& memory, Memory& pixels, Source source, bool wide)
{
    auto context = [&](void* memoryPixels) {
        auto* result = memory.make<MemoryCtx>();
        *result = { memoryPixels, stride };
        return result;
    };
    auto constant = [&] {
        float alpha = chance(30) ? 1 : chance(10) ? 0 : unit();
        SkColor4f color { unit() * alpha, chance(20) ? alpha : unit() * alpha, chance(20) ? 0 : unit() * alpha, alpha };
        pipeline.appendConstantColor(&memory, color);
    };
    auto* picture = memory.make<GatherCtx>();
    picture->pixels = pixels.picture;
    picture->stride = pictureStride;
    picture->width = pictureWidth;
    picture->height = pictureHeight;
    // (As Skia sets it: for nearest pixels alone.)
    auto* nearest = memory.make<GatherCtx>(*picture);
    nearest->roundDownAtInteger = chance(30);
    auto appendPixels = [&](bool bilinear) {
        pipeline.append(bilinear ? Op::bilerp_clamp_8888 : Op::gather_8888, bilinear ? picture : nearest);
    };
    // A clip of a picture's alpha.
    const bool clip = chance(15);
    if (clip) {
        appendCoordinates(pipeline, memory, pictureWidth, pictureHeight);
        appendPixels(chance(50));
        pipeline.append(Op::store_src_a, pixels.alphas);
    }
    // One that goes on beside its pixels: as SkImageShader has it.
    auto appendTiling = [&](bool isNearest) {
        auto* sizes = memory.makeArrayDefault<TileCtx>(2);
        sizes[0] = { pictureWidth, 1.0f / pictureWidth, isNearest ? 1 : -1 };
        sizes[1] = { pictureHeight, 1.0f / pictureHeight, isNearest ? 1 : -1 };
        const uint32_t across = 1 + random32() % 2, down = random32() % 3;
        const bool exchanged = chance(50);
        auto appendTiled = [=, &pipeline] {
            pipeline.append(across == 1 ? Op::repeat_x : Op::mirror_x, &sizes[0]);
            if (down)
                pipeline.append(down == 1 ? Op::repeat_y : Op::mirror_y, &sizes[1]);
            pipeline.append(Op::gather_8888, isNearest ? nearest : picture);
            if (exchanged)
                pipeline.append(Op::swap_rb);
        };
        if (isNearest) {
            nearest->roundDownAtInteger = true;
            return appendTiled();
        }
        auto* sampler = memory.make<SamplerCtx>();
        pipeline.append(Op::bilinear_setup, sampler);
        for (int corner = 0; corner < 4; ++corner) {
            pipeline.append(corner & 1 ? Op::bilinear_px : Op::bilinear_nx, sampler);
            pipeline.append(corner & 2 ? Op::bilinear_py : Op::bilinear_ny, sampler);
            appendTiled();
            pipeline.append(Op::accumulate, sampler);
        }
        pipeline.append(Op::move_dst_src);
    };
    auto append = [&](Source source) {
        switch (source) {
        case Load:
            pipeline.append(Op::load_8888, context(pixels.loaded));
            break;
        case Gather:
        case Bilinear:
            appendCoordinates(pipeline, memory, pictureWidth, pictureHeight);
            appendPixels(source == Bilinear);
            break;
        case TiledNearest:
        case TiledBilinear:
            // (Where a picture begins again Skia's floats may read its last
            // column for its first one: v * (1 / size) is a little less than
            // a whole number. It takes the nearest pixels, half a pixel
            // aside, for a picture that is moved by whole ones.)
            appendCoordinates(pipeline, memory, pictureWidth * 3, pictureHeight * 3, true);
            appendTiling(source == TiledNearest);
            break;
        case Uniform:
            constant();
            break;
        default:
            appendCoordinates(pipeline, memory, 1, 1);
            if (chance(40))
                pipeline.append(chance(50) ? Op::xy_to_radius : Op::xy_to_unit_angle);
            if (source != AnyStops && chance(40))
                pipeline.append(chance(50) ? Op::repeat_x_1 : Op::mirror_x_1);
            appendGradient(pipeline, memory, source, chance(50), wide);
        }
        if (chance(40))
            pipeline.append(Op::swap_rb);
    };
    append(source);
    static const Op often[] = { Op::srcover, Op::srcover, Op::srcover, Op::srcin, Op::dstin, Op::dstout, Op::multiply, Op::screen };
    static const Op seldom[] = { Op::clear, Op::srcatop, Op::dstatop, Op::srcout, Op::dstover, Op::modulate, Op::plus_, Op::xor_, Op::darken, Op::lighten, Op::difference, Op::exclusion };
    auto anyBlend = [&] { return chance(60) ? often[random32() % std::size(often)] : seldom[random32() % std::size(seldom)]; };
    if (chance(25)) {
        // Tinted by its alpha.
        pipeline.append(Op::move_src_dst);
        if (chance(20))
            pipeline.append(chance(50) ? Op::black_color : Op::white_color);
        else
            constant();
        pipeline.append(Op::srcin);
        if (chance(30)) {
            pipeline.append(Op::move_src_dst);
            constant();
            pipeline.append(Op::srcin);
        }
    } else if (chance(20)) {
        // Under a second source.
        pipeline.append(Op::move_src_dst);
        append(static_cast<Source>(random32() % SourceCount));
        pipeline.append(anyBlend());
    }
    const float scales[] = { 0, 1, 128 / 255.0f, 3 / 255.0f, unit(), unit() };
    auto* coverage = memory.make<float>(scales[random32() % 6]);
    if (chance(20))
        pipeline.append(Op::scale_1_float, coverage);
    pipeline.append(Op::clamp_01);
    const bool swapped = chance(50);
    int blend = random32() % 12;
    if (blend < 2) {
        if (clip)
            pipeline.append(Op::scale_native, pixels.alphas);
        if (swapped)
            pipeline.append(Op::swap_rb);
        pipeline.append(Op::srcover_rgba_8888, context(pixels.target));
        return;
    }
    if (blend < 10) {
        const bool before = chance(50);
        if (before && chance(50))
            pipeline.append(Op::scale_u8, context(pixels.mask));
        if (before && clip)
            pipeline.append(Op::scale_native, pixels.alphas);
        pipeline.append(Op::load_8888_dst, context(pixels.target));
        if (swapped)
            pipeline.append(Op::swap_rb_dst);
        pipeline.append(anyBlend());
        if (!before) {
            if (chance(30))
                pipeline.append(Op::lerp_1_float, coverage);
            else if (chance(50))
                pipeline.append(Op::lerp_u8, context(pixels.mask));
            if (clip)
                pipeline.append(Op::lerp_native, pixels.alphas);
        }
    }
    if (swapped)
        pipeline.append(Op::swap_rb);
    pipeline.append(Op::store_8888, context(pixels.target));
}

static void testStages(const char* what, Source source, int rounds, bool anyBytes, bool wide = false, bool opaque = false)
{
    Comparison comparison;
    for (int round = 0; round < rounds; ++round) {
        Memory pixels(anyBytes, opaque);
        SkSTArenaAlloc<4096> memory;
        SkRasterPipeline pipeline(&memory);
        appendPipeline(pipeline, memory, pixels, source, wide);
        // Any part of the target, whole rows more often than not.
        int left = chance(60) ? 0 : random32() % 40, top = random32() % 2;
        int count = chance(60) ? width - left : 1 + random32() % (width - left), rows = 1 + random32() % (height - top);
        std::vector<uint32_t> results[2];
        for (bool floats : { true, false }) {
            memcpy(pixels.target, pixels.before, sizeof(pixels.target));
            gForceHighPrecisionRasterPipeline = floats;
            pipeline.run(left, top, count, rows);
            results[floats].assign(pixels.target, pixels.target + stride * height);
        }
        comparison.add(results[true].data(), results[false].data(), results[true].size());
        if (comparison.most > 1) {
            printf("%s, round %d:", what, round);
            pipeline.dump();
            break;
        }
    }
    gForceHighPrecisionRasterPipeline = false;
    comparison.report(what);
}

// Pictures of any bytes multiplied and laid over each other, up to four:
// channels that are not premultiplied add up.
static void testSums()
{
    Comparison comparison;
    static const Op blends[] = { Op::multiply, Op::multiply, Op::srcover, Op::screen };
    for (int round = 0; round < 4000; ++round) {
        Memory pixels(true);
        MemoryCtx loaded { pixels.loaded, stride }, target { pixels.target, stride };
        GatherCtx picture { };
        picture.pixels = pixels.picture;
        picture.stride = pictureStride;
        picture.width = pictureWidth;
        picture.height = pictureHeight;
        SkSTArenaAlloc<4096> memory;
        SkRasterPipeline pipeline(&memory);
        pipeline.append(Op::load_8888, &loaded);
        for (int more = random32() % 4; more; --more) {
            pipeline.append(Op::move_src_dst);
            appendCoordinates(pipeline, memory, pictureWidth, pictureHeight);
            pipeline.append(chance(50) ? Op::gather_8888 : Op::bilerp_clamp_8888, &picture);
            pipeline.append(blends[random32() % 4]);
        }
        pipeline.append(Op::clamp_01);
        pipeline.append(Op::load_8888_dst, &target);
        pipeline.append(blends[random32() % 4]);
        pipeline.append(Op::store_8888, &target);
        std::vector<uint32_t> results[2];
        for (bool floats : { true, false }) {
            memcpy(pixels.target, pixels.before, sizeof(pixels.target));
            gForceHighPrecisionRasterPipeline = floats;
            pipeline.run(0, 0, width, height);
            results[floats].assign(pixels.target, pixels.target + stride * height);
        }
        comparison.add(results[true].data(), results[false].data(), results[true].size());
    }
    gForceHighPrecisionRasterPipeline = false;
    comparison.report("pipeline, sums of any bytes");
}

// Every premultiplied source byte and alpha over every byte below, as
// bytes and as channels (a source times 1.0): one row an alpha.
static void testEveryByte()
{
    Comparison comparisons[2];
    std::vector<uint32_t> source, below, results[2];
    float whole = 1;
    for (uint32_t alpha = 0; alpha < 256; ++alpha) {
        source.clear();
        below.clear();
        for (uint32_t color = 0; color <= alpha; color += 3) {
            for (uint32_t byte = 0; byte < 256; ++byte) {
                source.push_back(alpha << 24 | std::min(color + 2, alpha) << 16 | std::min(color + 1, alpha) << 8 | color);
                below.push_back(byte * 0x01010101);
            }
        }
        for (bool scaled : { false, true }) {
            Comparison& comparison = comparisons[scaled];
            for (bool floats : { true, false }) {
                results[floats] = below;
                MemoryCtx from { source.data(), 0 }, to { results[floats].data(), 0 };
                SkSTArenaAlloc<256> memory;
                SkRasterPipeline pipeline(&memory);
                pipeline.append(Op::load_8888, &from);
                if (scaled)
                    pipeline.append(Op::scale_1_float, &whole);
                pipeline.append(Op::srcover_rgba_8888, &to);
                gForceHighPrecisionRasterPipeline = floats;
                pipeline.run(0, 0, source.size(), 1);
            }
            comparison.add(results[true].data(), results[false].data(), source.size());
        }
    }
    gForceHighPrecisionRasterPipeline = false;
    report("pipeline, every byte over every byte", comparisons[false].different, comparisons[false].pixels);
    comparisons[true].report("pipeline, every byte over every byte as channels");
}

// A picture of rounds of drawing, each over what the floats have drawn
// before it.
static void testCanvas()
{
    constexpr int size = 200;
    auto info = SkImageInfo::MakeN32Premul(size, size);
    auto draw = [&](const char* what, int rounds, const std::function<void(SkCanvas&)>& body) {
        Comparison comparison;
        std::vector<uint32_t> before(size * size), results[2];
        for (uint32_t& pixel : before)
            pixel = 0xFFFFFFFF;
        for (int round = 0; round < rounds; ++round) {
            const uint32_t seed = random32();
            for (bool floats : { true, false }) {
                auto& result = results[floats];
                result = before;
                auto canvas = SkCanvas::MakeRasterDirect(info, result.data(), size * 4);
                gForceHighPrecisionRasterPipeline = floats;
                setRandom(seed);
                body(*canvas);
            }
            comparison.add(results[true].data(), results[false].data(), size * size);
            before = results[true];
        }
        gForceHighPrecisionRasterPipeline = false;
        comparison.report(what);
    };

    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32Premul(90, 70));
    for (int y = 0; y < 70; ++y) {
        for (int x = 0; x < 90; ++x)
            *bitmap.getAddr32(x, y) = (x / 9 + y / 7) % 3 ? premultiplied() : 0xFF000000 | x * 0x020103;
    }
    bitmap.setImmutable();
    auto image = SkImages::RasterFromBitmap(bitmap);
    auto place = [] { return SkPoint { unit() * 180 - 40, unit() * 180 - 40 }; };
    auto paint = [] {
        SkPaint paint;
        paint.setAntiAlias(chance(70));
        paint.setAlpha(chance(50) ? 255 : random32());
        static const SkBlendMode modes[] = { SkBlendMode::kSrcOver, SkBlendMode::kSrcOver, SkBlendMode::kSrcOver, SkBlendMode::kDstIn, SkBlendMode::kDstOut, SkBlendMode::kMultiply, SkBlendMode::kScreen, SkBlendMode::kSrc };
        static const SkBlendMode seldom[] = { SkBlendMode::kSrcATop, SkBlendMode::kDstOver, SkBlendMode::kXor, SkBlendMode::kPlus, SkBlendMode::kDarken, SkBlendMode::kLighten, SkBlendMode::kDifference, SkBlendMode::kExclusion };
        paint.setBlendMode((chance(80) ? modes : seldom)[random32() % 8]);
        if (chance(20))
            paint.setColorFilter(SkColorFilters::Blend(random32(), SkBlendMode::kSrcIn));
        return paint;
    };
    draw("pictures on a canvas", 1500, [&](SkCanvas& canvas) {
        SkSamplingOptions sampling(chance(50) ? SkFilterMode::kLinear : SkFilterMode::kNearest);
        if (chance(40))
            canvas.clipRRect(SkRRect::MakeRectXY(SkRect::MakeXYWH(10, 10, 170, 150), 30, 20), true);
        SkPoint at = place();
        if (chance(30))
            canvas.rotate(unit() * 90 - 45, 100, 100);
        SkPaint how = paint();
        if (chance(50))
            canvas.drawImage(image, at.x(), at.y(), sampling, &how);
        else
            canvas.drawImageRect(image, SkRect::MakeXYWH(at.x(), at.y(), unit() * 200, unit() * 150), sampling, &how);
    });
    draw("repeated pictures on a canvas", 1500, [&](SkCanvas& canvas) {
        static const SkTileMode tilings[] = { SkTileMode::kRepeat, SkTileMode::kRepeat, SkTileMode::kMirror, SkTileMode::kClamp };
        SkPoint at = place();
        SkMatrix matrix = SkMatrix::Translate(chance(50) ? std::floor(at.x()) : at.x(), chance(50) ? std::floor(at.y()) : at.y());
        if (chance(40))
            matrix.preScale(0.3f + unit() * 2, 0.3f + unit() * 2);
        if (chance(20))
            matrix.preRotate(unit() * 90);
        SkPaint how = paint();
        how.setShader(image->makeShader(tilings[random32() % 4], tilings[random32() % 4], SkSamplingOptions(chance(50) ? SkFilterMode::kLinear : SkFilterMode::kNearest), matrix));
        at = place();
        canvas.drawRect(SkRect::MakeXYWH(at.x(), at.y(), unit() * 170, unit() * 120), how);
    });
    draw("gradients on a canvas", 1500, [&](SkCanvas& canvas) {
        SkColor4f colors[5];
        float stops[5] = { 0, unit(), 1, 1, 1 };
        for (SkColor4f& color : colors)
            color = { unit(), unit(), unit(), chance(50) ? 1 : unit() };
        const int count = 2 + random32() % 4;
        for (int i = 2; i < count; ++i)
            stops[i] = chance(30) ? stops[i - 1] : stops[i - 1] + (1 - stops[i - 1]) * unit();
        SkPoint ends[2] = { place(), place() };
        if (chance(30))
            ends[1].fX = ends[0].fX;
        const bool even = chance(50);
        SkGradient gradient({ { colors, static_cast<size_t>(count) }, even ? SkSpan<const float> { } : SkSpan<const float> { stops, static_cast<size_t>(count) }, chance(70) ? SkTileMode::kClamp : chance(50) ? SkTileMode::kRepeat : SkTileMode::kMirror }, { });
        auto shader = chance(60) ? SkShaders::LinearGradient(ends, gradient) : chance(60) ? SkShaders::RadialGradient(ends[0], 1 + unit() * 90, gradient) : SkShaders::SweepGradient(ends[0], 0, 360, gradient);
        SkPaint how = paint();
        how.setShader(shader);
        SkPoint at = place();
        SkRect rect = SkRect::MakeXYWH(at.x(), at.y(), unit() * 170, unit() * 120);
        if (chance(50))
            canvas.drawRect(rect, how);
        else
            canvas.drawRoundRect(rect, 12, 9, how);
    });
    draw("shapes and layers on a canvas", 1500, [&](SkCanvas& canvas) {
        SkPaint how = paint();
        SkPoint at = place();
        SkRect rect = SkRect::MakeXYWH(at.x(), at.y(), unit() * 170, unit() * 120);
        const bool layer = chance(40);
        if (layer) {
            canvas.saveLayer(nullptr, &how);
            how = paint();
        }
        how.setColor(random32());
        canvas.drawRoundRect(rect, 12, 9, how);
        if (layer)
            canvas.restore();
    });
}

// The floats' least and greatest of two against the C library's: every
// pair of the numbers at the edges, and any bits.
// Large areas, which are painted in parts: as in one piece, whatever the
// parts' order, and as the floats paint them. The pictures have parts with
// nothing in them. Some of the coordinates are out of the integers' range.
static long parts;
static void lastFirst(size_t count, void (*work)(void*, size_t), void* context)
{
    parts += count;
    while (count--)
        work(context, count);
}

static void testParts()
{
    static constexpr int wide = 700, high = 430;
    Comparison comparison;
    long different = 0;
    std::vector<uint32_t> before(wide * high), target(wide * high), whole, floats;
    MemoryCtx memoryOfTarget { target.data(), wide };
    for (int round = 0; round < 60; ++round) {
        Memory pixels(false, chance(30));
        for (int row = 0, from = random32() % pictureHeight, empty = random32() % pictureWidth; row < pictureHeight; ++row)
            memset(pixels.picture + row * pictureStride, 0, (row < from ? pictureWidth : empty) * sizeof(uint32_t));
        for (uint32_t& pixel : before)
            pixel = premultiplied();
        GatherCtx picture { };
        picture.pixels = pixels.picture;
        picture.stride = pictureStride;
        picture.width = pictureWidth;
        picture.height = pictureHeight;
        SkSTArenaAlloc<4096> memory;
        SkRasterPipeline pipeline(&memory);
        farAway = round % 4 == 3;
        appendCoordinates(pipeline, memory, pictureWidth, pictureHeight);
        pipeline.append(chance(20) ? Op::gather_8888 : Op::bilerp_clamp_8888, &picture);
        pipeline.append(Op::clamp_01);
        const bool over = chance(70);
        if (over) {
            pipeline.append(Op::load_8888_dst, &memoryOfTarget);
            pipeline.append(Op::srcover);
        }
        pipeline.append(Op::store_8888, &memoryOfTarget);
        const int left = random32() % 50, top = random32() % 50;
        auto run = [&] {
            target = before;
            pipeline.run(left, top, wide - left, high - top);
            return target;
        };
        gForceHighPrecisionRasterPipeline = true;
        floats = run();
        gForceHighPrecisionRasterPipeline = false;
        whole = run();
        WebCore::setMlxSkiaWorkSharer(lastFirst);
        run();
        WebCore::setMlxSkiaWorkSharer(nullptr);
        comparison.add(floats.data(), whole.data(), whole.size());
        for (size_t i = 0; i < whole.size(); ++i)
            different += whole[i] != target[i];
    }
    farAway = false;
    comparison.report("pipeline, large areas");
    printf("pipeline, large areas in %ld parts: %ld pixels beside those of one\n", parts, different);
    if (different || parts < 100)
        fail();
}

static void testFloats()
{
    static const uint32_t edges[] = { 0, 0x80000000, 1, 0x80000001, 0x007FFFFF, 0x00800000, 0x80800000, 0x3F800000, 0xBF800000, 0x3F7FFFFF, 0x3F800001, 0x7F7FFFFF, 0xFF7FFFFF, 0x7F800000, 0xFF800000, 0x7FC00000, 0xFFC00000, 0x7F800001 };
    constexpr size_t count = std::size(edges);
    long pairs = 0, different = 0;
    auto compare = [&](uint32_t firstBits, uint32_t secondBits) {
        const float first = std::bit_cast<float>(firstBits), second = std::bit_cast<float>(secondBits);
        // (Any NaN is as good as another.)
        auto same = [](float one, float other) { return std::bit_cast<uint32_t>(one) == std::bit_cast<uint32_t>(other) || (one != one && other != other); };
        different += !same(libraryLeast(first, second), fminf(first, second)) || !same(libraryGreatest(first, second), fmaxf(first, second));
        ++pairs;
    };
    for (size_t i = 0; i < count * count; ++i)
        compare(edges[i / count], edges[i % count]);
    for (int i = 0; i < 1000000; ++i) {
        uint32_t first = random32();
        compare(first, random32() & 1 ? random32() : first ^ (random32() & 3));
    }
    printf("least and greatest of two floats: %ld of %ld pairs differ\n", different, pairs);
    if (different)
        fail();
}

void testPipelines()
{
    ports = SkOpts::start_pipeline_lowp;
    SkOpts::start_pipeline_lowp = SkOpts::start_pipeline_highp = countRuns;
    // (Those of the tests before.)
    inFloats = 0;
    static const char* const names[] = { "pipeline, loaded pixels", "pipeline, nearest pixels", "pipeline, bilinear", "pipeline, two stops", "pipeline, even stops", "pipeline, any stops", "pipeline, one colour", "pipeline, repeated nearest pixels", "pipeline, repeated bilinear" };
    for (int source = 0; source < SourceCount; ++source)
        testStages(names[source], static_cast<Source>(source), 8000, false);
    testStages("pipeline, nearest pixels of any bytes", Gather, 3000, true);
    testStages("pipeline, bilinear of any bytes", Bilinear, 3000, true);
    testStages("pipeline, colours out of range", AnyStops, 2000, false, true);
    testEveryByte();
    testCanvas();
    testFloats();
    testStages("pipeline, bilinear of opaque pixels", Bilinear, 8000, false, false, true);
    farAway = true;
    testStages("pipeline, nearest pixels far away", Gather, 2000, false);
    testStages("pipeline, bilinear far away", Bilinear, 2000, false);
    testStages("pipeline, any stops far away", AnyStops, 2000, false);
    farAway = false;
    testSums();
    testParts();
    SkOpts::start_pipeline_lowp = SkOpts::start_pipeline_highp = ports;
}

void timePipelines()
{
    constexpr int size = 512;
    std::vector<uint32_t> picture(size * size), target(size * size, 0xFFFFFFFF);
    for (uint32_t& pixel : picture)
        pixel = premultiplied();
    MemoryCtx memory { target.data(), size };
    std::vector<uint32_t> opaque(size * size);
    for (uint32_t& pixel : opaque)
        pixel = 0xFF000000 | random32();
    GatherCtx gather { };
    gather.pixels = picture.data();
    gather.stride = size;
    gather.width = gather.height = size;
    GatherCtx gatherOpaque = gather;
    gatherOpaque.pixels = opaque.data();
    const std::vector<uint32_t> nothing(size * size);
    GatherCtx gatherNothing = gather;
    gatherNothing.pixels = nothing.data();
    float whole[] = { 3, 2 }, part[] = { 3.3f, 2.6f }, scaled[] = { 0.7f, 0.8f, 3.3f, 2.6f }, turned[] = { 0.0011f, 0.0007f, 0.1f, 0.001f, 0.0011f, 0.1f }, half = 0.5f;
    EvenlySpaced2StopGradientCtx stops { { 0.5f, -0.3f, 0.2f, 0 }, { 0.1f, 0.9f, 0.3f, 1 } };
    using Stages = std::vector<std::pair<Op, void*>>;
    const std::pair<Op, void*> tint { Op::uniform_color, nullptr };
    struct { const char* name; Stages stages; } const pipelines[] = {
        { "picture moved by pixels, over", { { Op::seed_shader, nullptr }, { Op::matrix_translate, whole }, { Op::gather_8888, &gather }, { Op::swap_rb, nullptr }, { Op::clamp_01, nullptr }, { Op::swap_rb, nullptr }, { Op::srcover_rgba_8888, &memory } } },
        { "picture moved by pixels, copied", { { Op::seed_shader, nullptr }, { Op::matrix_translate, whole }, { Op::gather_8888, &gather }, { Op::clamp_01, nullptr }, { Op::store_8888, &memory } } },
        { "picture moved by parts of one, over", { { Op::seed_shader, nullptr }, { Op::matrix_translate, part }, { Op::bilerp_clamp_8888, &gather }, { Op::swap_rb, nullptr }, { Op::clamp_01, nullptr }, { Op::swap_rb, nullptr }, { Op::srcover_rgba_8888, &memory } } },
        { "picture scaled, over", { { Op::seed_shader, nullptr }, { Op::matrix_scale_translate, scaled }, { Op::bilerp_clamp_8888, &gather }, { Op::clamp_01, nullptr }, { Op::load_8888_dst, &memory }, { Op::srcover, nullptr }, { Op::store_8888, &memory } } },
        { "opaque picture scaled, copied", { { Op::seed_shader, nullptr }, { Op::matrix_scale_translate, scaled }, { Op::bilerp_clamp_8888, &gatherOpaque }, { Op::clamp_01, nullptr }, { Op::store_8888, &memory } } },
        { "opaque picture scaled, over", { { Op::seed_shader, nullptr }, { Op::matrix_scale_translate, scaled }, { Op::bilerp_clamp_8888, &gatherOpaque }, { Op::clamp_01, nullptr }, { Op::load_8888_dst, &memory }, { Op::srcover, nullptr }, { Op::store_8888, &memory } } },
        { "picture with nothing in it scaled, over", { { Op::seed_shader, nullptr }, { Op::matrix_scale_translate, scaled }, { Op::bilerp_clamp_8888, &gatherNothing }, { Op::clamp_01, nullptr }, { Op::load_8888_dst, &memory }, { Op::srcover, nullptr }, { Op::store_8888, &memory } } },
        { "picture as a tinted mask, over", { { Op::seed_shader, nullptr }, { Op::matrix_translate, whole }, { Op::gather_8888, &gather }, { Op::swap_rb, nullptr }, { Op::move_src_dst, nullptr }, tint, { Op::srcin, nullptr }, { Op::clamp_01, nullptr }, { Op::load_8888_dst, &memory }, { Op::swap_rb_dst, nullptr }, { Op::srcover, nullptr }, { Op::swap_rb, nullptr }, { Op::store_8888, &memory } } },
        { "gradient, over", { { Op::seed_shader, nullptr }, { Op::matrix_2x3, turned }, { Op::clamp_x_1, nullptr }, { Op::evenly_spaced_2_stop_gradient, &stops }, { Op::clamp_01, nullptr }, { Op::load_8888_dst, &memory }, { Op::swap_rb_dst, nullptr }, { Op::srcover, nullptr }, { Op::swap_rb, nullptr }, { Op::store_8888, &memory } } },
        { "colour at half coverage, over", { tint, { Op::clamp_01, nullptr }, { Op::load_8888_dst, &memory }, { Op::srcover, nullptr }, { Op::lerp_1_float, &half }, { Op::store_8888, &memory } } },
    };
    for (const auto& pipeline : pipelines) {
        for (int columns : { 400, 100, 12 }) {
            SkSTArenaAlloc<4096> arena;
            SkRasterPipeline stages(&arena);
            for (auto [op, context] : pipeline.stages) {
                if (op == Op::uniform_color)
                    stages.appendConstantColor(&arena, SkColor4f { 0.2f, 0.4f, 0.1f, 0.8f });
                else
                    stages.append(op, context);
            }
            double times[2];
            for (bool floats : { true, false }) {
                gForceHighPrecisionRasterPipeline = floats;
                auto run = stages.compile();
                const int rows = 400, rounds = floats ? 1 : 12;
                double start = milliseconds();
                for (int round = 0; round < rounds; ++round) {
                    for (int y = 0; y < rows; ++y)
                        run(5, y, columns, 1);
                }
                times[floats] = (milliseconds() - start) / (static_cast<double>(rounds) * rows * columns);
            }
            char what[80];
            snprintf(what, sizeof(what), "%s, %d a row", pipeline.name, columns);
            time(what, times[true], times[false]);
        }
    }
    gForceHighPrecisionRasterPipeline = false;
}

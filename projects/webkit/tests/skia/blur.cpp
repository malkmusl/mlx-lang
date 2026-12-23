// The port's blur (port/platform/graphics/mlx/SkiaBlurMlx.cpp) against
// Skia's raster engine, by itself and through Skia's blur filter with each
// tile mode.
#include "config.h"
#include "MlxSkiaBlur.h"
#include "test.h"

#include "include/core/SkBitmap.h"
#include "include/core/SkColorSpace.h"
#include "include/core/SkImage.h"
#include "include/core/SkSurfaceProps.h"
#include "include/core/SkTileMode.h"
#include "include/effects/SkImageFilters.h"
#include "src/core/SkImageFilterCache.h"
#include "src/core/SkImageFilterTypes.h"
#include "src/core/SkImageFilter_Base.h"
#include "src/core/SkSpecialImage.h"
#include <iterator>
#include <string.h>

// Any bytes; a box in a transparent picture, as a shadow's source is; a
// few rows and columns repeated in stretches.
enum Kind { Noise, Box, Stripes };

static SkBitmap picture(int width, int height, SkColorType type, Kind kind)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::Make(width, height, type, kPremul_SkAlphaType));
    int bytes = bitmap.bytesPerPixel();
    uint32_t color = random32() | 0xFF000000;
    static uint32_t values[8][8];
    for (auto& row : values) {
        for (uint32_t& value : row)
            value = random32();
    }
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            uint32_t pixel = random32();
            if (kind == Box)
                pixel = x >= width / 8 && x < width - width / 8 && y >= height / 8 && y < height - height / 8 ? color : 0;
            else if (kind == Stripes)
                pixel = values[y / 11 % 8][x / 9 % 8];
            memcpy(bitmap.getAddr(x, y), &pixel, bytes);
        }
    }
    bitmap.setImmutable();
    return bitmap;
}

static long differences(const SkSpecialImage* expected, const SkSpecialImage* got, long& pixels)
{
    if (!expected || !got)
        return expected != got;
    SkBitmap one, other;
    if (expected->dimensions() != got->dimensions() || expected->subset() != got->subset() || !SkSpecialImages::AsBitmap(expected, &one) || !SkSpecialImages::AsBitmap(got, &other) || one.info() != other.info())
        return 1;
    long different = 0;
    int bytes = one.bytesPerPixel();
    for (int y = 0; y < one.height(); ++y) {
        if (memcmp(one.getAddr(0, y), other.getAddr(0, y), one.width() * bytes)) {
            for (int x = 0; x < one.width(); ++x)
                different += !!memcmp(one.getAddr(x, y), other.getAddr(x, y), bytes);
        }
    }
    pixels += static_cast<long>(one.width()) * one.height();
    return different;
}

static sk_sp<SkSpecialImage> blur(const SkBlurEngine* engine, SkSize sigma, const SkBitmap& source, SkIRect destination)
{
    const auto* algorithm = engine->findAlgorithm(sigma, source.colorType());
    return algorithm->blur(sigma, SkSpecialImages::MakeFromRaster(source.bounds(), source, SkSurfaceProps { }), source.bounds(), SkTileMode::kDecal, destination);
}

// Skia's raster backend for its filters with another blur engine.
class TestBackend final : public skif::Backend {
public:
    explicit TestBackend(const SkBlurEngine* engine)
        : Backend(SkImageFilterCache::Create(1 << 20), SkSurfaceProps { }, kN32_SkColorType)
        , m_raster(skif::MakeRasterBackend(SkSurfaceProps { }, kN32_SkColorType))
        , m_engine(engine)
    {
    }
    sk_sp<SkDevice> makeDevice(SkISize size, sk_sp<SkColorSpace> space, const SkSurfaceProps* props) const final { return m_raster->makeDevice(size, std::move(space), props); }
    sk_sp<SkSpecialImage> makeImage(const SkIRect& subset, sk_sp<SkImage> image) const final { return m_raster->makeImage(subset, std::move(image)); }
    sk_sp<SkImage> getCachedBitmap(const SkBitmap& data) const final { return m_raster->getCachedBitmap(data); }
    const SkBlurEngine* getBlurEngine() const final { return m_engine; }

private:
    sk_sp<skif::Backend> m_raster;
    const SkBlurEngine* m_engine;
};

static void testEngine(const char* what, SkColorType type, Kind kind)
{
    static const float sigmas[] = { 0.5, 0.05, 0.7, 1, 1.4, 1.99, 2, 2.3, 3, 4, 4.5, 6, 7.7, 10, 12, 16, 20, 25.5, 33, 50, 135, 0 };
    static const SkISize sizes[] = { { 1, 1 }, { 1, 7 }, { 9, 1 }, { 2, 3 }, { 17, 16 }, { 33, 60 }, { 100, 40 }, { 64, 150 } };
    const int sigmaCount = std::size(sigmas);
    long different = 0, pixels = 0;
    for (int i = 0; i < sigmaCount; ++i) {
        for (SkISize size : sizes) {
            SkBitmap source = picture(size.width(), size.height(), type, kind);
            // (The same sigma both ways, then another down, none with the
            // last, then the two swapped.)
            for (int round = 0; round < 3; ++round) {
                SkSize sigma { sigmas[i], sigmas[round ? (i * 7 + 3 + size.width()) % sigmaCount : i] };
                if (round == 2)
                    sigma = { sigma.height(), sigma.width() };
                if (SkBlurEngine::IsEffectivelyIdentity(sigma.width()) && SkBlurEngine::IsEffectivelyIdentity(sigma.height()))
                    continue;
                // All that the blur reaches; or any part, seldom beside it.
                SkIRect destination = source.bounds().makeOutset(SkBlurEngine::SigmaToRadius(sigma.width()) + 1, SkBlurEngine::SigmaToRadius(sigma.height()) + 1);
                if (round) {
                    int width = destination.width(), height = destination.height();
                    destination = SkIRect::MakeXYWH(destination.left() + static_cast<int>(random32() % (width + 4)) - 4, destination.top() + static_cast<int>(random32() % (height + 4)) - 4, 1 + random32() % (width + 9), 1 + random32() % (height + 9));
                }
                different += differences(blur(SkBlurEngine::SkiaRasterBlurEngine(), sigma, source, destination).get(), blur(SkBlurEngine::GetRasterBlurEngine(), sigma, source, destination).get(), pixels);
            }
        }
    }
    report(what, different, pixels);
}

void testBlurs()
{
    testEngine("blur, any colours", kN32_SkColorType, Noise);
    testEngine("blur, boxes", kRGBA_8888_SkColorType, Box);
    testEngine("blur, stripes", kN32_SkColorType, Stripes);
    testEngine("blur, alpha alone, any", kAlpha_8_SkColorType, Noise);
    testEngine("blur, alpha alone, boxes", kAlpha_8_SkColorType, Box);

    long different = 0, pixels = 0;
    for (SkSize size : { SkSize { 900, 400 }, SkSize { 401, 899 } }) {
        SkBitmap noise = picture(size.width(), size.height(), kN32_SkColorType, Noise);
        SkBitmap box = picture(size.width(), size.height(), kN32_SkColorType, Box);
        for (float sigma : { 1.0f, 8.0f, 50.0f }) {
            for (const SkBitmap& source : { noise, box })
                different += differences(blur(SkBlurEngine::SkiaRasterBlurEngine(), { sigma, sigma }, source, source.bounds()).get(), blur(SkBlurEngine::GetRasterBlurEngine(), { sigma, sigma }, source, source.bounds()).get(), pixels);
        }
    }
    report("blur, large pictures", different, pixels);

    // Through the filter: Skia lays the tiles out, scales a picture down
    // for a larger sigma, and crops.
    auto theirs = sk_make_sp<TestBackend>(SkBlurEngine::SkiaRasterBlurEngine()), ours = sk_make_sp<TestBackend>(SkBlurEngine::GetRasterBlurEngine());
    static const char* const names[] = { "blur filter, clamped", "blur filter, repeated", "blur filter, mirrored", "blur filter, transparent beside" };
    for (int mode = 0; mode < 4; ++mode) {
        different = pixels = 0;
        for (float sigma : { 0.5f, 1.7f, 3.0f, 8.0f, 21.0f, 50.0f, 200.0f }) {
            for (Kind kind : { Noise, Box }) {
                auto image = SkImages::RasterFromBitmap(picture(120, 90, kN32_SkColorType, kind));
                auto filter = SkImageFilters::Blur(sigma, sigma * (kind == Box ? 0.6f : 1), static_cast<SkTileMode>(mode), nullptr, SkIRect::MakeXYWH(5, 7, 100, 80));
                auto clip = SkIRect::MakeLTRB(-30, -30, 160, 140);
                SkIRect subsets[2];
                SkIPoint offsets[2];
                sk_sp<SkSpecialImage> results[2];
                for (int i = 0; i < 2; ++i) {
                    auto result = as_IFB(filter.get())->makeImageWithFilter(i ? ours : theirs, image, image->bounds(), clip, &subsets[i], &offsets[i]);
                    if (result)
                        results[i] = SkSpecialImages::MakeFromRaster(subsets[i], result, SkSurfaceProps { });
                }
                different += differences(results[0].get(), results[1].get(), pixels) + (offsets[0] != offsets[1]);
            }
        }
        report(names[mode], different, pixels);
    }
}

void timeBlurs()
{
    struct { const char* name; SkColorType type; Kind kind; int width; int height; } const pictures[] = {
        { "picture", kN32_SkColorType, Noise, 800, 390 },
        { "picture", kN32_SkColorType, Noise, 1280, 1000 },
        { "box's shadow", kN32_SkColorType, Box, 800, 390 },
        { "alpha alone", kAlpha_8_SkColorType, Noise, 800, 390 },
    };
    for (const auto& picture : pictures) {
        SkBitmap source = ::picture(picture.width, picture.height, picture.type, picture.kind);
        for (float sigma : { 1.0f, 1.9f, 6.0f, 25.0f, 50.0f }) {
            double times[2];
            for (int ours = 0; ours < 2; ++ours) {
                int rounds = ours ? 5 : 1;
                double start = milliseconds();
                for (int round = 0; round < rounds; ++round)
                    blur(ours ? SkBlurEngine::GetRasterBlurEngine() : SkBlurEngine::SkiaRasterBlurEngine(), { sigma, sigma }, source, source.bounds());
                times[ours] = (milliseconds() - start) / (static_cast<double>(rounds) * picture.width * picture.height);
            }
            char what[80];
            snprintf(what, sizeof(what), "blur, %s %dx%d, sigma %g", picture.name, picture.width, picture.height, sigma);
            time(what, times[0], times[1]);
        }
    }
}

// Skia's raster blur for the port (PORT.md, "Compositing"): the shadows,
// the blur filters and the backdrops of a page. Skia's (SkBlurEngine.cpp)
// approximates a Gaussian by three boxes, or below a sigma of 2 takes the
// Gaussian itself, each line on its own, four channels a pixel in SkVx's
// vectors. Those are arrays in our build (projects/webkit/skia.mlx: mlx-cc
// has no vector registers), each lane of each operation a call: 184 ns a
// pixel at a sigma of 6, a third of the painting of a page with shadows.
//
// Here a strip of the picture is blurred downward at a time, 16 pixels
// beside each other a step, by libmlxpixels.so in the processor's vector
// registers (port/MlxWebPixels.h): the columns as they lie, the rows sixteen
// at a time turned into such a strip and back. A row equal to the one before
// it is copied rather than blurred again: most rows of a box's shadow. The
// pixels are Skia's, bit for bit (tests/skia/check.sh compares them); what is
// not covered here (other pixel formats, a sigma above 135) goes to Skia's
// own engine.
#include "config.h"

#if USE(SKIA)
#include "MlxSkiaBlur.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include "include/core/SkBitmap.h"
#include "include/core/SkColor.h"
#include "include/core/SkSurfaceProps.h"
#include "include/core/SkTileMode.h"
#include "src/core/SkSpecialImage.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include "port/MlxWebPixels.h"
#include <algorithm>
#include <cmath>
#include <cstring>
#include <memory>
#include <utility>

namespace WebCore {

namespace {

// The largest sigma whose sums fit 32 bits a channel (SkBlurEngine.cpp's
// ThreeBoxApproxPass), and the smallest blurred by boxes.
static constexpr float maximumSigma = 135;
static constexpr float boxSigma = 2;

// One line of an image blurred: its pixels are those LEFT to RIGHT (not
// included) of the line written, which has COUNT; all others are
// transparent. (LEFT may be negative, RIGHT beyond COUNT.)
using Line = mlxweb_pixels_line;

static constexpr size_t stripBytes = 64;

// The blur of one axis: three boxes, a Gaussian, or none.
template<typename Pixel> class Pass {
public:
    explicit Pass(float sigma)
    {
        if (sigma >= boxSigma) {
            // The three boxes that approximate a Gaussian (the filter-effects
            // specification's feGaussianBlur): each as wide as the window,
            // for an even one the first two half a pixel to each side and the
            // last a pixel wider.
            const int window = boxWindow(sigma);
            const bool even = !(window & 1);
            const uint32_t divisor = window * window * (even ? window + 1 : window);
            m_boxes.border = even ? 3 * (window / 2) - 1 : 3 * ((window - 1) / 2);
            m_boxes.steps = even ? window : window - 1;
            m_boxes.even = even;
            m_boxes.factor = static_cast<uint32_t>(std::round((1.0 / divisor) * 4294967296.0));
            // (Skia rounds before the division, of alpha alone after it.)
            m_boxes.start = isAlpha ? 0 : (divisor + 1) / 2;
            m_boxes.rounding = isAlpha ? 0x80000000 : 0;
            m_room.reset(new uint64_t[96 + 72 * m_boxes.steps]);
        } else if ((m_radius = SkBlurEngine::SigmaToRadius(sigma))) {
            const size_t width = 2 * m_radius + 1;
            SkShaderBlurAlgorithm::Compute1DBlurKernel(sigma, m_radius, { m_weights, width });
            m_room.reset(new uint64_t[64 * width]);
        }
    }

    explicit operator bool() const { return !!m_room; }

    // A strip of 64 bytes a row, each column a line.
    void blur(void* to, size_t toStride, const void* from, size_t fromStride, const Line& line) const
    {
        auto* target = static_cast<uint8_t*>(to);
        auto* source = static_cast<const uint8_t*>(from);
        if (m_radius)
            mlxweb_pixels_weighted(target, toStride, source, fromStride, &line, m_weights, m_radius, reinterpret_cast<float*>(m_room.get()));
        else
            mlxweb_pixels_boxes(target, toStride, source, fromStride, &line, &m_boxes, m_room.get());
    }

private:
    static constexpr bool isAlpha = sizeof(Pixel) == 1;
    static constexpr int maximumRadius = 6;

    static int boxWindow(float sigma)
    {
        // (Skia's A8Pass computes it in doubles.)
        if constexpr (isAlpha)
            return static_cast<int>(std::floor(sigma * 3 * std::sqrt(2 * SK_DoublePI) / 4 + 0.5));
        return SkBlurEngine::BoxBlurWindow(sigma);
    }

    mlxweb_pixels_box m_boxes { };
    int m_radius { 0 };
    float m_weights[2 * maximumRadius + 1];
    std::unique_ptr<uint64_t[]> m_room;
};

template<typename Pixel> static Pixel* addressOf(const SkBitmap& bitmap, int x, int y)
{
    return static_cast<Pixel*>(bitmap.getAddr(x, y));
}

static void turn(uint32_t* to, const uint32_t* const* rows, int count) { mlxweb_pixels_gather(to, rows, count); }
static void turn(uint8_t* to, const uint8_t* const* rows, int count) { mlxweb_pixels_gather_bytes(to, rows, count); }
static void turnBack(uint32_t* const* rows, const uint32_t* from, int count) { mlxweb_pixels_scatter(rows, from, count); }
static void turnBack(uint8_t* const* rows, const uint8_t* from, int count) { mlxweb_pixels_scatter_bytes(rows, from, count); }

// ROWS of FROM (whose pixels are those LINE says) blurred across into TO's.
template<typename Pixel> static void blurRows(const Pass<Pixel>& pass, const Pixel* from, size_t fromStride, Pixel* to, size_t toStride, int rows, Line line)
{
    constexpr int together = stripBytes / sizeof(Pixel);
    const int width = line.right - line.left;
    std::unique_ptr<Pixel[]> storage(new Pixel[together * static_cast<size_t>(width + line.count) + line.count]);
    Pixel* const strip = storage.get();
    Pixel* const blurred = strip + together * static_cast<size_t>(width);
    // (Where the rows go that a last strip has not.)
    Pixel* const unseen = blurred + together * static_cast<size_t>(line.count);
    for (int row = 0; row < rows;) {
        // The next rows that differ from the one above; each is followed by
        // those equal to it, up to the next.
        const Pixel* sources[together];
        Pixel* targets[together];
        int places[together + 1];
        int count = 0;
        for (; row < rows; ++row) {
            const Pixel* pixels = from + row * fromStride;
            if (count && !memcmp(pixels, pixels - fromStride, width * sizeof(Pixel)))
                continue;
            if (count == together)
                break;
            sources[count] = pixels;
            targets[count] = to + row * toStride;
            places[count++] = row;
        }
        places[count] = row;
        for (int i = count; i < together; ++i) {
            sources[i] = sources[0];
            targets[i] = unseen;
        }
        turn(strip, sources, width);
        pass.blur(blurred, stripBytes, strip, stripBytes, line);
        turnBack(targets, blurred, line.count);
        for (int i = 0; i < count; ++i) {
            for (int same = places[i] + 1; same < places[i + 1]; ++same)
                memcpy(to + same * toStride, to + (same - 1) * toStride, line.count * sizeof(Pixel));
        }
    }
}

// The columns of the second pass: COLUMNS of SOURCE, whose rows are those
// LINE says, blurred downward into TO's. The two may be one bitmap, the rows
// written then above those they are blurred from.
template<typename Pixel> static void blurColumns(const Pass<Pixel>& pass, const Pixel* from, size_t fromStride, Pixel* to, size_t toStride, int columns, Line line)
{
    constexpr int together = stripBytes / sizeof(Pixel);
    const int rows = line.right - line.left;
    std::unique_ptr<Pixel[]> before(new Pixel[rows]);
    // Whether each row of the strip at COLUMN is one colour, that of the
    // column before it (which is kept: the picture has it blurred by now):
    // the middle of a box's shadow, whose columns are all the same.
    const auto isRepeated = [&](int column) {
        for (int row = 0; row < rows; ++row) {
            const Pixel* pixels = from + column + row * fromStride;
            if (pixels[0] != before[row] || memcmp(pixels, pixels + 1, stripBytes - sizeof(Pixel)))
                return false;
        }
        return true;
    };
    int column = 0;
    for (; column + together <= columns; column += together) {
        if (column && isRepeated(column)) {
            for (int row = 0; row < line.count; ++row) {
                Pixel* pixels = to + column + row * toStride;
                std::fill_n(pixels, together, pixels[-1]);
            }
            continue;
        }
        for (int row = 0; row < rows; ++row)
            before[row] = from[column + together - 1 + row * fromStride];
        pass.blur(to + column, toStride * sizeof(Pixel), from + column, fromStride * sizeof(Pixel), line);
    }
    if (column == columns)
        return;
    // (Fewer than a strip has, in one beside the picture.)
    const size_t bytes = (columns - column) * sizeof(Pixel);
    std::unique_ptr<Pixel[]> storage(new Pixel[together * static_cast<size_t>(rows + line.count)]());
    Pixel* const strip = storage.get();
    Pixel* const blurred = strip + together * static_cast<size_t>(rows);
    for (int row = 0; row < rows; ++row)
        memcpy(strip + row * together, from + column + row * fromStride, bytes);
    pass.blur(blurred, stripBytes, strip, stripBytes, line);
    for (int row = 0; row < line.count; ++row)
        memcpy(to + column + row * toStride, blurred + row * together, bytes);
}

// Skia's eval_blur_passes(): the rows of SOURCE, whose bounds are
// SOURCEBOUNDS, blurred into a bitmap of DESTINATIONBOUNDS and as many
// rows more above and below as the columns' blur reaches, then its columns
// in place. The image is the rows within DESTINATIONBOUNDS.
template<typename Pixel> static sk_sp<SkSpecialImage> blurred(SkSize sigma, const SkBitmap& source, const SkIRect& sourceBounds, const SkIRect& destinationBounds)
{
    SkIRect bounds = destinationBounds;
    Pass<Pixel> across(sigma.width());
    Pass<Pixel> down(sigma.height());
    if (across)
        bounds.outset(0, SkBlurEngine::SigmaToRadius(sigma.height()));

    SkBitmap result;
    if (!result.tryAllocPixels(source.info().makeWH(bounds.width(), bounds.height())))
        return nullptr;
    result.eraseColor(SK_ColorTRANSPARENT);

    const size_t sourceStride = source.rowBytesAsPixels(), resultStride = result.rowBytesAsPixels();
    if (across) {
        const Line line { sourceBounds.left() - bounds.left(), sourceBounds.right() - bounds.left(), bounds.width() };
        const int top = std::max(sourceBounds.top(), bounds.top()), bottom = std::min(sourceBounds.bottom(), bounds.bottom());
        if (top < bottom)
            blurRows(across, addressOf<Pixel>(source, 0, top - sourceBounds.top()), sourceStride, addressOf<Pixel>(result, 0, top - bounds.top()), resultStride, bottom - top, line);
        if (down) {
            const int above = destinationBounds.top() - bounds.top();
            blurColumns(down, addressOf<Pixel>(result, 0, 0), resultStride, addressOf<Pixel>(result, 0, above), resultStride, bounds.width(), Line { -above, bounds.height() - above, destinationBounds.height() });
        }
    } else if (down) {
        const int left = std::max(sourceBounds.left(), bounds.left()), right = std::min(sourceBounds.right(), bounds.right());
        if (left < right)
            blurColumns(down, addressOf<Pixel>(source, left - sourceBounds.left(), 0), sourceStride, addressOf<Pixel>(result, left - bounds.left(), 0), resultStride, right - left, Line { sourceBounds.top() - bounds.top(), sourceBounds.bottom() - bounds.top(), bounds.height() });
    }

    result.setImmutable();
    return SkSpecialImages::MakeFromRaster(destinationBounds.makeOffset(-bounds.topLeft()), result, SkSurfaceProps { });
}

template<typename Pixel> class BlurAlgorithm final : public SkBlurEngine::Algorithm {
public:
    float maxSigma() const final { return maximumSigma; }
    // (Skia's image filters lay the other tile modes out themselves then.)
    bool supportsOnlyDecalTiling() const final { return true; }

    sk_sp<SkSpecialImage> blur(SkSize sigma, sk_sp<SkSpecialImage> input, const SkIRect& sourceBounds, SkTileMode tileMode, const SkIRect& destinationBounds) const final
    {
        SkBitmap source;
        if (!SkSpecialImages::AsBitmap(input.get(), &source))
            return nullptr;
        if (tileMode != SkTileMode::kDecal || !(std::max(sigma.width(), sigma.height()) <= maximumSigma))
            return SkBlurEngine::SkiaRasterBlurEngine()->findAlgorithm(sigma, source.colorType())->blur(sigma, std::move(input), sourceBounds, tileMode, destinationBounds);
        return blurred<Pixel>(sigma, source, sourceBounds, destinationBounds);
    }
};

class BlurEngine final : public SkBlurEngine {
public:
    const Algorithm* findAlgorithm(SkSize sigma, SkColorType colorType) const final
    {
        switch (colorType) {
        case kRGBA_8888_SkColorType:
        case kBGRA_8888_SkColorType:
            return &m_color;
        case kAlpha_8_SkColorType:
            return &m_alpha;
        default:
            return SkiaRasterBlurEngine()->findAlgorithm(sigma, colorType);
        }
    }

private:
    BlurAlgorithm<uint32_t> m_color;
    BlurAlgorithm<uint8_t> m_alpha;
};

} // namespace

} // namespace WebCore

const SkBlurEngine* SkBlurEngine::GetRasterBlurEngine()
{
    static const WebCore::BlurEngine engine;
    return &engine;
}

#endif // USE(SKIA)

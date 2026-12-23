// Skia's raster blur for the port (PORT.md, "Compositing"): the shadows,
// the blur filters and the backdrops of a page. Skia's (SkBlurEngine.cpp)
// approximates a Gaussian by three boxes, or below a sigma of 2 takes the
// Gaussian itself, each line on its own, four channels a pixel in SkVx's
// vectors. Those are arrays in our build (projects/webkit/skia.mlx: mlx-cc
// has no vector registers), each lane of each operation a call: 184 ns a
// pixel at a sigma of 6, a third of the painting of a page with shadows.
//
// Here the same sums are in whole words, two channels each, and the lines
// of the second pass are copied out of the picture sixteen columns at a
// time (a column's pixels are a row apart: a cache line each). A line
// equal to the one before it is copied rather than blurred again: most
// lines of a box's shadow. The pixels are Skia's, bit for bit
// (tests/skia/check.sh compares them); what is not covered here (other
// pixel formats, a sigma above 135) goes to Skia's own engine.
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
#include <algorithm>
#include <cmath>
#include <cstring>
#include <memory>
#include <type_traits>
#include <utility>

namespace WebCore {

namespace {

// The largest sigma whose sums fit 32 bits a channel (SkBlurEngine.cpp's
// ThreeBoxApproxPass), and the smallest blurred by boxes.
static constexpr float maximumSigma = 135;
static constexpr float boxSigma = 2;

// A Gaussian's weights in fixed point: a channel times one, and the sum of
// a line's (255 at most), fit 32 bits. Skia's are floats. The two sums
// differ by less than a thousandth: 13 weights each rounded to 2^-23 times
// 255 at most here, and there as many products and sums rounded to 24
// bits. So they round to the same channel, unless the sum is that close to
// halfway between two: isExactWord() says for all channels of a word
// (LANES: one in each) that they are a 512th or more away.
static constexpr int weightBits = 23;
static constexpr uint64_t weightHalf = 1 << (weightBits - 1);

template<uint64_t lanes> static inline bool isExactWord(uint64_t word)
{
    constexpr uint64_t one = 1 << weightBits, margin = one / 512;
    uint64_t fraction = (word + (weightHalf + margin) * lanes) & ((one - 1) * lanes);
    return !(~(fraction + (one - 2 * margin) * lanes) & one * lanes);
}

// A pixel's channels, each in 32 bits of its own: of a colour the even
// ones and the odd ones, a word each.
struct ColorSums {
    uint64_t even { 0 };
    uint64_t odd { 0 };

    ColorSums() = default;
    explicit ColorSums(uint32_t pixel)
        : even((pixel & 0xFF) | static_cast<uint64_t>(pixel & 0xFF0000) << 16)
        , odd((pixel >> 8 & 0xFF) | static_cast<uint64_t>(pixel >> 24) << 32)
    {
    }
    void operator+=(const ColorSums& other) { even += other.even; odd += other.odd; }
    void operator-=(const ColorSums& other) { even -= other.even; odd -= other.odd; }

    // Three boxes' sums of a line start with half of what they are divided
    // by, for rounding (Skia's ScaledDividerU32: FACTOR is 2^32 / DIVISOR).
    static ColorSums start(uint32_t divisor)
    {
        ColorSums sums;
        sums.even = sums.odd = static_cast<uint64_t>((divisor + 1) / 2) * 0x100000001;
        return sums;
    }
    uint32_t divided(uint64_t factor) const
    {
        return static_cast<uint32_t>((static_cast<uint32_t>(even) * factor) >> 32)
            | static_cast<uint32_t>((static_cast<uint32_t>(odd) * factor) >> 32) << 8
            | static_cast<uint32_t>(((even >> 32) * factor) >> 32) << 16
            | static_cast<uint32_t>(((odd >> 32) * factor) >> 32) << 24;
    }

    // A Gaussian's sums: the channels in Weight's fixed point.
    void add(const ColorSums& pixels, uint64_t weight) { even += pixels.even * weight; odd += pixels.odd * weight; }
    bool isExact() const { return isExactWord<0x100000001>(even) & isExactWord<0x100000001>(odd); }
    uint32_t rounded() const
    {
        return static_cast<uint32_t>(roundedWord(even) | roundedWord(odd) << 8);
    }

private:
    static uint64_t roundedWord(uint64_t word)
    {
        word = (word + weightHalf * 0x100000001) >> weightBits;
        return (word & 0xFF) | (word >> 16 & 0xFF0000);
    }
};

// The same of a pixel that is alpha alone. (Skia rounds these after the
// division, not before it.)
struct AlphaSums {
    uint64_t alpha { 0 };

    AlphaSums() = default;
    explicit AlphaSums(uint8_t pixel)
        : alpha(pixel)
    {
    }
    void operator+=(const AlphaSums& other) { alpha += other.alpha; }
    void operator-=(const AlphaSums& other) { alpha -= other.alpha; }

    static AlphaSums start(uint32_t) { return { }; }
    uint8_t divided(uint64_t factor) const { return static_cast<uint8_t>((alpha * factor + 0x80000000) >> 32); }

    void add(const AlphaSums& pixels, uint64_t weight) { alpha += pixels.alpha * weight; }
    bool isExact() const { return isExactWord<1>(alpha); }
    uint8_t rounded() const { return static_cast<uint8_t>((alpha + weightHalf) >> weightBits); }
};

template<typename Pixel> using Sums = std::conditional_t<sizeof(Pixel) == 1, AlphaSums, ColorSums>;

// One line of an image blurred: its pixels are those LEFT to RIGHT (not
// included) of the line written, which has COUNT; all others are
// transparent. (LEFT may be negative, RIGHT beyond COUNT.)
struct Line {
    int left;
    int right;
    int count;
};

// The three boxes that approximate a Gaussian (the filter-effects
// specification's feGaussianBlur): each as wide as WINDOW, for an even one
// the first two half a pixel to each side and the last a pixel wider.
template<typename Pixel> class Boxes {
public:
    explicit Boxes(int window)
        : m_even(!(window & 1))
        , m_border(m_even ? 3 * (window / 2) - 1 : 3 * ((window - 1) / 2))
        , m_stepCount(m_even ? window : window - 1)
        , m_divisor(window * window * (m_even ? window + 1 : window))
        , m_factor(static_cast<uint32_t>(std::round((1.0 / m_divisor) * 4294967296.0)))
        , m_steps(new Step[m_stepCount])
    {
    }

    void blur(const Pixel* source, Pixel* destination, Line line) const
    {
        const int border = m_border, stepCount = m_stepCount;
        const uint64_t factor = m_factor;
        Step* const steps = m_steps.get();
        memset(static_cast<void*>(steps), 0, stepCount * sizeof(Step));
        Sums<Pixel> first, second, third = Sums<Pixel>::start(m_divisor);
        // (The first pixel written that sees one of the source.)
        int i = std::min(line.left - border, line.count);
        for (int before = 0; before < i; ++before)
            destination[before] = 0;
        int at = 0;
        for (; i < line.count; ++i) {
            Sums<Pixel> pixel(static_cast<Pixel>(i + border < line.right ? source[i + border - line.left] : 0));
            first += pixel;
            second += first;
            third += second;
            if (i >= 0)
                destination[i] = third.divided(factor);
            // (Of an even window the last box alone reaches a step further
            // back.)
            int next = at + 1 == stepCount ? 0 : at + 1;
            Step& oldest = steps[at];
            const Step& leaving = steps[m_even ? next : at];
            third -= oldest.second;
            oldest.second = second;
            second -= leaving.first;
            Sums<Pixel> firstBefore = first;
            first -= leaving.pixel;
            oldest.first = firstBefore;
            oldest.pixel = pixel;
            at = next;
        }
    }

private:
    // What a step keeps for the one a window later, which takes it out of
    // the sums again: the pixel and the first two sums.
    struct Step {
        Sums<Pixel> pixel;
        Sums<Pixel> first;
        Sums<Pixel> second;
    };

    bool m_even;
    int m_border;
    int m_stepCount;
    uint32_t m_divisor;
    uint32_t m_factor;
    std::unique_ptr<Step[]> m_steps;
};

// The Gaussian of a sigma below 2: 13 pixels wide at most.
template<typename Pixel> class Gaussian {
public:
    // (For lines of COUNT pixels.)
    Gaussian(float sigma, int count)
        : m_radius(SkBlurEngine::SigmaToRadius(sigma))
        , m_line(new Sums<Pixel>[count + 2 * m_radius])
    {
        SkShaderBlurAlgorithm::Compute1DBlurKernel(sigma, m_radius, { m_kernel, static_cast<size_t>(2 * m_radius + 1) });
        // (It is symmetric: the middle's weight, then those beside it.)
        for (int i = 0; i <= m_radius; ++i)
            m_weights[i] = static_cast<uint32_t>(m_kernel[m_radius + i] * (1 << weightBits) + 0.5f);
    }

    void blur(const Pixel* source, Pixel* destination, Line line) const
    {
        const int radius = m_radius;
        Sums<Pixel>* const pixels = m_line.get() + radius;
        for (int i = -radius; i < line.count + radius; ++i)
            pixels[i] = Sums<Pixel>(static_cast<Pixel>(i >= line.left && i < line.right ? source[i - line.left] : 0));
        for (int i = 0; i < line.count; ++i) {
            Sums<Pixel> sum;
            sum.add(pixels[i], m_weights[0]);
            for (int j = 1; j <= radius; ++j) {
                Sums<Pixel> both = pixels[i - j];
                both += pixels[i + j];
                sum.add(both, m_weights[j]);
            }
            destination[i] = sum.isExact() ? sum.rounded() : inFloats(source, i, line);
        }
    }

private:
    // Pixel I in Skia's floats and in its order (GaussianPass's convolve).
    Pixel inFloats(const Pixel* source, int i, Line line) const
    {
        Pixel result = 0;
        for (unsigned shift = 0; shift < 8 * sizeof(Pixel); shift += 8) {
            float sum = 0;
            for (int j = -m_radius; j <= m_radius; ++j) {
                Pixel pixel = i + j >= line.left && i + j < line.right ? source[i + j - line.left] : 0;
                sum += static_cast<float>(pixel >> shift & 0xFF) * (1 / 255.0f) * m_kernel[m_radius + j];
            }
            result |= static_cast<Pixel>(static_cast<uint8_t>(std::clamp(sum * 255.0f + 0.5f, 0.0f, 255.0f))) << shift;
        }
        return result;
    }

    static constexpr int maximumRadius = 6;
    int m_radius;
    float m_kernel[2 * maximumRadius + 1];
    uint32_t m_weights[maximumRadius + 1];
    std::unique_ptr<Sums<Pixel>[]> m_line;
};

// The blur of one axis: the boxes, the Gaussian, or none.
template<typename Pixel> class Pass {
public:
    Pass(float sigma, int count)
    {
        if (sigma >= boxSigma)
            m_boxes = std::make_unique<Boxes<Pixel>>(boxWindow(sigma));
        else if (SkBlurEngine::SigmaToRadius(sigma))
            m_gaussian = std::make_unique<Gaussian<Pixel>>(sigma, count);
    }

    explicit operator bool() const { return m_boxes || m_gaussian; }

    void blur(const Pixel* source, Pixel* destination, Line line) const
    {
        if (m_boxes)
            m_boxes->blur(source, destination, line);
        else
            m_gaussian->blur(source, destination, line);
    }

private:
    static int boxWindow(float sigma)
    {
        // (Skia's A8Pass computes it in doubles.)
        if constexpr (sizeof(Pixel) == 1)
            return static_cast<int>(std::floor(sigma * 3 * std::sqrt(2 * SK_DoublePI) / 4 + 0.5));
        return SkBlurEngine::BoxBlurWindow(sigma);
    }

    std::unique_ptr<Boxes<Pixel>> m_boxes;
    std::unique_ptr<Gaussian<Pixel>> m_gaussian;
};

template<typename Pixel> static Pixel* addressOf(const SkBitmap& bitmap, int x, int y)
{
    return static_cast<Pixel*>(bitmap.getAddr(x, y));
}

// The columns of the second pass: those from LEFT to RIGHT (not included)
// of SOURCE, whose rows LINE says, into the ones of DESTINATION from its
// row TOP. The two may be one bitmap, the rows written then below those
// they are blurred from.
template<typename Pixel> static void blurColumns(const Pass<Pixel>& pass, const SkBitmap& source, int sourceLeft, const SkBitmap& destination, int destinationLeft, int top, int columns, Line line)
{
    constexpr int together = 16;
    const int rows = line.right - line.left;
    std::unique_ptr<Pixel[]> storage(new Pixel[(together + 1) * static_cast<size_t>(rows + line.count)]);
    // (Each block's last column stays for the next one's first: line 0.)
    auto sourceLine = [&](int i) { return storage.get() + i * static_cast<size_t>(rows); };
    auto blurredLine = [&](int i) { return sourceLine(together + 1) + i * static_cast<size_t>(line.count); };
    const size_t sourceStride = source.rowBytesAsPixels(), destinationStride = destination.rowBytesAsPixels();
    for (int column = 0; column < columns; column += together) {
        const int width = std::min(together, columns - column);
        const Pixel* from = addressOf<Pixel>(source, sourceLeft + column, 0);
        for (int y = 0; y < rows; ++y, from += sourceStride) {
            Pixel* to = sourceLine(1) + y;
            for (int x = 0; x < width; ++x, to += rows)
                *to = from[x];
        }
        for (int x = 1; x <= width; ++x) {
            if ((column || x > 1) && !memcmp(sourceLine(x), sourceLine(x - 1), rows * sizeof(Pixel)))
                memcpy(blurredLine(x), blurredLine(x - 1), line.count * sizeof(Pixel));
            else
                pass.blur(sourceLine(x), blurredLine(x), line);
        }
        Pixel* to = addressOf<Pixel>(destination, destinationLeft + column, top);
        for (int y = 0; y < line.count; ++y, to += destinationStride) {
            const Pixel* blurred = blurredLine(1) + y;
            for (int x = 0; x < width; ++x, blurred += line.count)
                to[x] = *blurred;
        }
        memcpy(sourceLine(0), sourceLine(width), rows * sizeof(Pixel));
        memcpy(blurredLine(0), blurredLine(width), line.count * sizeof(Pixel));
    }
}

// Skia's eval_blur_passes(): the rows of SOURCE, whose bounds are
// SOURCEBOUNDS, blurred into a bitmap of DESTINATIONBOUNDS and as many
// rows more above and below as the columns' blur reaches, then its columns
// in place. The image is the rows within DESTINATIONBOUNDS.
template<typename Pixel> static sk_sp<SkSpecialImage> blurred(SkSize sigma, const SkBitmap& source, const SkIRect& sourceBounds, const SkIRect& destinationBounds)
{
    SkIRect bounds = destinationBounds;
    Pass<Pixel> across(sigma.width(), destinationBounds.width());
    Pass<Pixel> down(sigma.height(), destinationBounds.height());
    if (across)
        bounds.outset(0, SkBlurEngine::SigmaToRadius(sigma.height()));

    SkBitmap result;
    if (!result.tryAllocPixels(source.info().makeWH(bounds.width(), bounds.height())))
        return nullptr;
    result.eraseColor(SK_ColorTRANSPARENT);

    if (across) {
        const Line line { sourceBounds.left() - bounds.left(), sourceBounds.right() - bounds.left(), bounds.width() };
        const int top = std::max(sourceBounds.top(), bounds.top()), bottom = std::min(sourceBounds.bottom(), bounds.bottom());
        const Pixel* previous = nullptr;
        for (int y = top; y < bottom; ++y) {
            const Pixel* from = addressOf<Pixel>(source, 0, y - sourceBounds.top());
            Pixel* to = addressOf<Pixel>(result, 0, y - bounds.top());
            if (previous && !memcmp(from, previous, sourceBounds.width() * sizeof(Pixel)))
                memcpy(to, to - result.rowBytesAsPixels(), bounds.width() * sizeof(Pixel));
            else
                across.blur(from, to, line);
            previous = from;
        }
        if (down) {
            const int above = destinationBounds.top() - bounds.top();
            blurColumns(down, result, 0, result, 0, above, bounds.width(), Line { -above, bounds.height() - above, destinationBounds.height() });
        }
    } else if (down) {
        const int left = std::max(sourceBounds.left(), bounds.left()), right = std::min(sourceBounds.right(), bounds.right());
        if (left < right)
            blurColumns(down, source, left - sourceBounds.left(), result, left - bounds.left(), 0, right - left, Line { sourceBounds.top() - bounds.top(), sourceBounds.bottom() - bounds.top(), bounds.height() });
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

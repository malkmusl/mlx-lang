// WebKit's GraphicsContext.cpp (platform/graphics), compiled as it is,
// with a word said before each image it draws while a page is recorded that
// is to be painted dark (MlxDarkGround.h): a note in the recording round
// what is drawn, so that the pass over it knows an SVG image's shapes for
// one picture, a canvas for a canvas and a video's frame for a video. The
// recording itself shows neither: an SVG image is its shapes, a canvas is
// another image each time.
//
// `image.draw(*this, ...)` becomes `image.draw(MlxDarkNoted(*this, image,
// ...), ...)`: an object that lives as long as the call. On a page that is
// not painted dark that is one comparison.
// lists/webcore-mlx-skipped.txt keeps the file out of the unified sources.
#include "config.h"

// What GraphicsContext.cpp includes, before the macros below.
#include "GraphicsContext.h"
#include "BidiResolver.h"
#include "DisplayList.h"
#include "Filter.h"
#include "FilterImage.h"
#include "FloatRoundedRect.h"
#include "Gradient.h"
#include "ImageBuffer.h"
#include "ImageOrientation.h"
#include "IntRect.h"
#include "LayoutRoundedRect.h"
#include "SystemImage.h"
#include "TextRunIterator.h"
#include "VideoFrame.h"
#include <wtf/MathExtras.h>
#include <wtf/TZoneMallocInlines.h>
#include <wtf/text/TextStream.h>

#include "GraphicsContextSkia.h"
#include "MlxDarkGround.h"
#include "MlxDarkImages.h"
#include "MlxDarkPixels.h"
#include "SVGImage.h"
#include <wtf/HashFunctions.h>
#include <wtf/text/StringHash.h>

// (Which SVG image an SVGImageForContainer shows, it tells nobody.)
#define private public
#include "SVGImageForContainer.h"
#undef private

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkCanvas.h>
#include <skia/core/SkPixmap.h>
#include <skia/core/SkSurface.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

// The SVG image's identity: its document, the part of it that is asked for
// and its shape, whatever its size and however many elements show it.
static uint64_t vectorImageKey(Image& image)
{
    const Image* document = &image;
    unsigned part = 0;
    if (auto* shown = dynamicDowncast<SVGImageForContainer>(image)) {
        document = shown->m_image.get();
        if (!document)
            return 0;
        part = shown->m_initialFragmentURL.string().hash();
    }
    auto size = image.size();
    if (size.isEmpty())
        return 0;
    unsigned shape = static_cast<unsigned>(size.width() / size.height() * 64);
    unsigned length = document->data() ? static_cast<unsigned>(document->data()->size()) : 0;
    uint64_t key = pairIntHash(computeHash(reinterpret_cast<uintptr_t>(document), reinterpret_cast<uintptr_t>(document->data())), length);
    return key << 30 ^ pairIntHash(part, shape);
}

// The id under which the image is remembered: looked at in a small
// rendering when it is new. (Its natural size, no less than 64 and no more
// than 256 pixels: line icons are thin, sheets of them are large.)
static uint64_t noteOfVectorImage(Image& image)
{
    uint64_t key = vectorImageKey(image);
    if (!key)
        return 0;
    if (uint64_t known = mlxDarkVectorImageKnown(key))
        return known;
    auto size = image.size();
    float larger = std::max(size.width(), size.height());
    float scale = std::clamp(larger, 64.f, 256.f) / larger;
    IntSize pixels { std::max(1, static_cast<int>(size.width() * scale)), std::max(1, static_cast<int>(size.height() * scale)) };
    auto surface = SkSurfaces::Raster(SkImageInfo::MakeN32Premul(pixels.width(), pixels.height()));
    if (!surface)
        return 0;
    // (Not noted itself.)
    const auto* canvas = mlxDarkCanvas();
    mlxSetDarkCanvas(nullptr);
    {
        GraphicsContextSkia context(*surface->getCanvas(), RenderingMode::Unaccelerated, RenderingPurpose::Unspecified);
        context.drawImage(image, FloatRect { { }, pixels }, FloatRect { { }, size });
    }
    mlxSetDarkCanvas(canvas);
    SkPixmap map;
    if (!surface->peekPixels(&map))
        return 0;
    return mlxDarkRememberVectorImage(key, { static_cast<const uint32_t*>(map.addr()), map.width(), map.height(), static_cast<int>(map.rowBytes() / 4) });
}

// What `image` is where GraphicsContext.cpp has none: a control's part, a
// system image.
struct MlxNoImage { };
static MlxNoImage image;

class MlxDarkNoted {
    WTF_FORBID_HEAP_ALLOCATION;
public:
    template<typename Destination>
    MlxDarkNoted(GraphicsContext& context, MlxNoImage&, const Destination&)
        : m_context(context)
    {
    }
    template<typename Shown>
    MlxDarkNoted(GraphicsContext& context, Shown& shown, const FloatRect& destination)
        : m_context(context)
    {
        if (!mlxDarkCanvas()) [[likely]]
            return;
        if (!context.hasPlatformContext() || context.platformContext() != mlxDarkCanvas())
            return;
        note(shown, destination);
    }
    MlxDarkNoted(const MlxDarkNoted&) = delete;
    ~MlxDarkNoted()
    {
        if (m_noted)
            mlxDarkNoteEnd(*m_context.platformContext());
    }
    operator GraphicsContext&() const { return m_context; }

private:
    void note(Image& image, const FloatRect& destination)
    {
        if (image.drawsSVGImage()) {
            if (uint64_t id = noteOfVectorImage(image))
                begin(destination, MlxDarkNote::VectorImage, id);
        } else if (image.isAnimated())
            begin(destination, MlxDarkNote::Canvas, reinterpret_cast<uintptr_t>(&image) >> 3);
    }
    void note(ImageBuffer& image, const FloatRect& destination)
    {
        // (One of a view transition's pictures: MlxDarkSnapshot made it dark.)
        bool taken = image.renderingPurpose() == RenderingPurpose::Snapshot;
        begin(destination, taken ? MlxDarkNote::Taken : MlxDarkNote::Canvas, image.renderingResourceIdentifier().toUInt64() | 1ull << 61);
    }
    void note(RefPtr<NativeImage>&, const FloatRect& destination) { begin(destination, MlxDarkNote::Video, 0); }
    void note(RefPtr<ImageBuffer>&, const FloatRect&) { }

    void begin(const FloatRect& destination, MlxDarkNote note, uint64_t id)
    {
        m_noted = true;
        mlxDarkNoteBegin(*m_context.platformContext(), destination, note, id);
    }

    GraphicsContext& m_context;
    bool m_noted { false };
};

#define draw(context, destination, ...) draw(MlxDarkNoted(context, image, destination), destination __VA_OPT__(, ) __VA_ARGS__)
#define drawTiled(context, destination, ...) drawTiled(MlxDarkNoted(context, image, destination), destination, __VA_ARGS__)
#define drawNativeImage(shown, destination, ...) (void)MlxDarkNoted(*this, image, destination), drawNativeImage(shown, destination, __VA_ARGS__)

} // namespace WebCore

#include "platform/graphics/GraphicsContext.cpp"

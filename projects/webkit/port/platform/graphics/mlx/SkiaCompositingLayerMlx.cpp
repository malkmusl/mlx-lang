// WebKit's SkiaCompositingLayer (the CPU's compositor: MlxLayerTreeHost
// paints its layer tree into the frame with Skia raster), compiled as it
// is, on the CPU. Its intermediate surfaces (a filter's, a backdrop
// filter's, an opacity group's or a blend mode's where children overlap,
// a mask's) are Ganesh render targets of the shared display's
// GrDirectContext, which the CPU's compositor has none of
// (PlatformDisplay::sharedDisplay() aborted: any page with a blur, a
// drop shadow, a backdrop filter, overlapping children under an opacity
// or a mix-blend-mode crashed, YouTube's among them). Here the file finds
// a display of its own whose context is the CPU: its surfaces are raster
// surfaces, a filter runs on Skia's raster filters, its flushes do
// nothing (the GPU's compositor is TextureMapper's, which this file is
// not part of). A filter's result is kept while its source does not
// change (MlxFilterResults). lists/webcore-mlx-skipped.txt keeps the
// file out of the unified sources.

#include "config.h"

// What SkiaCompositingLayer.cpp includes, first: `PlatformDisplay` below
// names the file's display only in its own code.
#include "SkiaCompositingLayer.h"
#include "BitmapTexture.h"
#include "CoordinatedAnimatedBackingStoreClient.h"
#include "CoordinatedImageBackingStore.h"
#include "CoordinatedPlatformLayerBuffer.h"
#include "CoordinatedPlatformLayerBufferHolePunch.h"
#include "CoordinatedTileBuffer.h"
#include "FilterOperations.h"
#include "FontCache.h"
#include "PlatformDisplay.h"
#include "Region.h"
#include "port/embed/MlxLayerTreeHost.h"
#include "SkiaBackingStore.h"
#include "SkiaCompositingLayerFilters.h"
#include "SkiaCompositingLayerOverlapRegions.h"
#include "SkiaDamageRegion.h"
#include "SkiaUtilities.h"
#include <wtf/Scope.h>
#include <wtf/SetForScope.h>
#include <wtf/TZoneMallocInlines.h>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkData.h>
#include <skia/core/SkFont.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkPathBuilder.h>
#include <skia/core/SkPixmap.h>
#include <skia/core/SkRRect.h>
#include <skia/core/SkSurface.h>
#include <skia/effects/SkImageFilters.h>
#include <skia/gpu/ganesh/GrBackendSurface.h>
#include <skia/gpu/ganesh/SkImageGanesh.h>
#include <skia/gpu/ganesh/SkSurfaceGanesh.h>
#include <skia/gpu/ganesh/gl/GrGLBackendSurface.h>
#include <skia/gpu/ganesh/gl/GrGLDirectContext.h>
#include <skia/utils/SkNoDrawCanvas.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

// The CPU as the layers' context: what SkiaCompositingLayer.cpp asks of a
// GrDirectContext.
class MlxRasterCompositingContext {
public:
    // A filter's surface stays below half of it (maxFilterSurfaceSize()):
    // 4096 pixels a side, 64 MiB.
    int maxTextureSize() const { return 8192; }
    void flush() { }
    void flushAndSubmit(SkSurface*, GrSyncCpu) { }
};

class MlxRasterCompositingDisplay {
public:
    static MlxRasterCompositingDisplay& sharedDisplay()
    {
        static MlxRasterCompositingDisplay display;
        return display;
    }
    MlxRasterCompositingContext* skiaGrContext() { return &m_context; }

private:
    MlxRasterCompositingContext m_context;
};

// The results of a compositor's filters (its thread's: each host has one),
// each with what it was made of. SkiaCompositingLayer filters a backdrop
// whenever the frame's damage touches it, though mostly nothing under it
// changed: a caret or a spinner in a blurred dialog, the dialog's own
// text. A result is taken again when all that decides it is the same: the
// filter with its scale and place (flattened: blurs, shadows and colour
// matrices are plain values, and the filter is made anew each frame), the
// source's size, the part filtered, the part wanted, and the source's
// pixels, compared one by one. So what is under a backdrop is still
// painted (and what was made of it composited): the layers' versions and
// damage do not say that it is the same, for that is any number of layers
// with transforms, scrolls and animations of their own, and the frame's
// damage does not tell what lies under the backdrop from what is on it.
class MlxFilterResults {
public:
    static MlxFilterResults& ofThread()
    {
        if (!s_results)
            s_results = new MlxFilterResults;
        return *s_results;
    }

    static void forget()
    {
        delete std::exchange(s_results, nullptr);
    }

    void beginFrame()
    {
        ++m_frame;
        m_place = 0;
    }

    sk_sp<SkImage> filter(sk_sp<SkImage>&& source, const SkImageFilter* filter, const SkIRect& subset, const SkIRect& clipBounds, SkIRect* outSubset, SkIPoint* offset)
    {
        SkPixmap pixels;
        auto values = filter && source && source->peekPixels(&pixels) ? filter->serialize() : nullptr;
        if (!values)
            return SkImages::MakeWithFilter(WTF::move(source), filter, subset, clipBounds, outSubset, offset);

        // Of the same filter and sizes with other pixels, one not used in
        // this frame yet is most likely this one's of the frame before,
        // which goes: the one filtered at the same place in the frame's
        // order, when there is one (of a grid of equal cards, not the
        // next card's), else the oldest.
        unsigned place = m_place++;
        std::optional<size_t> replaced;
        for (size_t i = 0; i < m_kept.size(); ++i) {
            auto& kept = m_kept[i];
            if (kept.subset != subset || kept.clipBounds != clipBounds || kept.source->imageInfo() != source->imageInfo() || !kept.values->equals(values.get()))
                continue;
            if (samePixels(kept.source.get(), pixels)) {
                kept.frame = m_frame;
                kept.place = place;
                *outSubset = kept.outSubset;
                *offset = kept.offset;
                return kept.result;
            }
            if (kept.frame == m_frame)
                continue;
            if (!replaced || (m_kept[*replaced].place != place && (kept.place == place || kept.frame < m_kept[*replaced].frame)))
                replaced = i;
        }
        if (replaced)
            remove(*replaced);

        auto result = SkImages::MakeWithFilter(source, filter, subset, clipBounds, outSubset, offset);
        if (!result)
            return nullptr;
        size_t bytes = source->imageInfo().computeMinByteSize() + result->imageInfo().computeMinByteSize();
        if (bytes > maximumBytes)
            return result;
        while (m_bytes + bytes > maximumBytes || m_kept.size() >= maximumCount) {
            size_t oldest = 0;
            for (size_t i = 1; i < m_kept.size(); ++i) {
                if (m_kept[i].frame < m_kept[oldest].frame)
                    oldest = i;
            }
            // (Of more filters than fit, the same ones stay kept: were the
            // oldest to go, it would be the one that comes next.)
            if (m_kept[oldest].frame + 1 >= m_frame)
                return result;
            remove(oldest);
        }
        m_bytes += bytes;
        m_kept.append({ WTF::move(values), subset, clipBounds, WTF::move(source), result, *outSubset, *offset, bytes, m_frame, place });
        return result;
    }

private:
    // (Two backdrops of a 2560x1440 view's size do not fit; one does.)
    static constexpr size_t maximumBytes = 48 * MB;
    static constexpr size_t maximumCount = 64;

    struct Kept {
        sk_sp<SkData> values;
        SkIRect subset;
        SkIRect clipBounds;
        sk_sp<SkImage> source;
        sk_sp<SkImage> result;
        SkIRect outSubset;
        SkIPoint offset;
        size_t bytes;
        // (The last frame it was used in, and as which of its filters.)
        uint64_t frame;
        unsigned place;
    };

    static bool samePixels(const SkImage* kept, const SkPixmap& pixels)
    {
        SkPixmap keptPixels;
        if (!kept->peekPixels(&keptPixels))
            return false;
        for (int y = 0; y < pixels.height(); ++y) {
            if (memcmp(keptPixels.addr(0, y), pixels.addr(0, y), pixels.info().minRowBytes()))
                return false;
        }
        return true;
    }

    void remove(size_t index)
    {
        m_bytes -= m_kept[index].bytes;
        m_kept.removeAt(index);
    }

    Vector<Kept> m_kept;
    size_t m_bytes { 0 };
    uint64_t m_frame { 0 };
    unsigned m_place { 0 };
    static thread_local MlxFilterResults* s_results;
};

thread_local MlxFilterResults* MlxFilterResults::s_results;

void mlxBeginFilterFrame()
{
    MlxFilterResults::ofThread().beginFrame();
}

void mlxForgetFilterResults()
{
    MlxFilterResults::forget();
}

} // namespace WebCore

// A render target of the CPU's context: a raster surface, in Skia's own
// order of the channels (not the RGBA that the GPU is asked for): only
// that is drawn by its blitters, any other is converted at every use, and
// for the card's canvas (MlxCardCanvas.cpp) before it goes up.
namespace SkSurfaces {
static sk_sp<SkSurface> RenderTarget(WebCore::MlxRasterCompositingContext*, skgpu::Budgeted, const SkImageInfo& imageInfo, int, GrSurfaceOrigin, const SkSurfaceProps* surfaceProps)
{
    return Raster(imageInfo.makeColorType(kN32_SkColorType), surfaceProps);
}
}

// A filter on the CPU's context: Skia's raster filters, or what they made
// of the same before.
namespace SkImages {
static sk_sp<SkImage> MakeWithFilter(WebCore::MlxRasterCompositingContext*, sk_sp<SkImage> source, const SkImageFilter* filter, const SkIRect& subset, const SkIRect& clipBounds, SkIRect* outSubset, SkIPoint* offset)
{
    return WebCore::MlxFilterResults::ofThread().filter(WTF::move(source), filter, subset, clipBounds, outSubset, offset);
}
}

#define PlatformDisplay MlxRasterCompositingDisplay
#include "platform/graphics/skia/SkiaCompositingLayer.cpp"
#undef PlatformDisplay

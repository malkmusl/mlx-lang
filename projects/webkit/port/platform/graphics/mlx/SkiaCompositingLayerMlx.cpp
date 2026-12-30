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
// change (MlxFilterResults), and the surfaces' memory goes from one frame
// to the next (MlxSurfaceMemory). lists/webcore-mlx-skipped.txt keeps the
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
#include "src/core/SkImageFilterCache.h"
#include "src/image/SkSurface_Raster.h"
#include <wtf/FastMalloc.h>
#include <wtf/Lock.h>
#include <wtf/MonotonicTime.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/Scope.h>
#include <wtf/SetForScope.h>
#include <wtf/TZoneMallocInlines.h>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkData.h>
#include <skia/core/SkFont.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkPathBuilder.h>
#include <skia/core/SkPixelRef.h>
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

// The memory of the intermediate surfaces, used again. A frosted bar over
// a page that moves has a new surface for every frame, and Skia's own
// raster surfaces fetch their memory new from the system each time and
// clear it (page by page, the first touch of each) before SkiaCompositingLayer
// clears it itself: a quarter to two fifths of what composing such a page
// cost. A block goes back when its surface and every image of it are gone,
// on whatever thread, and is taken for the next surface that fits it well;
// one that nobody took for two seconds goes back to the heap.
class MlxSurfaceMemory {
public:
    static MlxSurfaceMemory& shared()
    {
        static LazyNeverDestroyed<MlxSurfaceMemory> memory;
        static std::once_flag once;
        std::call_once(once, [] {
            memory.construct();
        });
        return memory;
    }

    // A raster surface whose pixels are what they were before: the caller
    // clears it (all three of SkiaCompositingLayer's do). Nullptr for one
    // too small, too large or not to be had: Skia's own then.
    sk_sp<SkSurface> surface(const SkImageInfo& info, const SkSurfaceProps* props)
    {
        size_t size = info.isEmpty() ? 0 : info.computeMinByteSize();
        if (SkImageInfo::ByteSizeOverflowed(size) || size < minimumBytes || size > maximumBytes)
            return nullptr;
        size_t capacity = size;
        void* pixels = take(capacity);
        if (!pixels)
            return nullptr;

        struct Pixels final : public SkPixelRef {
            Pixels(const SkImageInfo& info, void* pixels, size_t capacity)
                : SkPixelRef(info.width(), info.height(), pixels, info.minRowBytes())
                , m_capacity(capacity)
            {
            }
            ~Pixels() override { MlxSurfaceMemory::shared().giveBack(pixels(), m_capacity); }
            size_t m_capacity;
        };
        return sk_make_sp<SkSurface_Raster>(info, sk_sp<SkPixelRef>(new Pixels(info, pixels, capacity)), props);
    }

    // (With each frame: what was not needed for a while goes.)
    void beginFrame()
    {
        release(MonotonicTime::now() - 2_s);
    }

    void forget()
    {
        release(MonotonicTime::infinity());
    }

private:
    static constexpr size_t minimumBytes = 64 * KB;
    static constexpr size_t maximumBytes = 24 * MB;
    static constexpr size_t maximumCount = 4;

    struct Block {
        void* pixels;
        size_t capacity;
        MonotonicTime since;
    };

    // CAPACITY: the bytes needed, then those of the block given.
    void* take(size_t& capacity)
    {
        {
            Locker locker { m_lock };
            std::optional<size_t> best;
            for (size_t i = 0; i < m_blocks.size(); ++i) {
                size_t has = m_blocks[i].capacity;
                if (has >= capacity && has / 2 <= capacity && (!best || has < m_blocks[*best].capacity))
                    best = i;
            }
            if (best) {
                auto block = m_blocks[*best];
                m_blocks.removeAt(*best);
                m_bytes -= block.capacity;
                capacity = block.capacity;
                return block.pixels;
            }
        }
        capacity = roundUpToMultipleOf<minimumBytes>(capacity);
        void* pixels = nullptr;
        return tryFastMalloc(capacity).getValue(pixels) ? pixels : nullptr;
    }

    void giveBack(void* pixels, size_t capacity)
    {
        {
            Locker locker { m_lock };
            if (m_blocks.size() < maximumCount && m_bytes + capacity <= maximumBytes) {
                m_blocks.append({ pixels, capacity, MonotonicTime::now() });
                m_bytes += capacity;
                return;
            }
        }
        fastFree(pixels);
    }

    // Those that lie unused since BEFORE or longer.
    void release(MonotonicTime before)
    {
        Vector<void*, maximumCount> gone;
        {
            Locker locker { m_lock };
            m_blocks.removeAllMatching([&](auto& block) {
                if (block.since > before)
                    return false;
                m_bytes -= block.capacity;
                gone.append(block.pixels);
                return true;
            });
        }
        for (auto* pixels : gone)
            fastFree(pixels);
    }

    Lock m_lock;
    Vector<Block, maximumCount> m_blocks WTF_GUARDED_BY_LOCK(m_lock);
    size_t m_bytes WTF_GUARDED_BY_LOCK(m_lock) { 0 };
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
            return run(WTF::move(source), filter, subset, clipBounds, outSubset, offset);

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

        auto result = run(source, filter, subset, clipBounds, outSubset, offset);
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
    // The filter run by Skia, which would remember the source and what came
    // of it: under the number of a picture that comes this once.
    static sk_sp<SkImage> run(sk_sp<SkImage> source, const SkImageFilter* filter, const SkIRect& subset, const SkIRect& clipBounds, SkIRect* outSubset, SkIPoint* offset)
    {
        auto result = SkImages::MakeWithFilter(WTF::move(source), filter, subset, clipBounds, outSubset, offset);
        if (auto remembered = SkImageFilterCache::Get(SkImageFilterCache::CreateIfNecessary::kNo))
            remembered->purge();
        return result;
    }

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
    MlxSurfaceMemory::shared().beginFrame();
}

void mlxForgetFilterResults()
{
    MlxFilterResults::forget();
    MlxSurfaceMemory::shared().forget();
}

} // namespace WebCore

// A render target of the CPU's context: a raster surface, not cleared, in
// Skia's own order of the channels (not the RGBA that the GPU is asked for):
// only that is drawn by its blitters, any other is converted at every use,
// and for the card's canvas (MlxCardCanvas.cpp) before it goes up. Its
// memory is that of a surface of the frame before, where one fits.
namespace SkSurfaces {
static sk_sp<SkSurface> RenderTarget(WebCore::MlxRasterCompositingContext*, skgpu::Budgeted, const SkImageInfo& imageInfo, int, GrSurfaceOrigin, const SkSurfaceProps* surfaceProps)
{
    auto info = imageInfo.makeColorType(kN32_SkColorType);
    if (auto surface = WebCore::MlxSurfaceMemory::shared().surface(info, surfaceProps))
        return surface;
    return Raster(info, surfaceProps);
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

// What lies behind a backdrop filter is painted into a surface of the
// filter's area: the backdrop root's layers up to the one with the filter.
// Every layer with a backdrop filter among them had its own painted in
// turn, whether it lies in that area or not, and so on for each one before
// it: the walks doubled with every filter on a page (36 frosted boxes side
// by side: a frame that never ended), and in the frame itself each was
// painted anew wherever the damage was. So the surface a backdrop asks for
// is none when its canvas shows nothing of the backdrop (the clip, which
// the file has just set to the backdrop's area, is empty, or all of it is
// out of the frame's damage), and the file paints nothing for it.
//
// The file names the surface's origin where it asks for one, in three
// places: the name stands for the one asking here. A backdrop's is the one
// place with a canvas, a context and an alignment in the layer's own
// coordinates (a filtered layer's surface is aligned to the device, and is
// left alone: layers below it may be where the walk of a backdrop ends);
// where the file has none of these, they are the empty ones here.
namespace WebCore {
struct MlxNotThere { };
static constexpr MlxNotThere canvas;
static constexpr MlxNotThere context;
static constexpr MlxNotThere alignment;

static bool mlxIsBackdrops(MlxNotThere) { return false; }
template<typename Alignment> static bool mlxIsBackdrops(Alignment aligned) { return aligned == Alignment::LocalCoordinates; }

struct MlxSurfaceWanted {
    template<typename Canvas, typename Context, typename Alignment>
    MlxSurfaceWanted(Canvas&, Context&, Alignment) { }
    template<typename Context, typename Alignment>
    MlxSurfaceWanted(SkCanvas& target, Context& painting, Alignment aligned)
    {
        if (!mlxIsBackdrops(aligned))
            return;
        auto clip = target.getDeviceClipBounds();
        if (clip.isEmpty())
            showsNothing = true;
        else if (const auto* damage = painting.damageRegionOrNull())
            showsNothing = !damage->intersects(SkRect::Make(clip));
    }
    bool showsNothing { false };
};
}

namespace SkSurfaces {
static sk_sp<SkSurface> RenderTarget(WebCore::MlxRasterCompositingContext* context, skgpu::Budgeted budgeted, const SkImageInfo& imageInfo, int samples, const WebCore::MlxSurfaceWanted& wanted, const SkSurfaceProps* surfaceProps)
{
    if (wanted.showsNothing)
        return nullptr;
    return RenderTarget(context, budgeted, imageInfo, samples, kTopLeft_GrSurfaceOrigin, surfaceProps);
}
}

#define PlatformDisplay MlxRasterCompositingDisplay
#define kTopLeft_GrSurfaceOrigin MlxSurfaceWanted(canvas, context, alignment)
#include "platform/graphics/skia/SkiaCompositingLayer.cpp"
#undef kTopLeft_GrSurfaceOrigin
#undef PlatformDisplay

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
// not part of). lists/webcore-mlx-skipped.txt keeps it out of the
// unified sources.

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
#include "SkiaBackingStore.h"
#include "SkiaCompositingLayerFilters.h"
#include "SkiaCompositingLayerOverlapRegions.h"
#include "SkiaDamageRegion.h"
#include "SkiaUtilities.h"
#include <wtf/Scope.h>
#include <wtf/SetForScope.h>
#include <wtf/TZoneMallocInlines.h>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkFont.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkPathBuilder.h>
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

} // namespace WebCore

// A render target of the CPU's context: a raster surface.
namespace SkSurfaces {
static sk_sp<SkSurface> RenderTarget(WebCore::MlxRasterCompositingContext*, skgpu::Budgeted, const SkImageInfo& imageInfo, int, GrSurfaceOrigin, const SkSurfaceProps* surfaceProps)
{
    return Raster(imageInfo, surfaceProps);
}
}

// A filter on the CPU's context: Skia's raster filters.
namespace SkImages {
static sk_sp<SkImage> MakeWithFilter(WebCore::MlxRasterCompositingContext*, sk_sp<SkImage> source, const SkImageFilter* filter, const SkIRect& subset, const SkIRect& clipBounds, SkIRect* outSubset, SkIPoint* offset)
{
    return MakeWithFilter(WTF::move(source), filter, subset, clipBounds, outSubset, offset);
}
}

#define PlatformDisplay MlxRasterCompositingDisplay
#include "platform/graphics/skia/SkiaCompositingLayer.cpp"
#undef PlatformDisplay

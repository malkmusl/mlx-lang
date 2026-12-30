// The Mlx port's SkiaBackingStore (platform/graphics/skia/SkiaBackingStore.h,
// WebKit's header): the compositor's side of a layer's tiles, which
// SkiaCompositingLayer draws. WebKit's SkiaBackingStore.cpp (not compiled:
// lists/webcore-mlx-skipped.txt) keeps each tile in a GL texture and draws
// it as a Ganesh image; the port composites on the CPU (PORT.md,
// "Compositing"), so a tile here is a raster image: of the painted buffer
// (CoordinatedUnacceleratedTileBuffer, BGRA, painted by the port's
// SkiaPaintingEngine on its worker threads) when that is the whole tile,
// else of a raster surface the buffers of its parts are copied into on the
// compositor thread. The header's texture member stays empty.
#include "config.h"
#include "SkiaBackingStore.h"

#if USE(COORDINATED_GRAPHICS) && USE(SKIA)
#include "CoordinatedTileBuffer.h"
#include "port/embed/MlxCardCanvas.h"
#include "SkiaDamageRegion.h"
#include "SkiaUtilities.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkColorSpace.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkPixmap.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include <wtf/HashMap.h>
#include <wtf/TZoneMallocInlines.h>

namespace WebCore {

WTF_MAKE_TZONE_ALLOCATED_IMPL(SkiaBackingStore);

void SkiaBackingStore::update(const FloatSize& size, float scale, CoordinatedBackingStoreProxy::Update&& update)
{
    m_size = size;
    m_scale = scale;
    for (auto tileID : update.tilesToCreate())
        m_tiles.add(tileID, Tile(m_scale));
    for (auto tileID : update.tilesToRemove())
        m_tiles.remove(tileID);
    for (const auto& tileUpdate : update.tilesToUpdate()) {
        auto found = m_tiles.find(tileUpdate.tileID);
        if (found == m_tiles.end())
            continue;
        found->value.scheduleUpdate(tileUpdate.dirtyRect, tileUpdate.tileRect, tileUpdate.buffer);
        m_hasPendingTileUpdates = true;
    }
}

void SkiaBackingStore::processPendingTileUpdates()
{
    if (!m_hasPendingTileUpdates)
        return;
    for (auto& tile : m_tiles.values())
        tile.processPendingUpdateIfNeeded();
    m_hasPendingTileUpdates = false;
    m_hasPaddedTiles = false;
}

SkSamplingOptions SkiaBackingStore::samplingOptionsForMatrix(const SkMatrix& deviceMatrix) const
{
    if (!deviceMatrix.isScaleTranslate())
        return SkSamplingOptions(SkFilterMode::kLinear, SkMipmapMode::kNone);
    // (The tiles hold m_scale device pixels a layer pixel: what is left of
    // the matrix past that decides.)
    SkMatrix matrix = deviceMatrix;
    matrix.preScale(1 / m_scale, 1 / m_scale);
    return SkiaUtilities::samplingOptionsForMatrix(matrix);
}

// Whether TILE touches every edge of the layer (LAYER): only then are its
// edges the layer's, to be antialiased; a tile's inner edges meet others.
static bool touchesAllEdges(const FloatRect& layer, const FloatRect& tile)
{
    return !tile.x() && !tile.y() && tile.maxX() >= layer.width() && tile.maxY() >= layer.height();
}

// TILE (its rectangle in the layer) and SOURCE (in its image) cut to what
// CLIP (a little outset, so the cut edge lies outside what shows) leaves;
// false when nothing is left.
static bool cutToClip(const SkRect& clip, SkRect& tile, SkRect& source)
{
    SkRect cut = tile;
    if (!cut.intersect(clip.makeOutset(1, 1)))
        return false;
    if (cut == tile)
        return true;
    float scaleX = source.width() / tile.width();
    float scaleY = source.height() / tile.height();
    source = SkRect::MakeLTRB(source.fLeft + (cut.fLeft - tile.fLeft) * scaleX, source.fTop + (cut.fTop - tile.fTop) * scaleY,
        source.fLeft + (cut.fRight - tile.fLeft) * scaleX, source.fTop + (cut.fBottom - tile.fTop) * scaleY);
    tile = cut;
    return true;
}

// Which of a layer's tiles a canvas can show at all: those that touch its
// clip, taken once in the layer's own coordinates, and the frame's damage.
// Plain comparisons of rectangles: asked of the canvas tile by tile
// (quickReject), each was mapped through the matrix, and the tree behind
// every backdrop filter is walked once more, all its tiles asked again. For
// a layer that is moved and scaled only, the clip in its coordinates is
// plain arithmetic too; else the canvas is asked, with the layer's matrix
// set in it. (The clip's bounds are a little wide, and of a turned layer
// wider: more tiles than needed are drawn then, under the clip, never
// fewer.)
class MlxTilesInView {
public:
    // CANVAS draws the layer through its own matrix, or through MATRIX
    // after that: the one the damage is seen through.
    MlxTilesInView(SkCanvas& canvas, const SkMatrix* matrix, const SkiaDamageRegion* damage)
        : m_matrix(matrix ? *matrix : canvas.getLocalToDeviceAs3x3())
        , m_damage(damage)
        , m_plain(isPlain(m_matrix))
    {
        SkMatrix whole = matrix ? SkMatrix::Concat(canvas.getLocalToDeviceAs3x3(), *matrix) : m_matrix;
        if (isPlain(whole)) {
            auto device = canvas.getDeviceClipBounds();
            if (!device.isEmpty()) {
                device.outset(1, 1);
                m_clip = SkRect::MakeLTRB((device.fLeft - whole.getTranslateX()) / whole.getScaleX(), (device.fTop - whole.getTranslateY()) / whole.getScaleY(),
                    (device.fRight - whole.getTranslateX()) / whole.getScaleX(), (device.fBottom - whole.getTranslateY()) / whole.getScaleY());
            }
        } else if (matrix) {
            SkAutoCanvasRestore restore(&canvas, true);
            canvas.concat(*matrix);
            m_clip = canvas.getLocalClipBounds();
        } else
            m_clip = canvas.getLocalClipBounds();
    }

    bool none() const { return m_clip.isEmpty(); }
    const SkRect& clip() const { return m_clip; }

    // TILE's rectangle on the device.
    SkRect onDevice(const SkRect& tile) const
    {
        if (!m_plain)
            return m_matrix.mapRect(tile);
        float scaleX = m_matrix.getScaleX();
        float scaleY = m_matrix.getScaleY();
        float moveX = m_matrix.getTranslateX();
        float moveY = m_matrix.getTranslateY();
        return SkRect::MakeLTRB(tile.fLeft * scaleX + moveX, tile.fTop * scaleY + moveY, tile.fRight * scaleX + moveX, tile.fBottom * scaleY + moveY);
    }

    bool shows(const SkRect& tile) const
    {
        if (tile.fLeft >= m_clip.fRight || tile.fRight <= m_clip.fLeft || tile.fTop >= m_clip.fBottom || tile.fBottom <= m_clip.fTop)
            return false;
        return !m_damage || m_damage->intersects(onDevice(tile));
    }

private:
    static bool isPlain(const SkMatrix& matrix) { return matrix.isScaleTranslate() && matrix.getScaleX() > 0 && matrix.getScaleY() > 0; }

    const SkMatrix m_matrix;
    const SkiaDamageRegion* const m_damage;
    const bool m_plain;
    SkRect m_clip { SkRect::MakeEmpty() };
};

void SkiaBackingStore::paintToCanvas(SkCanvas& canvas, const SkPaint& paint, const SkiaDamageRegion* damageRegion)
{
    if (m_tiles.isEmpty())
        return;
    FloatRect layer { { }, m_size };
    auto matrix = canvas.getLocalToDeviceAs3x3();
    auto sampling = samplingOptionsForMatrix(matrix);
    auto constraint = requiresStrictSourceConstraint(sampling) ? SkCanvas::kStrict_SrcRectConstraint : SkCanvas::kFast_SrcRectConstraint;
    // (The damage, not only the clip's bounds: two damaged rectangles far
    // apart make a clip as large as the frame.)
    MlxTilesInView view(canvas, nullptr, damageRegion);
    if (view.none())
        return;
    const auto& clip = view.clip();
    SkPaint tilePaint = paint;
    for (auto& tile : m_tiles.values()) {
        if (!view.shows(tile.rect()))
            continue;
        auto image = tile.image();
        if (!image)
            continue;
        SkRect destination = tile.rect();
        SkRect source = tile.imageSourceRect();
        if (!cutToClip(clip, destination, source))
            continue;
        tilePaint.setAntiAlias(paint.isAntiAlias() && touchesAllEdges(layer, tile.rect()));
        canvas.drawImageRect(image, source, destination, sampling, &tilePaint, constraint);
    }
}

void SkiaBackingStore::appendImageSetEntries(SkCanvas& canvas, const SkMatrix& ctm, size_t matrixIndex, float opacity, bool enableAntialias, Vector<SkCanvas::ImageSetEntry>& images, const SkiaDamageRegion* damageRegion) const
{
    if (m_tiles.isEmpty())
        return;
    SkMatrix inverse;
    if (damageRegion && !ctm.invert(&inverse))
        return;
    FloatRect layer { { }, m_size };
    MlxTilesInView view(canvas, &ctm, damageRegion);
    if (view.none())
        return;
    const auto& clip = view.clip();
    for (auto& tile : m_tiles.values()) {
        if (!view.shows(tile.rect()))
            continue;
        auto image = tile.image();
        if (!image)
            continue;
        unsigned edges = enableAntialias && touchesAllEdges(layer, tile.rect()) ? SkCanvas::kAll_QuadAAFlags : SkCanvas::kNone_QuadAAFlags;
        SkRect destination = tile.rect();
        SkRect source = tile.imageSourceRect();
        if (!cutToClip(clip, destination, source))
            continue;
        if (!damageRegion) {
            images.append(SkCanvas::ImageSetEntry(image, source, destination, matrixIndex, opacity, edges, false));
            continue;
        }
        auto device = view.onDevice(destination);
        if (!damageRegion->intersects(device))
            continue;
        damageRegion->forEachDamagedSubRect(device, destination, source, inverse, [&](const SkRect& subSource, const SkRect& subDestination) {
            images.append(SkCanvas::ImageSetEntry(image, subSource, subDestination, matrixIndex, opacity, edges, false));
        });
    }
}

void SkiaBackingStore::drawDebugBorders(SkCanvas& canvas, const SkPaint& paint)
{
    for (const auto& tile : m_tiles.values())
        canvas.drawRect(SkRect(tile.rect()), paint);
}

void SkiaBackingStore::Tile::scheduleUpdate(const IntRect& dirtyRect, const IntRect& tileRect, CoordinatedTileBuffer& buffer)
{
    m_pendingUpdates.append({ tileRect, dirtyRect, Ref { buffer } });
}

void SkiaBackingStore::Tile::processPendingUpdateIfNeeded()
{
    for (auto& pending : m_pendingUpdates)
        update(pending.dirtyRect, pending.tileRect, pending.buffer.get());
    m_pendingUpdates.clear();
}

// What was painted into a tile's surface since its last image (that
// image's id, and the rows): a compositor on the card uploads only those
// of the next one (MlxCardCanvas.h). By the surface, on the compositor's
// thread, from the painting to the next image.
struct MlxPaintedSince {
    uint32_t image;
    int top;
    int bottom;
};

static HashMap<const SkSurface*, MlxPaintedSince>& paintedSince()
{
    static thread_local HashMap<const SkSurface*, MlxPaintedSince>* surfaces;
    if (!surfaces)
        surfaces = new HashMap<const SkSurface*, MlxPaintedSince>;
    return *surfaces;
}

// The surface that a part of the tile is painted into: of the tile's SIZE,
// opaque when the BUFFER is, with what the tile shows so far.
void SkiaBackingStore::Tile::ensureTexture(const IntSize& size, CoordinatedTileBuffer& buffer)
{
    // (The surface's image taken before is let go before it is painted: it
    // would keep the old pixels, a copy of them all.)
    auto shown = std::exchange(m_cachedImage, nullptr);
    auto alpha = buffer.supportsAlpha() ? kPremul_SkAlphaType : kOpaque_SkAlphaType;
    if (m_surface && m_surface->width() == size.width() && m_surface->height() == size.height() && m_surface->imageInfo().alphaType() == alpha) {
        if (shown)
            paintedSince().set(m_surface.get(), MlxPaintedSince { shown->uniqueID(), size.height(), 0 });
        return;
    }
    auto info = SkImageInfo::Make(size.width(), size.height(), kBGRA_8888_SkColorType, alpha, SkColorSpace::MakeSRGB());
    m_surface = SkSurfaces::Raster(info);
    if (!m_surface)
        return;
    // (A whole buffer that was the tile until now.)
    SkPixmap pixels;
    if (shown && shown->peekPixels(&pixels) && pixels.info() == info) {
        m_surface->writePixels(pixels, 0, 0);
        paintedSince().set(m_surface.get(), MlxPaintedSince { shown->uniqueID(), size.height(), 0 });
    } else {
        m_surface->getCanvas()->clear(SkColors::kTransparent);
        paintedSince().remove(m_surface.get());
    }
}

// An image of BUFFER's PIXELS themselves, which keeps the buffer. Nobody
// paints it again: a buffer is made for one painting of one tile
// (SkiaPaintingEngine::replay), and that is complete.
static sk_sp<SkImage> imageOf(const SkPixmap& pixels, CoordinatedTileBuffer& buffer)
{
    buffer.ref();
    auto image = SkImages::RasterFromPixmap(pixels, [](const void*, void* kept) {
        static_cast<CoordinatedTileBuffer*>(kept)->deref();
    }, &buffer);
    if (!image)
        buffer.deref();
    return image;
}

// A painted buffer (the tile's DIRTYRECT, from the tile's origin; the tile
// at TILERECT of the layer, in device pixels) made the tile when it is all
// of it, else copied into it.
void SkiaBackingStore::Tile::update(const IntRect& dirtyRect, const IntRect& tileRect, CoordinatedTileBuffer& buffer)
{
    FloatRect rect(tileRect);
    rect.scale(1 / m_scale);
    if (rect != m_rect) {
        m_rect = rect;
        m_surface = nullptr;
        m_cachedImage = nullptr;
    }
    if (buffer.isBackedByOpenGL())
        return;
    buffer.waitUntilPaintingComplete();
    auto& painted = static_cast<CoordinatedUnacceleratedTileBuffer&>(buffer);
    auto size = painted.size();
    auto info = SkImageInfo::Make(size.width(), size.height(), kBGRA_8888_SkColorType, buffer.supportsAlpha() ? kPremul_SkAlphaType : kOpaque_SkAlphaType, SkColorSpace::MakeSRGB());
    SkPixmap pixels(info, painted.data(), painted.stride());
    if (size == tileRect.size() && dirtyRect == IntRect({ }, size)) {
        if (auto image = imageOf(pixels, buffer)) {
            m_surface = nullptr;
            m_cachedImage = WTF::move(image);
            return;
        }
    }
    ensureTexture(tileRect.size(), buffer);
    if (!m_surface)
        return;
    m_surface->writePixels(pixels, dirtyRect.x(), dirtyRect.y());
    auto since = paintedSince().find(m_surface.get());
    if (since != paintedSince().end()) {
        since->value.top = std::min(since->value.top, dirtyRect.y());
        since->value.bottom = std::max(since->value.bottom, dirtyRect.y() + size.height());
    }
}

sk_sp<SkImage> SkiaBackingStore::Tile::image() const
{
    if (!m_cachedImage && m_surface) {
        m_cachedImage = m_surface->makeImageSnapshot();
        if (auto since = paintedSince().take(m_surface.get()); since.image && m_cachedImage)
            mlxCardImageFollows(since.image, m_cachedImage->uniqueID(), since.top, since.bottom);
    }
    return m_cachedImage;
}

SkRect SkiaBackingStore::Tile::imageSourceRect() const
{
    if (m_surface)
        return SkRect::MakeWH(m_surface->width(), m_surface->height());
    return m_cachedImage ? SkRect::Make(m_cachedImage->bounds()) : SkRect::MakeEmpty();
}

bool SkiaBackingStore::Tile::isPadded() const
{
    return false;
}

} // namespace WebCore

#endif // USE(COORDINATED_GRAPHICS) && USE(SKIA)

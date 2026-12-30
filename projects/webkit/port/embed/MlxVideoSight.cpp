// A page's videos as the reader sees them: MlxVideoSight.h says what for.
//
// The composited layers are walked in the order they are painted, each
// with its transform to the window and what clips it. A video is covered
// when one layer painted after it is opaque and lies over all that is
// seen of it. Whatever cannot be told from the layers' own values (a
// running animation of the video or of what covers it, a rotated or
// blended cover, several covers that do it together) counts as seen: a
// video decoded for nothing costs time, one that stands is wrong.
#include "config.h"
#include "MlxVideoSight.h"

#if ENABLE(VIDEO) && USE(COORDINATED_GRAPHICS)
#include "FloatRect.h"
#include "FloatRoundedRect.h"
#include "GraphicsLayerCoordinated.h"
#include "HTMLVideoElement.h"
#include "LocalFrame.h"
#include "LocalFrameInlines.h"
#include "LocalFrameView.h"
#include "MediaPlayer.h"
#include "Page.h"
#include "RenderLayer.h"
#include "RenderLayerBacking.h"
#include "RenderLayerCompositor.h"
#include "RenderVideo.h"
#include "RenderView.h"
#include "TransformationMatrix.h"
#include "port/platform/graphics/mlx/MediaPlayerPrivateMlx.h"
#include <wtf/HashMap.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RunLoop.h>
#include <wtf/WeakHashMap.h>

namespace WebCore {

static constexpr Seconds lookInterval { 100_ms };
// A video just outside the window is decoded already: this part of the
// window's height around it.
static constexpr float margin = 0.1;

// A layer's one colour, which GraphicsLayerCoordinated keeps to itself
// (read as MlxDarkMode.cpp does).
template<typename Tag, typename Tag::Type member>
struct MlxSightPrivateMember {
    friend typename Tag::Type mlxSightPrivateMember(Tag) { return member; }
};
struct MlxSightContentsColor {
    using Type = Color GraphicsLayerCoordinated::*;
    friend Type mlxSightPrivateMember(MlxSightContentsColor);
};
template struct MlxSightPrivateMember<MlxSightContentsColor, &GraphicsLayerCoordinated::m_contentsColor>;

namespace {

struct Video {
    RefPtr<MediaPlayerPrivateMlx> player;
    MediaPlayerPrivateMlx::Sight sight;
    // What of it lies in the window, where its layers clip nothing away.
    FloatRect seen;
};

// A layer on the way from the root to the one looked at.
struct Place {
    const Place* parent;
    GraphicsLayer& layer;
    TransformationMatrix children;
    FloatRect clip;
    float opacity;
    // All of its pixels reach the window as they are painted.
    bool solid;
};

class Walk {
public:
    Walk(const FloatRect& window, HashMap<GraphicsLayer*, size_t>&& places, Vector<Video>& videos)
        : m_window(window)
        , m_places(WTF::move(places))
        , m_videos(videos)
    {
    }

    void visit(GraphicsLayer&, const Place* parent, const TransformationMatrix&, const FloatRect& clip);

private:
    static bool moves(const Place&);
    static bool isUpright(const TransformationMatrix& matrix) { return matrix.isAffine() && !matrix.b() && !matrix.c() && matrix.a() > 0 && matrix.d() > 0; }
    static FloatRect opaquePart(const GraphicsLayer&);
    void cover(const Place&, const FloatRect&);

    const FloatRect m_window;
    const HashMap<GraphicsLayer*, size_t> m_places;
    Vector<Video>& m_videos;
    Vector<size_t> m_met;
};

// Whether the compositor animates the layer or one it hangs in: where it
// is then, and how opaque, only the compositor knows.
bool Walk::moves(const Place& place)
{
    for (auto* at = &place; at; at = at->parent) {
        if (!at->layer.acceleratedAnimationsForTesting().isEmpty())
            return true;
    }
    return false;
}

// What of the layer lets nothing through, in its own coordinates.
FloatRect Walk::opaquePart(const GraphicsLayer& layer)
{
    if (!layer.contentsAreVisible())
        return { };
    if (layer.contentsOpaque() && layer.drawsContent())
        return { { }, layer.size() };
    auto& color = downcast<GraphicsLayerCoordinated>(layer).*mlxSightPrivateMember(MlxSightContentsColor { });
    if ((layer.contentsOpaque() && layer.usesContentsLayer()) || (color.isValid() && color.isOpaque()))
        return layer.contentsRect();
    return { };
}

void Walk::cover(const Place& place, const FloatRect& rect)
{
    auto covered = intersection(rect, place.clip);
    bool asked = false;
    for (auto index : m_met) {
        auto& video = m_videos[index];
        if (video.sight.hidden || video.seen.isEmpty() || !covered.contains(video.seen))
            continue;
        if (!asked && moves(place))
            return;
        asked = true;
        video.sight.hidden = true;
    }
}

void Walk::visit(GraphicsLayer& layer, const Place* parent, const TransformationMatrix& parentMatrix, const FloatRect& parentClip)
{
    auto& size = layer.size();
    auto& anchor = layer.anchorPoint();
    float originX = anchor.x() * size.width();
    float originY = anchor.y() * size.height();
    auto matrix = parentMatrix;
    matrix.translate3d(originX + layer.position().x(), originY + layer.position().y(), anchor.z()).multiply(layer.transform());
    Place place { parent, layer, matrix, parentClip, (parent ? parent->opacity : 1) * layer.opacity(), !parent || (parent->solid && !parent->layer.preserves3D()) };
    matrix.translate3d(-originX, -originY, -anchor.z());
    if (!layer.preserves3D())
        place.children = place.children.to2dTransform();
    place.children.multiply(layer.childrenTransform());
    place.children.translate3d(-originX - layer.boundsOrigin().x(), -originY - layer.boundsOrigin().y(), -anchor.z());
    bool upright = isUpright(matrix);
    if (layer.maskLayer() || layer.blendMode() != BlendMode::Normal || !layer.filters().isEmpty())
        place.solid = false;
    if (layer.masksToBounds())
        place.clip.intersect(matrix.mapRect(FloatRect { { }, size }));
    auto contentsClip = layer.contentsClippingRect();
    if (layer.contentsRectClipsDescendants() && !contentsClip.rect().isEmpty()) {
        place.clip.intersect(matrix.mapRect(contentsClip.rect()));
        if (contentsClip.hasNonZeroRadii())
            place.solid = false;
    }

    if (auto found = m_places.find(&layer); found != m_places.end()) {
        auto& video = m_videos[found->value];
        auto box = matrix.mapRect(layer.contentsRect());
        auto clip = place.clip;
        if (!contentsClip.rect().isEmpty())
            clip.intersect(matrix.mapRect(contentsClip.rect()));
        video.seen = intersection(intersection(box, clip), m_window);
        if (!moves(place)) {
            auto around = box;
            around.inflate(m_window.height() * margin);
            video.sight.hidden = box.isEmpty() || intersection(around, intersection(clip, m_window)).isEmpty() || place.opacity < 0.004 || !layer.contentsAreVisible();
            video.sight.drawn = expandedIntSize(box.size());
        }
        video.sight.fillsWindow = !video.sight.hidden && video.seen.area() * 2 >= m_window.area();
        if (video.player->hasPicture() && layer.contentsAreVisible() && !contentsClip.hasNonZeroRadii() && place.solid && upright && place.opacity == 1)
            cover(place, intersection(box, clip));
        m_met.append(found->value);
    } else if (!m_met.isEmpty() && place.solid && upright && place.opacity == 1 && !contentsClip.hasNonZeroRadii()) {
        if (auto part = opaquePart(layer); !part.isEmpty())
            cover(place, matrix.mapRect(part));
    }

    for (auto& child : layer.children())
        visit(child.get(), &place, place.children, place.clip);
}

struct Looked {
    MonotonicTime at;
    IntSize window;
    bool waits { false };
};

} // namespace

static WeakHashMap<Page, Looked>& looked()
{
    static NeverDestroyed<WeakHashMap<Page, Looked>> pages;
    return pages;
}

static void lookAgain(Page& page, Looked& state, Seconds delay)
{
    if (state.waits)
        return;
    state.waits = true;
    RunLoop::mainSingleton().dispatchAfter(delay, [weakPage = WeakPtr { page }] {
        RefPtr page = weakPage.get();
        if (!page)
            return;
        auto it = looked().find(*page);
        if (it == looked().end())
            return;
        it->value.waits = false;
        MlxVideoSight::look(*page, IntSize { it->value.window });
    });
}

void MlxVideoSight::look(Page& page, const IntSize& window)
{
    if (!MediaPlayerPrivateMlx::anyVideo() || window.isEmpty())
        return;
    auto& state = looked().ensure(page, [] { return Looked { }; }).iterator->value;
    state.window = window;
    auto now = MonotonicTime::now();
    if (now - state.at < lookInterval) {
        lookAgain(page, state, state.at + lookInterval - now);
        return;
    }
    state.at = now;

    Vector<Video> videos;
    HashMap<GraphicsLayer*, size_t> places;
    for (auto& weakElement : HTMLMediaElement::allMediaElements()) {
        Ref element = weakElement.get();
        if (element->document().page() != &page)
            continue;
        RefPtr player = element->player();
        auto* engine = player ? player->playerPrivate() : nullptr;
        // (The port has no other engine.)
        if (!engine || engine->mediaPlayerType() != MediaPlayerType::GStreamer || !engine->hasVideo())
            continue;
        CheckedPtr renderer = element->renderer();
        if (renderer && renderer->hasLayer()) {
            CheckedPtr layer = renderer->layer();
            if (auto* backing = layer->backing(); backing && backing->graphicsLayer())
                places.add(backing->graphicsLayer(), videos.size());
        }
        videos.append({ static_cast<MediaPlayerPrivateMlx*>(engine), { }, { } });
    }
    if (videos.isEmpty())
        return;

    RefPtr frame = page.localMainFrame();
    RefPtr view = frame ? frame->view() : nullptr;
    CheckedPtr renderView = view ? view->renderView() : nullptr;
    if (RefPtr root = renderView ? renderView->compositor().rootGraphicsLayer() : nullptr; root && !places.isEmpty()) {
        FloatRect rect { { }, FloatSize(window) };
        TransformationMatrix matrix;
        matrix.scale(page.deviceScaleFactor());
        Walk(rect, WTF::move(places), videos).visit(*root, nullptr, matrix, rect);
    }
    bool again = false;
    for (auto& video : videos)
        again |= video.player->setSight(video.sight);
    if (again)
        lookAgain(page, state, MediaPlayerPrivateMlx::hiddenWait());
}

} // namespace WebCore

#endif // ENABLE(VIDEO) && USE(COORDINATED_GRAPHICS)

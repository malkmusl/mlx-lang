// Automatic dark mode (PORT.md, "Forced dark mode"): a light page painted
// dark on a dark desktop, by the port's painting layer. WebCore paints as
// ever; its recordings are changed before they are played back
// (MlxDarkGround.h), each draw by what it lies on and what it is for
// (MlxDarkColors.h), pictures by what they show (MlxDarkImages.h). The
// document, its styles and what a script can read are not touched.
//
// This file is the joint with WebCore: whether a page may be darkened, the
// grounds of a page's composited layers, and the canvas for what is painted
// without them.
#pragma once

#include "MlxDarkGround.h"

#include "Color.h"
#include "FloatRect.h"
#include "PlatformLayerIdentifier.h"
#include <skia/core/SkPictureRecorder.h>
#include <skia/utils/SkNWayCanvas.h>
#include <wtf/HashMap.h>
#include <wtf/HashSet.h>
#include <wtf/MonotonicTime.h>
#include <wtf/Vector.h>

namespace WebCore {

class CoordinatedPlatformLayer;
class Document;
class GraphicsContext;
class GraphicsLayer;
class GraphicsLayerCoordinated;
class IntRect;
class Page;
class RenderLayerModelObject;

// Whether DOCUMENT is to be left as it is: its root's or its meta
// color-scheme is "only light", or it is no page (a picture, a drawing, a
// video, a plug-in's). A page that is dark is not told apart here: its
// painting leaves dark parts as they are.
bool mlxPageHasDarkDesign(Document&);

// The colour as the page's ground has it: white is std.ui.theme's dark
// surface, light papers lie below it in their order, a colour that is dark
// stays.
SkColor4f mlxForcedDarkColor(const SkColor4f&);

// What a page's layers have painted: what lies beneath a layer without a
// ground of its own (MlxLayerTreeHost has one, on the main thread).
class MlxDarkPage {
    WTF_MAKE_NONCOPYABLE(MlxDarkPage);
public:
    MlxDarkPage() = default;

    // While a layer is recorded into CANVAS to be darkened (null: not to
    // be): WebCore's pictures leave their notes in it (MlxDarkImages.h).
    class Recording {
        WTF_MAKE_NONCOPYABLE(Recording);
    public:
        explicit Recording(const SkCanvas*);
        ~Recording();
    };

    // PAGE's scrollbars, which no recording holds, in their dark design
    // (DARK), or by the page's again. Whether one was changed.
    static bool dressScrollbars(Page&, bool dark);
    // PAGE's layers are about to be recorded: what of them is to stay.
    void willRecord(Page&);
    // What RECORDER recorded of LAYER (RECT of its pixels, at SCALE) is
    // painted dark.
    void darken(SkPictureRecorder&, const GraphicsLayerCoordinated& layer, const IntRect& rect, float scale);
    // The changes of the page's layers (LAYERS: all of them) are flushed to
    // their platform layers: a layer of one colour, which the compositor
    // fills, gets that colour dark; those that lie on others by a blend mode
    // or a filter are laid as their ground now needs it; one whose ground in
    // another layer changed is to be painted again. Whether PAGE needs
    // another rendering update for it.
    bool didFlush(Page&, const HashSet<Ref<CoordinatedPlatformLayer>>& layers);
    void forget(PlatformLayerIdentifier);
    void clear(const HashSet<Ref<CoordinatedPlatformLayer>>& layers);
    // The share of what the layers show that was light and is dark now
    // (the largest layer's): whether the page is darkened at all.
    float darkened() const;
    // What lies in LAYER beneath a thing that covers OWN of it, at POINT
    // (LAYER's coordinates); false when nothing is known.
    bool beneath(const GraphicsLayer& layer, SkPoint point, const SkRect& own, MlxDarkPlace&);

private:
    struct Layer {
        MlxDarkGround ground;
        // (Not owned: gone with forget().)
        const GraphicsLayerCoordinated* layer { nullptr };
        MlxDarkOutcome outcome;
        float area { 0 };
        bool blended { false };
        bool filtered { false };
        // When it was last to be painted again for its ground, how often
        // that came soon after the time before, and the earliest next one.
        unsigned repaints { 0 };
        MonotonicTime repaintNext;
    };
    // What lies beneath a layer, from the top: another's areas, one
    // colour, or a picture.
    struct Beneath {
        SkMatrix toIt;
        SkRect within;
        MlxDarkGround* ground { nullptr };
        MlxDarkPlace place;
        // Less than 1: a veil of one colour over what lies beneath it.
        float alpha { 1 };
    };
    // A layer's one colour: the author's, what it is now, what it lies on,
    // and when that was looked for.
    struct Solid {
        SkColor author;
        SkSize size;
        SkColor4f shown;
        uint64_t looked;
        std::optional<MlxDarkPlace> place { };
    };
    SkColor4f solid(const GraphicsLayerCoordinated&, const SkColor4f& author, bool looks = true);
    bool repaints(Layer&, MonotonicTime now);
    void collect(const GraphicsLayer&, const SkRect& region, std::vector<Beneath>&);
    void collectTree(const GraphicsLayer&, SkMatrix toIt, SkRect within, unsigned depth, std::vector<Beneath>&);
    void collectOne(const GraphicsLayer&, const SkMatrix& toIt, const SkRect& within, std::vector<Beneath>&);
    static bool look(const std::vector<Beneath>&, SkPoint, MlxDarkPlace&);
    static MlxDarkPlace beneathVeil(const std::vector<Beneath>&, const SkRect&, const MlxDarkPlace&);
    static bool lookForSheet(const std::vector<Beneath>&, SkPoint, MlxDarkGround::Area&);

    HashMap<PlatformLayerIdentifier, std::unique_ptr<Layer>> m_layers;
    HashMap<PlatformLayerIdentifier, Solid> m_solids;
    uint64_t m_look { 1 };
    // How many layers of one colour ask each for the one beneath it.
    unsigned m_solidDepth { 0 };
    MlxDarkPalette m_palette;
    // The parts that are to stay (color-scheme: only light), by layer.
    struct Kept {
        PlatformLayerIdentifier layer;
        SkRect rect;
    };
    Vector<Kept> m_kept;
    uint64_t m_keptStyle { 0 };
    MonotonicTime m_keptSince;
    bool m_painted { false };
    MonotonicTime m_checked;
    // How long to wait after a look that took long.
    Seconds m_pause;
    // Whether a rendering update for the next check is on its way.
    std::shared_ptr<bool> m_waits { std::make_shared<bool>(false) };
};

// A page painted without layers (a print, a picture of a view): what is
// drawn into the canvas this is, is painted dark into TARGET at the end.
//
//     MlxDarkModeCanvas dark(*target);
//     GraphicsContextSkia context(dark, ...);
//     view->paint(context, rect);
// BENEATH: what lies at a point of it (CSS pixels) beneath all that is drawn
// into it (none: the page's white).
class MlxDarkModeCanvas {
    WTF_MAKE_NONCOPYABLE(MlxDarkModeCanvas);
public:
    using Beneath = std::function<bool(SkPoint, MlxDarkPlace&)>;
    explicit MlxDarkModeCanvas(SkCanvas& target, Beneath&& = { });
    ~MlxDarkModeCanvas();
    operator SkCanvas&() { return *m_canvas; }

private:
    SkCanvas& m_target;
    SkPictureRecorder m_recorder;
    SkCanvas* m_canvas;
    MlxDarkPage::Recording m_listens { m_canvas };
    Beneath m_beneath;
};

// A picture that a view transition takes of RENDERER's layer (RECT of it)
// into the context TARGET, painted as the page is: into this context, which
// is TARGET unless the page is painted dark (dom/ViewTransitionMlx.cpp). No
// script can read it.
class MlxDarkSnapshot {
    WTF_MAKE_NONCOPYABLE(MlxDarkSnapshot);
public:
    MlxDarkSnapshot(GraphicsContext& target, const RenderLayerModelObject& renderer, const IntRect& rect);
    ~MlxDarkSnapshot();
    operator GraphicsContext&() const { return m_context ? *m_context : m_target; }

private:
    GraphicsContext& m_target;
    std::unique_ptr<MlxDarkModeCanvas> m_dark;
    std::unique_ptr<GraphicsContext> m_context;
};

} // namespace WebCore

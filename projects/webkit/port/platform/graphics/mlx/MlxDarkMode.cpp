// Automatic dark mode's joint with WebCore (MlxDarkMode.h).
#include "config.h"
#include "MlxDarkMode.h"

#include "AffineTransform.h"
#include "Chrome.h"
#include "ChromeClient.h"
#include "CoordinatedPlatformLayer.h"
#include "Document.h"
#include "ElementInlines.h"
#include "FilterOperation.h"
#include "FilterOperations.h"
#include "GraphicsContextSkia.h"
#include "GraphicsLayerCoordinated.h"
#include "HTMLHeadElement.h"
#include "HTMLMetaElement.h"
#include "HTMLNames.h"
#include "IntRect.h"
#include "LocalFrame.h"
#include "LocalFrameView.h"
#include "MlxDarkImages.h"
#include "NativeImage.h"
#include "Page.h"
#include "RenderBoxModelObject.h"
#include "RenderDescendantIterator.h"
#include "RenderLayer.h"
#include "RenderLayerBacking.h"
#include "RenderLayerScrollableArea.h"
#include "RenderObjectInlines.h"
#include "RenderView.h"
#include "RenderWidget.h"
#include "StyleColorScheme.h"
#include "TransformationMatrix.h"
#include "TypedElementDescendantIteratorInlines.h"
#include "port/embed/MlxLayerTreeHost.h"
#include <skia/core/SkPaint.h>
#include <skia/core/SkPicture.h>
#include <wtf/RunLoop.h>

namespace WebCore {

// --- Whether the page may be darkened ------------------------------------

#if ENABLE(DARK_MODE_CSS)
static bool wantsLightOnly(const RenderElement& renderer)
{
    auto& scheme = renderer.style().colorScheme();
    return scheme.only && !scheme.colorScheme().contains(ColorScheme::Dark);
}

// (Document keeps no "only" of its meta element's.)
static bool metaWantsLightOnly(Document& document)
{
    RefPtr head = document.head();
    if (!head)
        return false;
    for (Ref meta : descendantsOfType<HTMLMetaElement>(*head)) {
        if (!equalLettersIgnoringASCIICase(meta->attributeWithoutSynchronization(HTMLNames::nameAttr), "color-scheme"_s))
            continue;
        auto& content = meta->attributeWithoutSynchronization(HTMLNames::contentAttr);
        bool only = false;
        bool dark = false;
        for (auto word : StringView(content).split(' ')) {
            only |= equalLettersIgnoringASCIICase(word, "only"_s);
            dark |= equalLettersIgnoringASCIICase(word, "dark"_s);
        }
        return only && !dark;
    }
    return false;
}

static bool wantsLightOnly(Document& document)
{
    if (RefPtr root = document.documentElement()) {
        if (CheckedPtr renderer = root->renderer()) {
            if (!renderer->style().colorScheme().isNormal())
                return wantsLightOnly(*renderer);
        }
    }
    return metaWantsLightOnly(document);
}
#endif

bool mlxPageHasDarkDesign(Document& document)
{
    if (document.isImageDocument() || document.isMediaDocument() || document.isPluginDocument() || document.isSVGDocument())
        return true;
#if ENABLE(DARK_MODE_CSS)
    return wantsLightOnly(document);
#else
    return false;
#endif
}

SkColor4f mlxForcedDarkColor(const SkColor4f& color)
{
    return mlxDarkColor(color, MlxDarkRole::Section, SkColors::kWhite, SkColors::kWhite);
}

MlxDarkPage::Recording::Recording(const SkCanvas* canvas)
{
    mlxSetDarkCanvas(canvas);
}

MlxDarkPage::Recording::~Recording()
{
    mlxSetDarkCanvas(nullptr);
}

// --- The layers ------------------------------------------------------------

// (A layer's one colour, as the author has it, which GraphicsLayerCoordinated
// keeps to itself: read as MlxLayerTreeHost.cpp does.)
template<typename Tag, typename Tag::Type member>
struct MlxDarkPrivateMember {
    friend typename Tag::Type mlxDarkPrivateMember(Tag) { return member; }
};
struct MlxDarkContentsColor {
    using Type = Color GraphicsLayerCoordinated::*;
    friend Type mlxDarkPrivateMember(MlxDarkContentsColor);
};
template struct MlxDarkPrivateMember<MlxDarkContentsColor, &GraphicsLayerCoordinated::m_contentsColor>;
// (And the image a layer is.)
struct MlxDarkContentsImage {
    using Type = RefPtr<NativeImage> GraphicsLayerCoordinated::*;
    friend Type mlxDarkPrivateMember(MlxDarkContentsImage);
};
template struct MlxDarkPrivateMember<MlxDarkContentsImage, &GraphicsLayerCoordinated::m_contentsImage>;

static SkRect rectOf(const FloatRect& rect)
{
    return SkRect::MakeXYWH(rect.x(), rect.y(), rect.width(), rect.height());
}

// From LAYER's own coordinates to those in which its parent places its
// children (the parent's own and its bounds' origin).
static SkMatrix toParent(const GraphicsLayer& layer)
{
    auto position = layer.position();
    SkMatrix matrix = SkMatrix::Translate(position.x(), position.y());
    auto& transform = layer.transform();
    if (!transform.isIdentity()) {
        float x = layer.anchorPoint().x() * layer.size().width();
        float y = layer.anchorPoint().y() * layer.size().height();
        matrix.preTranslate(x, y);
        matrix.preConcat(static_cast<SkMatrix>(transform.toAffineTransform()));
        matrix.preTranslate(-x, -y);
    }
    return matrix;
}

static SkRect mappedBack(const SkMatrix& toIt, const SkRect& rect)
{
    SkMatrix back;
    return toIt.invert(&back) ? back.mapRect(rect) : SkRect::MakeEmpty();
}

static constexpr size_t mostBeneath = 64;

static MlxDarkRecording::Seen seenThrough(const GraphicsLayer&);

static float opacityOf(const GraphicsLayer& layer)
{
    float opacity = 1;
    for (auto* node = &layer; node; node = node->parent())
        opacity *= node->opacity();
    return opacity;
}

static std::optional<SkColor4f> solidOf(const GraphicsLayerCoordinated& layer)
{
    auto& color = layer.*mlxDarkPrivateMember(MlxDarkContentsColor { });
    if (!color.isValid() || !color.isVisible())
        return { };
    auto [r, g, b, a] = color.toColorTypeLossy<SRGBA<float>>().resolved();
    return SkColor4f { r, g, b, a };
}

// What LAYER's one colour AUTHOR is now: by the rules for an area of a
// recording, on what lies beneath it (LOOKS: looked for again; what was
// found the last time otherwise, for a colour that is animated).
SkColor4f MlxDarkPage::solid(const GraphicsLayerCoordinated& layer, const SkColor4f& author, bool looks)
{
    auto rect = layer.contentsRect();
    auto size = SkSize::Make(rect.width(), rect.height());
    auto identifier = layer.coordinatedPlatformLayer().id();
    auto known = m_solids.find(identifier);
    if (known != m_solids.end() && known->value.looked == m_look && known->value.author == author.toSkColor() && known->value.size == size)
        return known->value.shown;
    // (A thousand on each other: each asks for the next, which it finds as
    // the last look had it before the stack runs out.)
    constexpr unsigned mostDeep = 16;
    if (m_solidDepth >= mostDeep)
        return known != m_solids.end() && known->value.author == author.toSkColor() ? known->value.shown : mlxForcedDarkColor(author);
    auto before = !looks && known != m_solids.end() ? known->value.place : std::nullopt;
    // (Known before the layers beneath are asked, of which one may ask back.)
    m_solids.set(identifier, Solid { author.toSkColor(), size, mlxForcedDarkColor(author), m_look });
    if (seenThrough(layer) != MlxDarkRecording::Seen::AsItIs) {
        m_solids.set(identifier, Solid { author.toSkColor(), size, author, m_look });
        return author;
    }
    MlxDarkPlace place { SkColors::kWhite, mlxForcedDarkColor(SkColors::kWhite), false };
    if (before)
        place = *before;
    else {
        ++m_solidDepth;
        std::vector<Beneath> beneath;
        collect(layer, rectOf(rect), beneath);
        --m_solidDepth;
        look(beneath, { rect.center().x(), rect.center().y() }, place);
        if (author.fA * opacityOf(layer) < 0.95f && size.width() >= 240 && size.height() >= 120)
            place = beneathVeil(beneath, rectOf(rect), place);
    }
    float whole = layer.size().width();
    for (auto* node = layer.parent(); node; node = node->parent())
        whole = std::max(whole, node->size().width());
    // (What lies on a bar may be layers beside it, not in it.)
    bool alone = layer.children().isEmpty() && size.width() <= 160;
    auto shown = mlxDarkFill({ author, size, whole, opacityOf(layer), !!layer.maskLayer(), alone }, place, m_palette);
    m_solids.set(identifier, Solid { author.toSkColor(), size, shown, m_look, place });
    return shown;
}

void MlxDarkPage::collectOne(const GraphicsLayer& layer, const SkMatrix& toIt, const SkRect& within, std::vector<Beneath>& found)
{
    if (!layer.contentsAreVisible())
        return;
    auto& coordinated = downcast<GraphicsLayerCoordinated>(layer);
    auto color = solidOf(coordinated);
    if (layer.opacity() < 0.5f && !color)
        return;
    auto add = [&](Beneath&& beneath, const SkRect& extent) {
        beneath.toIt = toIt;
        beneath.within = mappedBack(toIt, extent);
        if (beneath.within.intersect(within))
            found.push_back(beneath);
    };
    // A picture, a canvas or a video lies over what the layer draws, its
    // one colour beneath it.
    if (layer.usesContentsLayer())
        add({ .place = { SkColors::kGray, SkColors::kGray, true } }, rectOf(layer.contentsRect()));
    if (layer.drawsContent()) {
        auto entry = m_layers.find(coordinated.coordinatedPlatformLayer().id());
        if (entry != m_layers.end() && !entry->value->ground.isEmpty())
            add({ .ground = &entry->value->ground }, SkRect::MakeWH(layer.size().width(), layer.size().height()));
    }
    // (A dialog's veil: what is beneath it shows.)
    if (float alpha = color ? color->fA * layer.opacity() : 0; alpha >= 0.1f && SkRect::Intersects(mappedBack(toIt, rectOf(layer.contentsRect())), within)) {
        auto shown = solid(coordinated, *color);
        color->fA = shown.fA = 1;
        add({ .place = { *color, shown, false }, .alpha = alpha > 0.95f ? 1 : alpha }, rectOf(layer.contentsRect()));
    }
}

// LAYER (a child of the layer in whose children's coordinates TOPARENTS
// ends) and what is in it, the last painted first.
void MlxDarkPage::collectTree(const GraphicsLayer& layer, SkMatrix toParents, SkRect within, unsigned depth, std::vector<Beneath>& found)
{
    if (found.size() >= mostBeneath || depth > 100 || (layer.opacity() < 0.5f && !layer.children().isEmpty()))
        return;
    SkMatrix back;
    if (!toParent(layer).invert(&back))
        return;
    SkMatrix toIt = SkMatrix::Concat(back, toParents);
    if (layer.masksToBounds() && !within.intersect(mappedBack(toIt, SkRect::MakeWH(layer.size().width(), layer.size().height()))))
        return;
    auto& children = layer.children();
    if (!children.isEmpty()) {
        SkMatrix toChildren = toIt;
        toChildren.postTranslate(layer.boundsOrigin().x(), layer.boundsOrigin().y());
        for (size_t i = children.size(); i--;)
            collectTree(children[i], toChildren, within, depth + 1, found);
    }
    collectOne(layer, toIt, within, found);
}

// What lies beneath REGION of LAYER, the topmost first.
void MlxDarkPage::collect(const GraphicsLayer& layer, const SkRect& region, std::vector<Beneath>& found)
{
    SkMatrix toIt;
    const GraphicsLayer* node = &layer;
    while (auto* parent = node->parent()) {
        toIt = SkMatrix::Concat(toParent(*node), toIt);
        auto& children = parent->children();
        size_t index = children.findIf([&](auto& child) { return child.ptr() == node; });
        if (index == notFound)
            return; // (A mask's, a reflection's.)
        while (index--)
            collectTree(children[index], toIt, region, 0, found);
        toIt.postTranslate(-parent->boundsOrigin().x(), -parent->boundsOrigin().y());
        collectOne(*parent, toIt, region, found);
        if (found.size() >= mostBeneath)
            return;
        node = parent;
    }
}

bool MlxDarkPage::look(const std::vector<Beneath>& layers, SkPoint point, MlxDarkPlace& place)
{
    // The veils on the way down, laid over what is found, the lowest first.
    std::array<const Beneath*, 4> veils;
    size_t count = 0;
    auto over = [](SkColor4f color, float alpha, const SkColor4f& ground) {
        color.fA = alpha;
        return mlxDarkOver(color, ground);
    };
    auto veiled = [&] {
        while (count) {
            auto& veil = *veils[--count];
            place.author = over(veil.place.author, veil.alpha, place.author);
            place.shown = over(veil.place.shown, veil.alpha, place.shown);
        }
        return true;
    };
    for (auto& layer : layers) {
        auto& within = layer.within;
        if (point.fX < within.fLeft || point.fX >= within.fRight || point.fY < within.fTop || point.fY >= within.fBottom)
            continue;
        if (!layer.ground) {
            if (layer.alpha < 1 && count < veils.size()) {
                veils[count++] = &layer;
                continue;
            }
            place = layer.place;
            return veiled();
        }
        auto there = layer.toIt.mapPoint(point);
        if (auto* area = layer.ground->at(there.fX, there.fY)) {
            place = { SkColor4f::FromColor(area->author), SkColor4f::FromColor(area->shown), area->picture };
            return veiled();
        }
    }
    if (!count)
        return false;
    place = { SkColors::kWhite, mlxForcedDarkColor(SkColors::kWhite), false };
    return veiled();
}

// What a light veil over RECT lies on; PLACE where nothing is known.
MlxDarkPlace MlxDarkPage::beneathVeil(const std::vector<Beneath>& layers, const SkRect& rect, const MlxDarkPlace& place)
{
    constexpr int steps = 5;
    std::array<MlxDarkPlace, steps * steps> places;
    size_t count = 0;
    for (int i = 0; i < steps * steps; ++i)
        count += look(layers, { rect.fLeft + rect.width() * (i % steps + 0.5f) / steps, rect.fTop + rect.height() * (i / steps + 0.5f) / steps }, places[count]);
    return count ? places[mlxDarkBeneathVeil(places.data(), count)] : place;
}

// The area seen at POINT, its rectangle as the layer above has it; none
// where a veil or something else than an area is.
bool MlxDarkPage::lookForSheet(const std::vector<Beneath>& layers, SkPoint point, MlxDarkGround::Area& sheet)
{
    for (auto& layer : layers) {
        auto& within = layer.within;
        if (point.fX < within.fLeft || point.fX >= within.fRight || point.fY < within.fTop || point.fY >= within.fBottom)
            continue;
        if (!layer.ground)
            return false;
        auto there = layer.toIt.mapPoint(point);
        if (auto* area = layer.ground->at(there.fX, there.fY)) {
            sheet = *area;
            sheet.rect = mappedBack(layer.toIt, area->rect);
            return true;
        }
    }
    return false;
}

bool MlxDarkPage::beneath(const GraphicsLayer& layer, SkPoint point, const SkRect& own, MlxDarkPlace& place)
{
    auto entry = m_layers.find(downcast<GraphicsLayerCoordinated>(layer).coordinatedPlatformLayer().id());
    if (auto* area = entry == m_layers.end() ? nullptr : entry->value->ground.at(point.fX, point.fY)) {
        // (The thing's own ground is there too, if it is painted there.)
        if (own.makeOutset(1, 1).contains(area->rect))
            place = { SkColor4f::FromColor(area->beneathAuthor), SkColor4f::FromColor(area->beneathShown), false };
        else
            place = { SkColor4f::FromColor(area->author), SkColor4f::FromColor(area->shown), area->picture };
        return true;
    }
    std::vector<Beneath> layers;
    collect(layer, SkRect::MakeXYWH(point.fX - 1, point.fY - 1, 2, 2), layers);
    return look(layers, point, place);
}

// What the filters on LAYER and those around it make of black and white.
static MlxDarkRecording::Seen seenThrough(const GraphicsLayer& layer)
{
    double black = 0;
    double white = 1;
    bool any = false;
    for (auto* node = &layer; node; node = node->parent()) {
        for (auto& operation : node->filters()) {
            auto amount = [&] { return downcast<BasicComponentTransferFilterOperation>(operation.get()).amount(); };
            auto change = [&](auto&& of) {
                any = true;
                black = std::clamp(of(black), 0., 1.);
                white = std::clamp(of(white), 0., 1.);
            };
            switch (operation->type()) {
            case FilterOperation::Type::Invert:
                change([a = amount()](double v) { return a + v * (1 - 2 * a); });
                break;
            case FilterOperation::Type::Brightness:
                change([a = amount()](double v) { return v * a; });
                break;
            case FilterOperation::Type::Contrast:
                change([a = amount()](double v) { return (v - 0.5) * a + 0.5; });
                break;
            default:
                break;
            }
        }
    }
    if (!any)
        return MlxDarkRecording::Seen::AsItIs;
    if (black > white + 0.3)
        return MlxDarkRecording::Seen::Inverted;
    if (std::max(black, white) < 0.3)
        return MlxDarkRecording::Seen::Black;
    if (std::min(black, white) > 0.75)
        return MlxDarkRecording::Seen::White;
    return MlxDarkRecording::Seen::AsItIs;
}

// LAYER or the nearest around it that is laid on by a blend mode.
static const GraphicsLayer* blended(const GraphicsLayer& layer)
{
    for (auto* node = &layer; node; node = node->parent()) {
        if (node->blendMode() != BlendMode::Normal)
            return node;
    }
    return nullptr;
}

static const GraphicsLayer* filtered(const GraphicsLayer& layer)
{
    for (auto* node = &layer; node; node = node->parent()) {
        if (!node->filters().isEmpty())
            return node;
    }
    return nullptr;
}

static MlxDarkRecording::Laid laidBy(BlendMode mode)
{
    switch (mode) {
    case BlendMode::Normal:
    case BlendMode::Overlay:
    case BlendMode::HardLight:
    case BlendMode::SoftLight:
    case BlendMode::Luminosity:
    // (Two that fade into each other, a view transition's: both are dark.)
    case BlendMode::PlusLighter:
        return MlxDarkRecording::Laid::Over;
    case BlendMode::Multiply:
    case BlendMode::Darken:
    case BlendMode::ColorBurn:
    case BlendMode::PlusDarker:
        return MlxDarkRecording::Laid::Darkening;
    default:
        return MlxDarkRecording::Laid::Kept;
    }
}

void MlxDarkPage::darken(SkPictureRecorder& recorder, const GraphicsLayerCoordinated& layer, const IntRect& rect, float scale)
{
    // (A mask's shape is no colour.)
    if (layer.paintingPhase().containsAny({ GraphicsLayerPaintingPhase::Mask, GraphicsLayerPaintingPhase::ClipPath, GraphicsLayerPaintingPhase::ChildClippingMask }))
        return;
    m_painted = true;
    auto& entry = *m_layers.ensure(layer.coordinatedPlatformLayer().id(), [] {
        return std::make_unique<Layer>();
    }).iterator->value;
    entry.layer = &layer;
    MlxDarkRecording where;
    where.rect = SkRect::MakeXYWH(rect.x(), rect.y(), rect.width(), rect.height());
    where.layer = SkRect::MakeWH(layer.size().width() * scale, layer.size().height() * scale);
    where.scale = scale;
    where.ground = &entry.ground;
    where.pictures = &mlxDarkPictures;
    where.seen = seenThrough(layer);
    where.opacity = opacityOf(layer);
    if (auto* node = blended(layer)) {
        where.laid = laidBy(node->blendMode());
        entry.blended |= where.laid == MlxDarkRecording::Laid::Darkening;
    }
    entry.filtered |= where.seen != MlxDarkRecording::Seen::AsItIs;
    for (auto& kept : m_kept) {
        if (kept.layer == layer.coordinatedPlatformLayer().id())
            where.kept.push_back(kept.rect);
    }
    // (Collected when the first draw without a ground asks.)
    std::vector<Beneath> beneath;
    bool collected = false;
    auto region = SkRect::MakeXYWH(rect.x() / scale, rect.y() / scale, rect.width() / scale, rect.height() / scale);
    where.beneath = [&](SkPoint point, MlxDarkPlace& place) {
        if (!std::exchange(collected, true))
            collect(layer, region, beneath);
        return look(beneath, point, place);
    };
    // (Beside the layer as well, as far as a sheet may reach.)
    std::vector<Beneath> around;
    where.sheet = [&](SkPoint point, MlxDarkGround::Area& sheet) {
        if (around.empty())
            collect(layer, region.makeOutset(400, 400), around);
        return lookForSheet(around, point, sheet);
    };
    where.choose = [&](const SkRect& rect) {
        for (auto& lower : around) {
            if (lower.ground)
                lower.ground->choose(lower.toIt.mapRect(rect));
        }
    };
    auto outcome = mlxDarkenRecording(recorder, where, m_palette);
    // (A piece counts as much as it covers.)
    float whole = std::max(1.f, where.layer.width() * where.layer.height());
    float part = std::min(1.f, where.rect.width() * where.rect.height() / whole);
    if (part < 0.99f) {
        outcome.turned = entry.outcome.turned + (outcome.turned - entry.outcome.turned) * std::max(part, entry.area ? 0 : 1.f);
        outcome.pictures |= entry.outcome.pictures;
        outcome.groundTurned |= entry.outcome.groundTurned;
        outcome.invert |= entry.outcome.invert;
    }
    entry.area = whole / (scale * scale);
    entry.outcome = outcome;
}

// Whether LAYER may be painted again for its ground at NOW: at once, but
// ever more seldom when that does not end (a ground that is light and dark
// in turn, one that is found otherwise than it was when it was painted).
bool MlxDarkPage::repaints(Layer& layer, MonotonicTime now)
{
    if (now < layer.repaintNext)
        return false;
    layer.repaints = now - layer.repaintNext < 5_s ? std::min(layer.repaints + 1, 6u) : 0;
    layer.repaintNext = now + 250_ms * ((1 << layer.repaints) - 1);
    return true;
}

bool MlxDarkPage::didFlush(Page& page, const HashSet<Ref<CoordinatedPlatformLayer>>& layers)
{
    // What lies on another layer looks again at it: at once when something
    // was painted, else (things only moved) four times a second. (Where
    // that takes long, thousands of layers each looking through the
    // others, a tenth of the time at most.)
    auto now = MonotonicTime::now();
    bool looks = now - m_checked >= (m_painted ? m_pause : std::max(m_pause, Seconds { 250_ms }));
    if (looks) {
        m_painted = false;
        m_checked = now;
        ++m_look;
    }
    // Layers of one colour. (WebCore gives them the author's when it
    // changes.)
    for (auto& platformLayer : layers) {
        auto* layer = platformLayer->owner();
        auto author = layer ? solidOf(*layer) : std::nullopt;
        if (!author)
            continue;
        // (Between two looks: as the last one found.)
        auto known = m_solids.find(platformLayer->id());
        if (!looks && known != m_solids.end() && known->value.author == author->toSkColor())
            known->value.looked = m_look;
        auto shown = solid(*layer, *author, looks);
        Locker locker { platformLayer->lock() };
        platformLayer->setContentsColor(Color(SRGBA<float> { shown.fR, shown.fG, shown.fB, shown.fA }));
    }
    // Images that are layers of their own: what they lie on. (One shown
    // twice is changed for the first place found.)
    if (looks) {
        HashSet<uint32_t> said;
        for (auto& platformLayer : layers) {
            auto* layer = platformLayer->owner();
            RefPtr image = layer ? layer->*mlxDarkPrivateMember(MlxDarkContentsImage { }) : nullptr;
            if (!image || !image->platformImage() || !said.add(image->platformImage()->uniqueID()).isNewEntry)
                continue;
            auto rect = layer->contentsRect();
            std::vector<Beneath> beneath;
            collect(*layer, rectOf(rect), beneath);
            MlxDarkPlace place { SkColors::kWhite, mlxForcedDarkColor(SkColors::kWhite), false };
            look(beneath, { rect.center().x(), rect.center().y() }, place);
            MlxDarkCompositedImages::liesOn(image->platformImage()->uniqueID(), place.author, place.shown);
        }
    }
    auto took = [&] {
        auto time = MonotonicTime::now() - now;
        m_pause = time > 5_ms ? std::min(time * 10, Seconds { 10_s }) : 0_s;
    };
    if (m_layers.isEmpty()) {
        if (looks)
            took();
        return false;
    }
    // Layers laid on by a mode that darkens, over a ground that turned; and
    // those whose filter makes one dark shape of them.
    for (auto& entry : m_layers.values()) {
        if (entry->blended) {
            if (auto* node = blended(*entry->layer)) {
                auto mode = node->blendMode();
                if (entry->outcome.groundTurned)
                    mode = entry->outcome.pictures ? BlendMode::Normal : mode == BlendMode::Darken ? BlendMode::Lighten : BlendMode::Screen;
                auto& platformLayer = downcast<GraphicsLayerCoordinated>(*node).coordinatedPlatformLayer();
                Locker locker { platformLayer.lock() };
                platformLayer.setBlendMode(mode);
            } else
                entry->blended = false;
        }
        if (entry->filtered) {
            if (auto* node = filtered(*entry->layer)) {
                Vector<Ref<FilterOperation>> operations;
                for (auto& operation : node->filters())
                    operations.append(operation);
                if (entry->outcome.invert)
                    operations.append(BasicComponentTransferFilterOperation::create(0.93, FilterOperation::Type::Invert));
                auto& platformLayer = downcast<GraphicsLayerCoordinated>(*node).coordinatedPlatformLayer();
                Locker locker { platformLayer.lock() };
                platformLayer.setFilters(FilterOperations { WTF::move(operations) });
            } else
                entry->filtered = false;
        }
    }
    // (One update more after the last change, for the last look.)
    auto looksLater = [&](Seconds after) {
        if (std::exchange(*m_waits, true))
            return;
        RunLoop::mainSingleton().dispatchAfter(after, [page = WeakPtr { page }, waits = m_waits] {
            *waits = false;
            if (RefPtr protectedPage = page.get())
                protectedPage->scheduleRenderingUpdate({ });
        });
    };
    if (!looks) {
        looksLater(m_painted ? m_pause : std::max(m_pause, Seconds { 260_ms }));
        return false;
    }
    bool again = false;
    std::vector<Beneath> beneath;
    for (auto& entry : m_layers.values()) {
        if (auto rect = entry->ground.takeAgain(); !rect.isEmpty()) {
            const_cast<GraphicsLayerCoordinated*>(entry->layer)->setNeedsDisplayInRect(FloatRect(rect.fLeft, rect.fTop, rect.width(), rect.height()));
            again = true;
        }
        auto& places = entry->ground.foreign();
        if (places.empty())
            continue;
        beneath.clear();
        auto size = entry->layer->size();
        collect(*entry->layer, SkRect::MakeWH(size.width(), size.height()), beneath);
        bool inverted = entry->filtered && seenThrough(*entry->layer) == MlxDarkRecording::Seen::Inverted;
        for (auto& place : places) {
            MlxDarkPlace found;
            if (!look(beneath, place.point, found))
                continue;
            if (inverted) {
                found.author = { 1 - found.author.fR, 1 - found.author.fG, 1 - found.author.fB, 1 };
                found.shown = { 1 - found.shown.fR, 1 - found.shown.fG, 1 - found.shown.fB, 1 };
            }
            // (Another kind of ground, not another shade: nothing flickers.)
            auto apart = [&](SkColor before, const SkColor4f& after) {
                return m_palette.tone(SkColor4f::FromColor(before)).distance(m_palette.tone(after));
            };
            if (apart(place.author, found.author) > 0.25f || apart(place.shown, found.shown) > 0.18f) {
                // (All its places are found anew then: one in a part that is
                // not painted now, scrolled away, would ask for it for ever.)
                if (repaints(*entry, now)) {
                    entry->ground.forgetForeign();
                    const_cast<GraphicsLayerCoordinated*>(entry->layer)->setNeedsDisplay();
                    again = true;
                } else
                    looksLater(entry->repaintNext - now);
                break;
            }
        }
    }
    took();
    return again;
}

void MlxDarkPage::forget(PlatformLayerIdentifier identifier)
{
    m_solids.remove(identifier);
    m_kept.removeAllMatching([&](auto& kept) { return kept.layer == identifier; });
    m_layers.remove(identifier);
}

void MlxDarkPage::clear(const HashSet<Ref<CoordinatedPlatformLayer>>& layers)
{
    // (What was laid otherwise than the author has it, his way again.)
    for (auto& platformLayer : layers) {
        auto* layer = m_solids.contains(platformLayer->id()) ? platformLayer->owner() : nullptr;
        if (!layer)
            continue;
        Locker locker { platformLayer->lock() };
        platformLayer->setContentsColor(layer->*mlxDarkPrivateMember(MlxDarkContentsColor { }));
    }
    for (auto& entry : m_layers.values()) {
        entry->outcome = { };
        auto* blendedNode = entry->blended ? blended(*entry->layer) : nullptr;
        auto* filteredNode = entry->filtered ? filtered(*entry->layer) : nullptr;
        if (blendedNode) {
            auto& platformLayer = downcast<GraphicsLayerCoordinated>(*blendedNode).coordinatedPlatformLayer();
            Locker locker { platformLayer.lock() };
            platformLayer.setBlendMode(blendedNode->blendMode());
        }
        if (filteredNode) {
            auto& platformLayer = downcast<GraphicsLayerCoordinated>(*filteredNode).coordinatedPlatformLayer();
            Locker locker { platformLayer.lock() };
            platformLayer.setFilters(filteredNode->filters());
        }
    }
    m_layers.clear();
    m_solids.clear();
    m_kept.clear();
    m_keptStyle = 0;
}

float MlxDarkPage::darkened() const
{
    float turned = 0;
    float largest = 1;
    for (auto& entry : m_layers.values()) {
        turned += entry->outcome.turned * entry->area;
        largest = std::max(largest, entry->area);
    }
    return std::min(1.f, turned / largest);
}

// --- Parts that are to stay --------------------------------------------------

#if ENABLE(DARK_MODE_CSS)
static bool isKeptAbove(const RenderElement& renderer)
{
    CheckedPtr parent = renderer.parent();
    return parent && !is<RenderView>(*parent) && wantsLightOnly(*parent);
}
#endif

// (WebCore draws a scrollbar dark on a page whose own ground is dark: its
// overlay style is "light" then. No script sees that.)
bool MlxDarkPage::dressScrollbars(Page& page, bool dark)
{
    bool changed = false;
    for (RefPtr<Frame> frame = &page.mainFrame(); frame; frame = frame->tree().traverseNext()) {
        RefPtr local = dynamicDowncast<LocalFrame>(*frame);
        RefPtr view = local ? local->view() : nullptr;
        if (!view || !local->document())
            continue;
        bool turns = dark && (local->isMainFrame() || !mlxPageHasDarkDesign(*local->document()));
        if (!turns)
            view->recalculateScrollbarOverlayStyle();
        else if (!view->useDarkAppearanceForScrollbars()) {
            view->setScrollbarOverlayStyle(ScrollbarOverlayStyle::Light);
            view->setNeedsCompositingGeometryUpdate();
            changed = true;
        }
        auto* areas = view->scrollableAreas();
        if (!areas)
            continue;
        for (CheckedRef area : *areas) {
            CheckedPtr scrolled = dynamicDowncast<RenderLayerScrollableArea>(area.get());
            if (!scrolled)
                continue;
            auto style = turns ? ScrollbarOverlayStyle::Light : ScrollbarOverlayStyle::Default;
            if (scrolled->scrollbarOverlayStyle() == style || (turns && scrolled->useDarkAppearanceForScrollbars()))
                continue;
            scrolled->setScrollbarOverlayStyle(style);
            scrolled->layer().setNeedsCompositingGeometryUpdate();
            changed = true;
        }
    }
    return changed;
}

void MlxDarkPage::willRecord(Page& page)
{
#if ENABLE(DARK_MODE_CSS)
    // (Looked for when styles changed, twice a second at most: each
    // element is asked.)
    uint64_t version = 0;
    for (RefPtr<Frame> frame = &page.mainFrame(); frame; frame = frame->tree().traverseNext()) {
        if (RefPtr local = dynamicDowncast<LocalFrame>(*frame); local && local->document())
            version = version * 31 + local->document()->styleRecalcCount() + 1;
    }
    auto now = MonotonicTime::now();
    if (version == m_keptStyle || (m_keptStyle && now - m_keptSince < 500_ms))
        return;
    m_keptStyle = version;
    m_keptSince = now;
    m_kept.clear();
    auto keep = [&](const RenderElement& renderer, LayoutRect rect) {
        CheckedPtr container = renderer.containerForRepaint().renderer;
        if (!container || !container->layer() || !container->layer()->backing())
            return;
        rect = renderer.computeRectForRepaint(rect, container.get());
        auto& backing = *container->layer()->backing();
        auto add = [&](const GraphicsLayer* layer, LayoutSize moved = { }) {
            if (!layer)
                return;
            FloatRect place { rect };
            place.move(-layer->offsetFromRenderer());
            place.move(moved);
            m_kept.append({ downcast<GraphicsLayerCoordinated>(*layer).coordinatedPlatformLayer().id(), rectOf(place) });
        };
        add(backing.graphicsLayer());
        add(backing.foregroundLayer());
        if (auto* scrolled = backing.scrolledContentsLayer()) {
            ScrollOffset offset;
            if (auto* area = container->layer()->scrollableArea())
                offset = area->scrollOffset();
            add(scrolled, toLayoutSize(offset));
        }
    };
    for (RefPtr<Frame> frame = &page.mainFrame(); frame; frame = frame->tree().traverseNext()) {
        RefPtr local = dynamicDowncast<LocalFrame>(*frame);
        RefPtr document = local ? local->document() : nullptr;
        CheckedPtr view = document ? document->renderView() : nullptr;
        if (!view)
            continue;
        // A frame that is to stay: all of it, in its own layer or in the
        // page's around it.
        if (!local->isMainFrame() && mlxPageHasDarkDesign(*document)) {
            keep(*view, view->documentRect());
            if (CheckedPtr owner = local->ownerRenderer())
                keep(*owner, owner->borderBoundingBox());
            continue;
        }
        for (CheckedRef element : descendantsOfType<RenderElement>(*view)) {
            if (!wantsLightOnly(element.get()))
                continue;
            CheckedPtr box = dynamicDowncast<RenderBoxModelObject>(element.get());
            // (Also one in it with a layer of its own.)
            if (box && (!isKeptAbove(element.get()) || box->isComposited()))
                keep(element.get(), box->borderBoundingBox());
        }
    }
#else
    UNUSED_PARAM(page);
#endif
}

// --- Without layers ------------------------------------------------------------

MlxDarkModeCanvas::MlxDarkModeCanvas(SkCanvas& target, Beneath&& beneath)
    : m_target(target)
    , m_canvas(m_recorder.beginRecording(target.imageInfo().width(), target.imageInfo().height()))
    , m_beneath(WTF::move(beneath))
{
    m_canvas->setMatrix(target.getLocalToDevice());
}

MlxDarkModeCanvas::~MlxDarkModeCanvas()
{
    MlxDarkRecording where;
    where.rect = where.layer = SkRect::MakeWH(m_target.imageInfo().width(), m_target.imageInfo().height());
    where.scale = std::max(0.01f, m_target.getTotalMatrix().getScaleX());
    where.pictures = &mlxDarkPictures;
    where.beneath = m_beneath;
    MlxDarkPalette palette;
    mlxDarkenRecording(m_recorder, where, palette);
    auto picture = m_recorder.finishRecordingAsPicture();
    m_target.save();
    m_target.resetMatrix();
    m_target.drawPicture(picture);
    m_target.restore();
}

MlxDarkSnapshot::MlxDarkSnapshot(GraphicsContext& target, const RenderLayerModelObject& renderer, const IntRect& rect)
    : m_target(target)
{
    RefPtr page = renderer.document().page();
    auto* host = page ? static_cast<MlxLayerTreeHost*>(page->chrome().client().graphicsLayerFactory()) : nullptr;
    if (!host || !host->paintsForcedDark() || !target.hasPlatformContext())
        return;
    MlxDarkModeCanvas::Beneath beneath;
    // (The whole page lies on its own ground; what is taken out of it, on
    // what is painted around it: white words of a dark header stay white.)
    if (CheckedPtr container = renderer.containerForRepaint().renderer; container && !is<RenderView>(renderer) && container->layer() && container->layer()->backing()) {
        auto& backing = *container->layer()->backing();
        auto* layer = backing.scrolledContentsLayer() ? backing.scrolledContentsLayer() : backing.graphicsLayer();
        if (layer) {
            FloatRect place { renderer.computeRectForRepaint(LayoutRect(rect), container.get()) };
            place.move(-layer->offsetFromRenderer());
            if (auto* area = layer == backing.scrolledContentsLayer() ? container->layer()->scrollableArea() : nullptr)
                place.move(toFloatSize(FloatPoint(area->scrollOffset())));
            beneath = [&dark = host->darkPage(), layer, own = rectOf(place)](SkPoint point, MlxDarkPlace& found) {
                return dark.beneath(*layer, { point.fX + own.fLeft, point.fY + own.fTop }, own, found);
            };
        }
    }
    m_dark = std::make_unique<MlxDarkModeCanvas>(*target.platformContext(), WTF::move(beneath));
    m_context = std::make_unique<GraphicsContextSkia>(*m_dark, RenderingMode::Unaccelerated, RenderingPurpose::Snapshot);
}

MlxDarkSnapshot::~MlxDarkSnapshot() = default;

} // namespace WebCore

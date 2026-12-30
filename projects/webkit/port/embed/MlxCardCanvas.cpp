// A host's frames on the graphics card without a graphics ring:
// MlxCardCanvas.h says what; the painter is libmlxwebport's
// (projects/webkit/port/mlx/card, port/MlxWebCard.h).
#include "config.h"
#include "MlxCardCanvas.h"
#include "MlxPicture.h"

#if USE(COORDINATED_GRAPHICS) && USE(SKIA)
#include "port/platform/graphics/mlx/PlatformDisplayMlx.h"
#include <array>
#include <atomic>
#include <cmath>
#include <port/MlxWebCard.h>
#include <stdlib.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkBlendMode.h>
#include <skia/core/SkBlender.h>
#include <skia/core/SkCanvas.h>
#include <skia/core/SkCanvasVirtualEnforcer.h>
#include <skia/core/SkColorFilter.h>
#include <skia/core/SkColorSpace.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkPath.h>
#include <skia/core/SkPicture.h>
#include <skia/core/SkPictureRecorder.h>
#include <skia/core/SkPixmap.h>
#include <skia/core/SkRRect.h>
#include <skia/core/SkShader.h>
#include <skia/utils/SkNWayCanvas.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include <wtf/HashMap.h>
#include <wtf/Lock.h>
#include <wtf/MonotonicTime.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/SetForScope.h>
#include <wtf/Vector.h>
#include <wtf/text/MakeString.h>

namespace WebCore {

// ---------------------------------------------------------------------------
// The process's card

// Keys of the painter's pictures: an SkImage's unique id, which is the
// process's, or one of these (a host's frame and its last one's pixels).
static constexpr uint64_t ownKeys = uint64_t { 1 } << 40;

class MlxCard {
public:
    static MlxCard& singleton()
    {
        static NeverDestroyed<MlxCard> card;
        return card;
    }

    // The painter, opened at the first call; 0 for good once it is off.
    size_t open(bool says) WTF_REQUIRES_LOCK(m_lock)
    {
        if (m_tried)
            return m_card;
        m_tried = true;
        // (A driver of the processor's only where one asks for the card:
        // the kernels on it are slower than Skia.)
        const char* mode = getenv("MLX_COMPOSITING");
        bool asked = mode && !strcmp(mode, "card");
        char reason[400] = "";
        m_card = mlxweb_card_open(asked, reason, sizeof(reason));
        says = says || asked || getenv("MLX_TRACE_COMPOSITOR");
        if (m_card && says)
            mlxSayOfGPU(makeString("compositing on the card: "_s, String::fromUTF8(mlxweb_card_name(m_card)), mlxweb_card_own(m_card) ? " (our driver)"_s : ""_s, "; the tiles are painted by the processor"_s).utf8().data());
        else if (says)
            mlxSayOfGPU(makeString("compositing on the processor: the card canvas is off: "_s, String::fromUTF8(reason)).utf8().data());
        m_off = !m_card;
        return m_card;
    }

    // The card is done with: why, or what the painter says.
    void turnOff(const char* reason) WTF_REQUIRES_LOCK(m_lock)
    {
        if (!m_card)
            return;
        char text[400] = "";
        if (!reason) {
            mlxweb_card_why(m_card, text, sizeof(text));
            reason = text;
        }
        mlxSayOfGPU(makeString("compositing on the processor from here on: the card canvas is off: "_s, String::fromUTF8(reason)).utf8().data());
        mlxweb_card_close(m_card);
        m_card = 0;
        m_off = true;
    }

    bool off() const { return m_off.load(); }

    // The pages of frames that go: the card lets go of all it was given
    // (and takes those that stay again with their next frame).
    void dropPages()
    {
        Locker locker { m_lock };
        if (m_card)
            mlxweb_card_drop_windows(m_card);
    }

    uint64_t newKey() { return ownKeys + m_keys++; }

    // A picture that goes (0: none).
    void forget(uint64_t& key)
    {
        Locker locker { m_lock };
        if (m_card && key)
            mlxweb_card_forget(m_card, key);
        key = 0;
    }

    // A frame that goes to the processor, WHY: the first of each reason is
    // said, and then every tenfold of them.
    void count(const char* why) WTF_REQUIRES_LOCK(m_lock)
    {
        size_t index = m_reasons.findIf([&](auto& each) { return !strcmp(each.first, why); });
        if (index == notFound) {
            index = m_reasons.size();
            m_reasons.append({ why, 0 });
        }
        unsigned count = ++m_reasons[index].second;
        for (unsigned power = 1; power <= count; power *= 10) {
            if (power == count)
                fprintf(stderr, "compositing on the processor for %u frame%s so far: the card canvas does not know %s\n", count, count == 1 ? "" : "s", why);
        }
    }

    // Which image a new one follows, the newest last.
    struct Follow {
        uint32_t before;
        uint32_t after;
        int top;
        int bottom;
    };
    Lock m_followsLock;
    Vector<Follow> m_follows WTF_GUARDED_BY_LOCK(m_followsLock);

    Lock m_lock;

private:
    size_t m_card WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    bool m_tried WTF_GUARDED_BY_LOCK(m_lock) { false };
    std::atomic<bool> m_off { false };
    std::atomic<uint64_t> m_keys { 0 };
    // (Literals, but for the names of blend modes, which are Skia's.)
    Vector<std::pair<const char*, unsigned>> m_reasons WTF_GUARDED_BY_LOCK(m_lock);
};

void mlxCardImageFollows(uint32_t before, uint32_t after, int top, int bottom)
{
    auto& card = MlxCard::singleton();
    if (card.off() || top >= bottom)
        return;
    Locker locker { card.m_followsLock };
    if (card.m_follows.size() >= 256)
        card.m_follows.removeAt(0, 128);
    card.m_follows.append({ before, after, top, bottom });
}

// ---------------------------------------------------------------------------
// What a frame is made of

// How much of each pixel a clip leaves, where it is not a rectangle of
// whole pixels: Skia's own coverage, drawn into a canvas of bytes.
struct MlxCardCover {
    // Rows of the clip's box: all covered, none, or with bytes of their own
    // (in BYTES from FIRST on, rows STRIDE apart).
    struct Band {
        int top;
        int bottom;
        enum class Kind : uint8_t { None, Whole, Part } kind;
        size_t first;
    };
    uint64_t clip;
    SkIRect box;
    Vector<Band> bands;
    Vector<uint8_t> bytes;
    size_t stride;
    uint64_t used;
};

// One rectangle of the frame painted one way.
struct MlxCardOp {
    // The quad's numbers (card/layout.mlx): a value at the centre of the
    // frame's pixel (0, 0), and what it grows by across and down.
    struct Plane {
        double at { 0 };
        double across { 0 };
        double down { 0 };
    };
    bool quad { false };
    // (Skia blends it with its other pipeline: a picture not in N32, or a
    // pattern.)
    bool converted { false };
    SkIRect box;
    sk_sp<SkImage> image;
    uint32_t flags { 0 };
    uint32_t color { 0 };
    // The sprite's: the image's pixel for the box's first, the opacity.
    int x { 0 };
    int y { 0 };
    uint32_t scale { 256 };
    // The quad's.
    uint32_t alpha { 32768 };
    Plane u;
    Plane v;
    Plane e;
    Plane f;
    double wide { 0 };
    double high { 0 };
    SkIRect reads { SkIRect::MakeEmpty() };
    // (Which of the matrices, which cover and the byte of it that the
    // box's first pixel has.)
    int matrix { -1 };
    int cover { -1 };
    size_t coverByte { 0 };
};

// The kinds of drawing a frame was made of, for what is checked.
enum : unsigned {
    KindScaled = 1,
    KindTurned = 2,
    KindEdges = 4,
    KindMasked = 8,
    KindMatrix = 16,
    KindOpacity = 32,
    KindConverted = 64,
    // (An edge that is not antialiased, and on no whole pixel.)
    KindHard = 128,
};

// Skia calls this what the frame paints with; nothing is drawn but the
// coverage of clips.
class MlxCardRecorder final : public SkCanvasVirtualEnforcer<SkNWayCanvas> {
    // (Not the enforcer: what it asks for is pure in it.)
    using Base = SkNWayCanvas;
public:
    explicit MlxCardRecorder(const IntSize& size)
        : SkCanvasVirtualEnforcer<SkNWayCanvas>(size.width(), size.height())
        , m_frame(SkIRect::MakeWH(size.width(), size.height()))
        , m_coverage(FillWith { }, static_cast<size_t>(size.width()) * size.height(), 0)
    {
    }

    void begin()
    {
        m_shadow = SkCanvas::MakeRasterDirect(SkImageInfo::MakeA8(m_frame.width(), m_frame.height()), m_coverage.mutableSpan().data(), m_frame.width());
        removeAll();
        addCanvas(m_pictures.beginRecording(SkRect::Make(m_frame)));
        m_clips = { 1 };
        ops.shrink(0);
        matrices.shrink(0);
        painted = std::nullopt;
        began = false;
        unknown = nullptr;
        kinds = 0;
        turnedEdges = 0;
        ++m_frames;
        // (Covers of clips that no frame has any more.)
        covers.removeAllMatching([&](auto& each) { return each.used + 2 < m_frames; });
        m_level = getSaveCount();
        save();
    }

    sk_sp<SkPicture> end()
    {
        restoreToCount(m_level);
        removeAll();
        m_shadow = nullptr;
        return m_pictures.finishRecordingAsPicture();
    }

    const SkIRect& frame() const { return m_frame; }

    Vector<MlxCardOp> ops;
    Vector<std::array<uint32_t, 20>> matrices;
    Vector<MlxCardCover> covers;
    // The region that the first drawing fills (none: all of it), the frame
    // painted from there on.
    std::optional<SkRegion> painted;
    bool began { false };
    // The first call the card does not know.
    const char* unknown { nullptr };
    unsigned kinds { 0 };
    // (How long the hard and the turned edges are together, in pixels.)
    int turnedEdges { 0 };

private:
    void giveUp(const char* what)
    {
        began = true;
        if (!unknown)
            unknown = what;
    }

    // ---- The matrix and the clip, followed by the canvas of bytes.
    void willSave() override
    {
        Base::willSave();
        if (m_shadow)
            m_shadow->save();
        m_clips.append(m_clips.last());
    }
    void willRestore() override
    {
        Base::willRestore();
        if (m_shadow)
            m_shadow->restore();
        if (m_clips.size() > 1)
            m_clips.removeLast();
    }
    void didConcat44(const SkM44& matrix) override
    {
        Base::didConcat44(matrix);
        if (m_shadow)
            m_shadow->concat(matrix);
    }
    void didSetM44(const SkM44& matrix) override
    {
        Base::didSetM44(matrix);
        if (m_shadow)
            m_shadow->setMatrix(matrix);
    }
    void didScale(SkScalar x, SkScalar y) override
    {
        Base::didScale(x, y);
        if (m_shadow)
            m_shadow->scale(x, y);
    }
    void didTranslate(SkScalar x, SkScalar y) override
    {
        Base::didTranslate(x, y);
        if (m_shadow)
            m_shadow->translate(x, y);
    }

    // (A clip is named by a hash of all that made it, so that the coverage
    // of one is found again, in this frame and the next.)
    void mix(const void* bytes, size_t size)
    {
        uint64_t hash = m_clips.last();
        auto* each = static_cast<const uint8_t*>(bytes);
        for (size_t i = 0; i < size; ++i)
            hash = (hash ^ each[i]) * 1099511628211u;
        m_clips.last() = hash;
    }
    void mixClip(unsigned kind, SkClipOp op, ClipEdgeStyle style)
    {
        unsigned what[3] = { kind, static_cast<unsigned>(op), static_cast<unsigned>(style) };
        mix(what, sizeof(what));
        SkScalar matrix[9];
        getTotalMatrix().get9(matrix);
        mix(matrix, sizeof(matrix));
    }
    void onClipRect(const SkRect& rect, SkClipOp op, ClipEdgeStyle style) override
    {
        Base::onClipRect(rect, op, style);
        if (!m_shadow)
            return;
        m_shadow->clipRect(rect, op, style == kSoft_ClipEdgeStyle);
        mixClip(1, op, style);
        mix(&rect, sizeof(rect));
    }
    void onClipRRect(const SkRRect& rect, SkClipOp op, ClipEdgeStyle style) override
    {
        Base::onClipRRect(rect, op, style);
        if (!m_shadow)
            return;
        m_shadow->clipRRect(rect, op, style == kSoft_ClipEdgeStyle);
        mixClip(2, op, style);
        std::array<uint8_t, SkRRect::kSizeInMemory> bytes;
        rect.writeToMemory(bytes.data());
        mix(bytes.data(), bytes.size());
    }
    void onClipPath(const SkPath& path, SkClipOp op, ClipEdgeStyle style) override
    {
        Base::onClipPath(path, op, style);
        if (!m_shadow)
            return;
        m_shadow->clipPath(path, op, style == kSoft_ClipEdgeStyle);
        mixClip(3 + 16 * static_cast<unsigned>(path.getFillType()), op, style);
        mix(path.points().data(), path.points().size() * sizeof(SkPoint));
        mix(path.verbs().data(), path.verbs().size() * sizeof(SkPathVerb));
        mix(path.conicWeights().data(), path.conicWeights().size() * sizeof(float));
    }
    void onClipShader(sk_sp<SkShader> shader, SkClipOp op) override
    {
        Base::onClipShader(shader, op);
        if (!m_shadow)
            return;
        mixClip(4, op, kHard_ClipEdgeStyle);
        // (A mask's image; any other shader is one of its own.)
        SkMatrix local;
        SkTileMode modes[2];
        if (auto* image = shader ? shader->isAImage(&local, modes) : nullptr) {
            uint32_t what[3] = { image->uniqueID(), static_cast<uint32_t>(modes[0]), static_cast<uint32_t>(modes[1]) };
            mix(what, sizeof(what));
            SkScalar matrix[9];
            local.get9(matrix);
            mix(matrix, sizeof(matrix));
        } else {
            uint64_t what[2] = { m_frames, ++m_shaders };
            mix(what, sizeof(what));
        }
        m_shadow->clipShader(WTF::move(shader), op);
    }
    void onClipRegion(const SkRegion& region, SkClipOp op) override
    {
        Base::onClipRegion(region, op);
        if (!m_shadow)
            return;
        m_shadow->clipRegion(region, op);
        mixClip(5, op, kHard_ClipEdgeStyle);
        for (SkRegion::Iterator each(region); !each.done(); each.next())
            mix(&each.rect(), sizeof(SkIRect));
    }
    void onResetClip() override
    {
        Base::onResetClip();
        giveUp("a clip that is taken back");
    }

    // The coverage of the clip as it is, over its box.
    size_t coverOfClip()
    {
        auto box = m_shadow->getDeviceClipBounds();
        for (size_t i = 0; i < covers.size(); ++i) {
            if (covers[i].clip == m_clips.last() && covers[i].box == box) {
                covers[i].used = m_frames;
                return i;
            }
        }
        size_t width = m_frame.width();
        auto* pixels = m_coverage.mutableSpan().data();
        for (int y = box.fTop; y < box.fBottom; ++y)
            memset(pixels + y * width + box.fLeft, 0, box.width());
        {
            SkAutoCanvasRestore restore(m_shadow.get(), true);
            m_shadow->resetMatrix();
            SkPaint white;
            white.setColor(SK_ColorWHITE);
            m_shadow->drawPaint(white);
        }
        MlxCardCover cover { m_clips.last(), box, { }, { }, static_cast<size_t>(box.width() + 3) & ~static_cast<size_t>(3), m_frames };
        size_t columns = box.width();
        for (int y = box.fTop; y < box.fBottom; ++y) {
            auto* row = pixels + y * width + box.fLeft;
            auto kind = MlxCardCover::Band::Kind::Part;
            if (!memcmp(row, row + 1, columns - 1)) {
                if (row[0] == 255)
                    kind = MlxCardCover::Band::Kind::Whole;
                else if (!row[0])
                    kind = MlxCardCover::Band::Kind::None;
            }
            if (cover.bands.isEmpty() || cover.bands.last().kind != kind)
                cover.bands.append({ y, y, kind, cover.bytes.size() });
            cover.bands.last().bottom = y + 1;
            if (kind == MlxCardCover::Band::Kind::Part) {
                size_t at = cover.bytes.size();
                cover.bytes.grow(at + cover.stride);
                memcpy(cover.bytes.mutableSpan().data() + at, row, columns);
                memset(cover.bytes.mutableSpan().data() + at + columns, 0, cover.stride - columns);
            }
        }
        covers.append(WTF::move(cover));
        return covers.size() - 1;
    }

    // ---- The operations.

    // OP painted where the clip lets it: once, or in the rows of a clip
    // that is no rectangle. (A sprite with a coverage is a quad.)
    void put(MlxCardOp&& op)
    {
        auto clip = m_shadow->getDeviceClipBounds();
        SkIRect box;
        if (!box.intersect(op.box, clip))
            return;
        moveTo(op, box);
        if (m_shadow->isClipRect()) {
            note(op);
            ops.append(WTF::move(op));
            return;
        }
        size_t index = coverOfClip();
        // (Not a reference: the covers do not grow below, the operations do.)
        const auto& cover = covers[index];
        for (const auto& band : cover.bands) {
            SkIRect rows = SkIRect::MakeLTRB(box.fLeft, band.top, box.fRight, band.bottom);
            if (band.kind == MlxCardCover::Band::Kind::None || !rows.intersect(box))
                continue;
            MlxCardOp part = op;
            moveTo(part, rows);
            if (band.kind == MlxCardCover::Band::Kind::Part) {
                if (!asQuad(part))
                    return;
                part.flags |= MLXWEB_CARD_QUAD_MASKED;
                part.cover = index;
                part.coverByte = band.first + (rows.fTop - band.top) * cover.stride + (rows.fLeft - cover.box.fLeft);
            }
            note(part);
            ops.append(WTF::move(part));
        }
    }

    static void moveTo(MlxCardOp& op, const SkIRect& box)
    {
        op.x += box.fLeft - op.box.fLeft;
        op.y += box.fTop - op.box.fTop;
        op.box = box;
    }

    bool asQuad(MlxCardOp& op)
    {
        if (op.quad)
            return true;
        op.quad = true;
        uint32_t flags = op.flags;
        op.flags = 0;
        if (flags & MLXWEB_CARD_SPRITE_SOLID) {
            // (A colour that replaces what is there is that colour over it
            // when it is opaque.)
            if ((flags & MLXWEB_CARD_SPRITE_COPIES) && op.color >> 24 != 255) {
                giveUp("a clear colour under a clip that is no rectangle");
                return false;
            }
            op.flags = MLXWEB_CARD_QUAD_SOLID;
            return true;
        }
        if (flags & MLXWEB_CARD_SPRITE_OPAQUE)
            op.flags |= MLXWEB_CARD_QUAD_OPAQUE;
        else if (flags & MLXWEB_CARD_SPRITE_COPIES)
            op.flags |= MLXWEB_CARD_QUAD_REPLACES;
        op.alpha = ((op.scale - 1) * 32768 + 127) / 255;
        op.u = { op.x - op.box.fLeft + 0.5, 1, 0 };
        op.v = { op.y - op.box.fTop + 0.5, 0, 1 };
        op.reads = op.image->bounds();
        return true;
    }

    void note(const MlxCardOp& op)
    {
        unsigned kinds = kindsOf(op);
        this->kinds |= kinds;
        if (kinds & KindHard || (op.quad && op.e.down))
            turnedEdges += 2 * (op.box.width() + op.box.height());
    }

public:
    static unsigned kindsOf(const MlxCardOp& op)
    {
        unsigned kinds = 0;
        if (op.converted)
            kinds |= KindConverted;
        if (!op.quad) {
            if (op.scale != 256 || (op.flags & (MLXWEB_CARD_SPRITE_SOLID | MLXWEB_CARD_SPRITE_COPIES)) == MLXWEB_CARD_SPRITE_SOLID)
                kinds |= KindOpacity;
            return kinds;
        }
        if (op.alpha != 32768 || ((op.flags & MLXWEB_CARD_QUAD_SOLID) && op.color >> 24 != 255))
            kinds |= KindOpacity;
        if (op.flags & MLXWEB_CARD_QUAD_BILINEAR)
            kinds |= KindScaled;
        if (op.u.down || op.e.down)
            kinds |= KindTurned;
        if (op.flags & MLXWEB_CARD_QUAD_EDGES)
            kinds |= KindEdges;
        if (op.flags & MLXWEB_CARD_QUAD_HARD)
            kinds |= KindHard;
        if (op.flags & MLXWEB_CARD_QUAD_MASKED)
            kinds |= KindMasked;
        if (op.flags & MLXWEB_CARD_QUAD_MATRIX)
            kinds |= KindMatrix;
        return kinds;
    }

    // How far a channel of the card's frame may be from Skia's where all
    // is right. Sprites are Skia's to the bit, faded ones within one. What
    // is sampled is within three of it, and an edge's coverage within
    // twelve, a turned one's (a pixel's distance from the edge, not the
    // area of it that is inside) within twenty-eight. Of what is drawn over
    // one another each adds its own.
    int allowed() const
    {
        constexpr int mostAllowed = 40;
        int most = 0;
        Vector<int> own;
        own.reserveInitialCapacity(ops.size());
        for (const auto& op : ops) {
            unsigned kinds = kindsOf(op);
            int here = 0;
            if (kinds & KindEdges && kinds & KindTurned)
                here = 28;
            else if (kinds & (KindEdges | KindMasked | KindTurned))
                here = 12;
            else if (kinds & (KindScaled | KindMatrix | KindConverted))
                here = 3;
            else if (kinds)
                here = 1;
            own.append(here);
            for (size_t i = 0; here && here < mostAllowed && i + 1 < own.size(); ++i) {
                if (own[i] && SkIRect::Intersects(ops[i].box, op.box))
                    here += own[i];
            }
            most = std::max(most, std::min(here, mostAllowed));
        }
        return most;
    }

private:
    // Where RECT lands under MATRIX, in OP: its box, and the edges when
    // they do not lie on whole pixels. False when nothing of it shows or
    // the card cannot.
    bool place(MlxCardOp& op, const SkMatrix& matrix, const SkRect& rect, bool antialias)
    {
        if (matrix.hasPerspective()) {
            giveUp("a perspective");
            return false;
        }
        if (matrix.rectStaysRect()) {
            auto device = matrix.mapRect(rect);
            auto rounded = device.round();
            if (!antialias || SkRect::Make(rounded) == device) {
                op.box = rounded;
                return !op.box.isEmpty() && op.box.intersect(m_frame);
            }
            // (An edge further out than two pixels is as good as one
            // there, and a ground tens of thousands of pixels high has no
            // number of the card's.)
            if (!device.intersect(SkRect::Make(m_frame.makeOutset(2, 2))))
                return false;
            op.quad = true;
            op.flags |= MLXWEB_CARD_QUAD_EDGES;
            op.box = device.roundOut();
            op.e = { 0.5 - device.fLeft, 1, 0 };
            op.f = { 0.5 - device.fTop, 0, 1 };
            op.wide = device.width();
            op.high = device.height();
            return !op.box.isEmpty() && op.box.intersect(m_frame);
        }
        // A quad turned or skewed: how far a pixel's centre is from its
        // left and its upper edge, in the frame's pixels.
        double inverse[6];
        if (!invert(matrix, inverse))
            return false;
        double across = std::hypot(inverse[0], inverse[1]);
        double down = std::hypot(inverse[3], inverse[4]);
        op.quad = true;
        op.flags |= antialias ? MLXWEB_CARD_QUAD_EDGES : MLXWEB_CARD_QUAD_HARD;
        op.e = planeOf(inverse, -rect.fLeft, 1 / across);
        op.f = planeOf(inverse + 3, -rect.fTop, 1 / down);
        op.wide = rect.width() / across;
        op.high = rect.height() / down;
        if (!antialias) {
            // Skia cuts the corners to 64ths of a pixel, towards nought:
            // half of one on the average. And a hair more on each side:
            // what is drawn like this are tiles that meet, and a pixel's
            // centre on their seam is in one of them at least.
            constexpr double hair = 1.0 / 2048;
            op.e.at += (op.e.across + op.e.down) / 128 + hair;
            op.f.at += (op.f.across + op.f.down) / 128 + hair;
            op.wide += 2 * hair;
            op.high += 2 * hair;
        }
        op.box = matrix.mapRect(rect).roundOut();
        return op.wide > 0 && op.high > 0 && !op.box.isEmpty() && op.box.intersect(m_frame);
    }

    static MlxCardOp::Plane planeOf(const double* row, double offset, double scale)
    {
        return { ((row[0] + row[1]) / 2 + row[2] + offset) * scale, row[0] * scale, row[1] * scale };
    }

    // The inverse of MATRIX, which has no perspective: two rows of three.
    static bool invert(const SkMatrix& matrix, double inverse[6])
    {
        double a = matrix.getScaleX(), b = matrix.getSkewX(), c = matrix.getTranslateX();
        double d = matrix.getSkewY(), e = matrix.getScaleY(), f = matrix.getTranslateY();
        double determinant = a * e - b * d;
        if (!std::isfinite(determinant) || std::abs(determinant) < 1e-12)
            return false;
        inverse[0] = e / determinant;
        inverse[1] = -b / determinant;
        inverse[2] = (b * f - c * e) / determinant;
        inverse[3] = -d / determinant;
        inverse[4] = a / determinant;
        inverse[5] = (c * d - a * f) / determinant;
        return true;
    }

    // RECT in a colour.
    void solid(const SkMatrix& matrix, const SkRect& rect, const SkPaint& paint)
    {
        auto mode = paint.asBlendMode();
        if (paint.getStyle() != SkPaint::kFill_Style || paint.getPathEffect())
            return giveUp("a rectangle's outline");
        if (paint.getMaskFilter() || paint.getImageFilter())
            return giveUp("a filter on a rectangle");
        if (!mode || (*mode != SkBlendMode::kSrcOver && *mode != SkBlendMode::kSrc && *mode != SkBlendMode::kClear))
            return giveUp(mode ? SkBlendMode_Name(*mode) : "a blender");
        MlxCardOp op;
        op.flags = MLXWEB_CARD_SPRITE_SOLID;
        if (!place(op, matrix, rect, paint.isAntiAlias()))
            return;
        SkColor4f color = paint.getColor4f();
        if (auto* filter = paint.getColorFilter())
            color = filter->filterColor4f(color, colorSpace(), colorSpace());
        op.color = *mode == SkBlendMode::kClear ? 0 : SkPreMultiplyColor(color.toSkColor());
        bool replaces = *mode != SkBlendMode::kSrcOver || op.color >> 24 == 255;
        if (!replaces && !op.color)
            return;
        if (op.quad) {
            if (*mode != SkBlendMode::kSrcOver && op.color >> 24 != 255)
                return giveUp("a clear colour with soft edges");
            op.flags = (op.flags & ~MLXWEB_CARD_SPRITE_SOLID) | MLXWEB_CARD_QUAD_SOLID;
        } else if (replaces)
            op.flags |= MLXWEB_CARD_SPRITE_COPIES;
        put(WTF::move(op));
    }

    static SkColorSpace* colorSpace()
    {
        static NeverDestroyed<sk_sp<SkColorSpace>> space { SkColorSpace::MakeSRGB() };
        return space->get();
    }

    // IMAGE's part SOURCE into DESTINATION under MATRIX.
    void picture(const SkMatrix& matrix, const SkImage* image, SkRect source, SkRect destination, const SkSamplingOptions& sampling, const SkPaint* paint, float opacity, bool antialias, SrcRectConstraint constraint)
    {
        if (!image)
            return;
        auto mode = paint ? paint->asBlendMode() : std::optional<SkBlendMode>(SkBlendMode::kSrcOver);
        if (paint && (paint->getMaskFilter() || paint->getImageFilter()))
            return giveUp("a filter on an image");
        if (!mode || (*mode != SkBlendMode::kSrcOver && *mode != SkBlendMode::kSrc))
            return giveUp(mode ? SkBlendMode_Name(*mode) : "a blender");
        if (image->isAlphaOnly())
            return giveUp("an image of alpha alone");
        if (image->width() > MLXWEB_CARD_MOST_SIDE || image->height() > MLXWEB_CARD_MOST_SIDE || static_cast<int64_t>(image->width()) * image->height() > MLXWEB_CARD_MOST_PIXELS)
            return giveUp("an image as large as that");
        if (sampling.useCubic || sampling.isAniso() || sampling.mipmap != SkMipmapMode::kNone)
            return giveUp("a cubic or a mipmapped image");
        if (matrix.hasPerspective())
            return giveUp("a perspective");
        if (paint)
            opacity *= paint->getAlphaf();
        opacity = std::clamp(opacity, 0.0f, 1.0f);
        if (*mode == SkBlendMode::kSrcOver && !(opacity > 0))
            return;
        // (As SkBitmapDevice::drawImageRect: what is of the image.)
        auto bounds = SkRect::Make(image->bounds());
        auto fromSource = SkMatrix::RectToRectOrIdentity(source, destination);
        if (!bounds.contains(source)) {
            if (!source.intersect(bounds))
                return;
            destination = fromSource.mapRect(source);
        }
        auto whole = SkMatrix::Concat(matrix, fromSource);
        MlxCardOp op;
        op.image = sk_ref_sp(image);
        op.converted = m_patterns || image->colorType() != kN32_SkColorType;
        if (!place(op, matrix, destination, antialias))
            return;
        bool matrixed = false;
        if (paint && paint->getColorFilter()) {
            float values[20];
            if (!paint->getColorFilter()->asAColorMatrix(values))
                return giveUp("a colour filter that is no matrix");
            // (Coefficients in 2^12ths, what is added in 2^15ths.)
            std::array<uint32_t, 20> words;
            for (unsigned i = 0; i < 20; ++i) {
                float value = i % 5 == 4 ? values[i] * 32768 : values[i] * 4096;
                if (!(std::abs(value) < (i % 5 == 4 ? 65536 * 4 : 32768)))
                    return giveUp("a colour matrix with large numbers");
                words[i] = static_cast<uint32_t>(static_cast<int32_t>(std::lround(value)));
            }
            op.matrix = matrices.size();
            matrices.append(words);
            matrixed = true;
        }
        bool linear = sampling.filter == SkFilterMode::kLinear;
        double inverse[6];
        if (!invert(whole, inverse))
            return;
        bool moves = std::abs(whole.getScaleX() - 1) < 1e-6 && std::abs(whole.getScaleY() - 1) < 1e-6 && !whole.getSkewX() && !whole.getSkewY();
        if (moves && linear && std::abs(whole.getTranslateX() - std::round(whole.getTranslateX())) < 1.0f / 1024 && std::abs(whole.getTranslateY() - std::round(whole.getTranslateY())) < 1.0f / 1024)
            linear = false;
        if (moves && !linear && !op.quad && !matrixed) {
            // (The pixel whose centre a pixel's lies in; on an edge the one
            // before, as Skia's nearest.)
            op.x = static_cast<int>(std::ceil(op.box.fLeft + 0.5 - whole.getTranslateX() - 1.0 / 1024)) - 1;
            op.y = static_cast<int>(std::ceil(op.box.fTop + 0.5 - whole.getTranslateY() - 1.0 / 1024)) - 1;
            auto reads = SkIRect::MakeXYWH(op.x, op.y, op.box.width(), op.box.height());
            unsigned alpha = std::lround(opacity * 255);
            if (image->bounds().contains(reads) && (*mode == SkBlendMode::kSrcOver || alpha == 255)) {
                op.flags = image->isOpaque() ? MLXWEB_CARD_SPRITE_OPAQUE : 0;
                op.scale = alpha + 1;
                if (alpha == 255 && (image->isOpaque() || *mode == SkBlendMode::kSrc))
                    op.flags |= MLXWEB_CARD_SPRITE_COPIES;
                put(WTF::move(op));
                return;
            }
            op.x = 0;
            op.y = 0;
        }
        op.quad = true;
        if (linear)
            op.flags |= MLXWEB_CARD_QUAD_BILINEAR;
        if (image->isOpaque())
            op.flags |= MLXWEB_CARD_QUAD_OPAQUE;
        if (*mode == SkBlendMode::kSrc)
            op.flags |= MLXWEB_CARD_QUAD_REPLACES;
        if (matrixed)
            op.flags |= MLXWEB_CARD_QUAD_MATRIX;
        op.alpha = std::lround(opacity * 32768);
        op.u = planeOf(inverse, 0, 1);
        op.v = planeOf(inverse + 3, 0, 1);
        if (!linear) {
            op.u.at -= 1.0 / 65536;
            op.v.at -= 1.0 / 65536;
        }
        // (Which pixels a sample may read: SkBitmapDevice cuts the part out
        // but for a filter that may look beyond it.)
        bool part = !source.contains(bounds);
        op.reads = part && (constraint == kStrict_SrcRectConstraint || !linear) ? source.roundOut() : image->bounds();
        if (!op.reads.intersect(image->bounds()))
            return;
        put(WTF::move(op));
    }

    // The frame's first drawing, REGION of it (null: all) filled: what is
    // painted in the frame at all.
    void start(const SkRegion* region)
    {
        if (std::exchange(began, true))
            return;
        if (region) {
            painted = *region;
            painted->op(m_frame, SkRegion::kIntersect_Op);
        }
    }

    void onDrawPaint(const SkPaint& paint) override
    {
        Base::onDrawPaint(paint);
        start(nullptr);
        if (unknown)
            return;
        if (paint.getShader())
            return giveUp("a pattern over all of the clip");
        SkPaint plain = paint;
        plain.setAntiAlias(false);
        solid(SkMatrix::I(), SkRect::Make(m_frame), plain);
    }

    void onDrawRegion(const SkRegion& region, const SkPaint& paint) override
    {
        Base::onDrawRegion(region, paint);
        start(getTotalMatrix().isIdentity() ? &region : nullptr);
        if (unknown)
            return;
        if (!getTotalMatrix().isIdentity() || paint.getShader())
            return giveUp("a region that is scaled or patterned");
        SkPaint plain = paint;
        plain.setAntiAlias(false);
        for (SkRegion::Iterator each(region); !each.done(); each.next())
            solid(SkMatrix::I(), SkRect::Make(each.rect()), plain);
    }

    void onDrawRect(const SkRect& rect, const SkPaint& paint) override
    {
        Base::onDrawRect(rect, paint);
        SkRegion region(getTotalMatrix().mapRect(rect).roundOut());
        start(&region);
        if (unknown)
            return;
        if (paint.getShader())
            return pattern(rect, paint);
        solid(getTotalMatrix(), rect, paint);
    }

    // RECT filled with an image again and again (a background): its tiles
    // as images, each cut to the rectangle.
    void pattern(const SkRect& rect, const SkPaint& paint)
    {
        SkMatrix local;
        SkTileMode modes[2];
        auto* image = paint.getShader()->isAImage(&local, modes);
        if (!image || !local.isScaleTranslate() || !(local.getScaleX() > 0) || !(local.getScaleY() > 0))
            return giveUp("a pattern that is no image");
        for (auto mode : modes) {
            if (mode != SkTileMode::kRepeat && mode != SkTileMode::kClamp)
                return giveUp("a pattern that is mirrored");
        }
        auto matrix = getTotalMatrix();
        if (!matrix.rectStaysRect())
            return giveUp("a turned pattern");
        double wide = image->width() * local.getScaleX();
        double high = image->height() * local.getScaleY();
        // (Only the tiles that show.)
        SkMatrix inverse;
        SkRect shown = SkRect::Make(m_shadow->getDeviceClipBounds());
        if (!matrix.invert(&inverse) || !(shown = inverse.mapRect(shown)).intersect(rect))
            return;
        auto range = [](SkTileMode mode, double from, double to, double origin, double size) -> std::pair<int, int> {
            if (mode == SkTileMode::kClamp)
                return { 0, 0 };
            return { static_cast<int>(std::floor((from - origin) / size)), static_cast<int>(std::ceil((to - origin) / size)) - 1 };
        };
        auto columns = range(modes[0], shown.fLeft, shown.fRight, local.getTranslateX(), wide);
        auto rows = range(modes[1], shown.fTop, shown.fBottom, local.getTranslateY(), high);
        if (static_cast<int64_t>(columns.second - columns.first + 1) * (rows.second - rows.first + 1) > 2048)
            return giveUp("a pattern of thousands of tiles");
        // (The device's scale of a tile decides how it is sampled: one for
        // one and at whole pixels as it is.)
        auto whole = SkMatrix::Concat(matrix, local);
        auto integral = [](float value) { return value == std::floor(value); };
        bool plain = whole.getScaleX() == 1 && whole.getScaleY() == 1 && integral(whole.getTranslateX()) && integral(whole.getTranslateY());
        // (Sampled between pixels, one on a tile's edge is partly of the tile
        // beside it: drawn as images, each up to its own edge, the seams
        // showed.)
        if (!plain && (modes[0] == SkTileMode::kRepeat || modes[1] == SkTileMode::kRepeat))
            return giveUp("a pattern scaled or on no whole pixels");
        SkSamplingOptions sampling(plain ? SkFilterMode::kNearest : SkFilterMode::kLinear);
        SkPaint each = paint;
        each.setShader(nullptr);
        SetForScope patterns(m_patterns, true);
        for (int row = rows.first; row <= rows.second; ++row) {
            for (int column = columns.first; column <= columns.second; ++column) {
                auto tile = SkRect::MakeXYWH(local.getTranslateX() + column * wide, local.getTranslateY() + row * high, wide, high);
                SkRect part = tile;
                if (!part.intersect(rect))
                    continue;
                auto source = SkRect::MakeLTRB((part.fLeft - tile.fLeft) / local.getScaleX(), (part.fTop - tile.fTop) / local.getScaleY(), (part.fRight - tile.fLeft) / local.getScaleX(), (part.fBottom - tile.fTop) / local.getScaleY());
                picture(matrix, image, source, part, sampling, &each, 1, false, kFast_SrcRectConstraint);
            }
        }
    }

    void onDrawImage2(const SkImage* image, SkScalar x, SkScalar y, const SkSamplingOptions& sampling, const SkPaint* paint) override
    {
        Base::onDrawImage2(image, x, y, sampling, paint);
        start(nullptr);
        if (unknown || !image)
            return;
        picture(getTotalMatrix(), image, SkRect::Make(image->bounds()), SkRect::MakeXYWH(x, y, image->width(), image->height()), sampling, paint, 1, paint && paint->isAntiAlias(), kFast_SrcRectConstraint);
    }

    void onDrawImageRect2(const SkImage* image, const SkRect& source, const SkRect& destination, const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint) override
    {
        Base::onDrawImageRect2(image, source, destination, sampling, paint, constraint);
        start(nullptr);
        if (unknown)
            return;
        picture(getTotalMatrix(), image, source, destination, sampling, paint, 1, paint && paint->isAntiAlias(), constraint);
    }

    void onDrawEdgeAAImageSet2(const ImageSetEntry set[], int count, const SkPoint clips[], const SkMatrix preViewMatrices[], const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint) override
    {
        Base::onDrawEdgeAAImageSet2(set, count, clips, preViewMatrices, sampling, paint, constraint);
        start(nullptr);
        for (int i = 0; i < count && !unknown; ++i) {
            const auto& entry = set[i];
            if (entry.fHasClip)
                return giveUp("an image cut to a quadrilateral");
            auto matrix = getTotalMatrix();
            if (entry.fMatrixIndex >= 0)
                matrix.preConcat(preViewMatrices[entry.fMatrixIndex]);
            picture(matrix, entry.fImage.get(), entry.fSrcRect, entry.fDstRect, sampling, paint, entry.fAlpha, entry.fAAFlags == kAll_QuadAAFlags, constraint);
        }
    }

    // (Nothing painted.)
    void onDrawAnnotation(const SkRect& rect, const char key[], SkData* value) override { Base::onDrawAnnotation(rect, key, value); }

    // ---- What the card does not know.
    SaveLayerStrategy getSaveLayerStrategy(const SaveLayerRec& layer) override { giveUp("a layer of Skia's"); return Base::getSaveLayerStrategy(layer); }
    bool onDoSaveBehind(const SkRect* bounds) override { giveUp("a layer behind"); return Base::onDoSaveBehind(bounds); }
    void onDrawBehind(const SkPaint& paint) override { giveUp("a paint behind"); Base::onDrawBehind(paint); }
    void onDrawPoints(PointMode mode, size_t count, const SkPoint points[], const SkPaint& paint) override { giveUp("points"); Base::onDrawPoints(mode, count, points, paint); }
    void onDrawOval(const SkRect& rect, const SkPaint& paint) override { giveUp("an oval"); Base::onDrawOval(rect, paint); }
    void onDrawArc(const SkRect& rect, SkScalar from, SkScalar sweep, bool center, const SkPaint& paint) override { giveUp("an arc"); Base::onDrawArc(rect, from, sweep, center, paint); }
    void onDrawRRect(const SkRRect& rect, const SkPaint& paint) override { giveUp("a rounded rectangle"); Base::onDrawRRect(rect, paint); }
    void onDrawDRRect(const SkRRect& outer, const SkRRect& inner, const SkPaint& paint) override { giveUp("a rounded frame"); Base::onDrawDRRect(outer, inner, paint); }
    void onDrawPath(const SkPath& path, const SkPaint& paint) override { giveUp("a path"); Base::onDrawPath(path, paint); }
    void onDrawGlyphRunList(const sktext::GlyphRunList& list, const SkPaint& paint) override { giveUp("text"); Base::onDrawGlyphRunList(list, paint); }
    void onDrawTextBlob(const SkTextBlob* blob, SkScalar x, SkScalar y, const SkPaint& paint) override { giveUp("text"); Base::onDrawTextBlob(blob, x, y, paint); }
    void onDrawSlug(const sktext::gpu::Slug* slug, const SkPaint& paint) override { giveUp("text"); Base::onDrawSlug(slug, paint); }
    void onDrawPatch(const SkPoint cubics[12], const SkColor colors[4], const SkPoint texCoords[4], SkBlendMode mode, const SkPaint& paint) override { giveUp("a patch"); Base::onDrawPatch(cubics, colors, texCoords, mode, paint); }
    void onDrawVerticesObject(const SkVertices* vertices, SkBlendMode mode, const SkPaint& paint) override { giveUp("vertices"); Base::onDrawVerticesObject(vertices, mode, paint); }
    void onDrawMesh(const SkMesh& mesh, sk_sp<SkBlender> blender, const SkPaint& paint) override { giveUp("a mesh"); Base::onDrawMesh(mesh, WTF::move(blender), paint); }
    void onDrawShadowRec(const SkPath& path, const SkDrawShadowRec& shadow) override { giveUp("a shadow"); Base::onDrawShadowRec(path, shadow); }
    void onDrawEdgeAAQuad(const SkRect& rect, const SkPoint clip[4], QuadAAFlags edges, const SkColor4f& color, SkBlendMode mode) override { giveUp("a quadrilateral"); Base::onDrawEdgeAAQuad(rect, clip, edges, color, mode); }
    void onDrawImageLattice2(const SkImage* image, const Lattice& lattice, const SkRect& destination, SkFilterMode filter, const SkPaint* paint) override { giveUp("a lattice"); Base::onDrawImageLattice2(image, lattice, destination, filter, paint); }
    void onDrawAtlas2(const SkImage* image, const SkRSXform transforms[], const SkRect sources[], const SkColor colors[], int count, SkBlendMode mode, const SkSamplingOptions& sampling, const SkRect* cull, const SkPaint* paint) override { giveUp("an atlas"); Base::onDrawAtlas2(image, transforms, sources, colors, count, mode, sampling, cull, paint); }
    void onDrawPicture(const SkPicture* picture, const SkMatrix* matrix, const SkPaint* paint) override { giveUp("a picture of Skia's"); Base::onDrawPicture(picture, matrix, paint); }
    void onDrawDrawable(SkDrawable* drawable, const SkMatrix* matrix) override { giveUp("a drawable"); Base::onDrawDrawable(drawable, matrix); }

    SkIRect m_frame;
    // The canvas of bytes, whose matrix and clip follow this one's, and its
    // pixels: the coverage of the clip that was asked for last.
    Vector<uint8_t> m_coverage;
    std::unique_ptr<SkCanvas> m_shadow;
    SkPictureRecorder m_pictures;
    Vector<uint64_t> m_clips { 1 };
    uint64_t m_frames { 0 };
    uint64_t m_shaders { 0 };
    bool m_patterns { false };
    int m_level { 1 };
};

// ---------------------------------------------------------------------------
// The host's compositor

std::unique_ptr<MlxCardCompositor> MlxCardCompositor::create(bool says)
{
    const char* mode = getenv("MLX_COMPOSITING");
    if (mode && strcmp(mode, "card"))
        return nullptr;
    if (MlxCard::singleton().off())
        return nullptr;
    return std::unique_ptr<MlxCardCompositor>(new MlxCardCompositor(says));
}

MlxCardCompositor::MlxCardCompositor(bool says)
    : m_says(says)
{
}

MlxCardCompositor::~MlxCardCompositor()
{
    forget();
}

// What the card has of this host's own: frames, 16 MB each at 3840x1080,
// that no other of its frames would ask for.
void MlxCardCompositor::forget()
{
    auto& process = MlxCard::singleton();
    process.forget(m_key);
    process.forget(m_last);
}

size_t MlxCardCompositor::held()
{
    auto& process = MlxCard::singleton();
    if (process.off())
        return 0;
    Locker locker { process.m_lock };
    uint64_t counts[MLXWEB_CARD_COUNTS] = { };
    if (size_t card = process.open(false))
        mlxweb_card_counts(card, counts);
    return counts[8];
}

bool MlxCardCompositor::ready()
{
    auto& process = MlxCard::singleton();
    if (process.off())
        return false;
    Locker locker { process.m_lock };
    return process.open(m_says);
}

SkCanvas& MlxCardCompositor::begin(const IntSize& size)
{
    if (!m_recorder || size != m_size) {
        m_size = size;
        m_recorder.reset(new MlxCardRecorder(size));
        forget();
        m_checked = 0;
    }
    m_recorder->begin();
    return *m_recorder;
}

// A number of a quad's record at the centre of the pixel (X, Y), and what
// it grows by from there: 65536ths, the steps with 12 bits more.
static bool putPlane(uint32_t* words, const MlxCardOp::Plane& plane, int x, int y)
{
    double at = (plane.at + plane.across * x + plane.down * y) * 65536;
    double across = plane.across * 65536 * 4096;
    double down = plane.down * 65536 * 4096;
    constexpr double limit = 2147483000;
    if (!(std::abs(at) < limit) || !(std::abs(across) < limit * 4096) || !(std::abs(down) < limit * 4096))
        return false;
    int64_t steps[2] = { std::llround(across), std::llround(down) };
    words[0] = static_cast<uint32_t>(static_cast<int32_t>(std::floor(at)));
    words[1] = static_cast<uint32_t>(steps[0] >> 12);
    words[2] = static_cast<uint32_t>(steps[1] >> 12);
    words[3] = static_cast<uint32_t>(steps[0] & 4095) | static_cast<uint32_t>(steps[1] & 4095) << 16;
    return true;
}

// IMAGE on the card, under its id: uploaded when it is not there, or only
// the rows in which it is not the one that it follows.
static bool putImage(size_t card, const SkImage& image)
{
    uint32_t key = image.uniqueID();
    uint32_t width = image.width();
    uint32_t height = image.height();
    if (mlxweb_card_has(card, key, width, height))
        return true;
    SkPixmap pixels;
    Vector<uint32_t> converted;
    auto kept = MlxPicture::pixels(image);
    if (!(kept.isNull() ? image.peekPixels(&pixels) : kept.peekPixels(&pixels)) || pixels.colorType() != kN32_SkColorType || pixels.alphaType() == kUnpremul_SkAlphaType || (pixels.colorSpace() && !pixels.colorSpace()->isSRGB())) {
        converted.grow(static_cast<size_t>(width) * height);
        pixels.reset(SkImageInfo::MakeN32(width, height, image.isOpaque() ? kOpaque_SkAlphaType : kPremul_SkAlphaType, SkColorSpace::MakeSRGB()), converted.mutableSpan().data(), static_cast<size_t>(width) * 4);
        if (!image.readPixels(nullptr, pixels, 0, 0))
            return false;
        return mlxweb_card_image(card, key, width, height, pixels.addr(), pixels.rowBytes());
    }
    {
        // (The image may follow one that was never drawn, and that another.)
        auto& process = MlxCard::singleton();
        Locker locker { process.m_followsLock };
        uint32_t after = key;
        int top = height;
        int bottom = 0;
        for (size_t i = process.m_follows.size(); i--;) {
            const auto& follow = process.m_follows[i];
            if (follow.after != after)
                continue;
            top = std::min(top, std::max(follow.top, 0));
            bottom = std::max(bottom, std::min<int>(follow.bottom, height));
            if (top < bottom && mlxweb_card_follow(card, follow.before, key, width, height, top, bottom, pixels.addr32(0, top), pixels.rowBytes()))
                return true;
            after = follow.before;
        }
    }
    return mlxweb_card_image(card, key, width, height, pixels.addr(), pixels.rowBytes());
}

// The frame that was written down painted into the card's picture of it.
// Unknown: this one does not go, and the card is as good as before.
MlxCardCompositor::Outcome MlxCardCompositor::compose(const uint32_t* last)
{
    auto& process = MlxCard::singleton();
    Locker locker { process.m_lock };
    size_t card = process.open(m_says);
    if (!card)
        return Outcome::Unknown;
    auto& recorder = *m_recorder;
    if (recorder.unknown) {
        process.count(recorder.unknown);
        return Outcome::Unknown;
    }
    auto refused = [&](const char* why) {
        // (Failed: off for good. Else this frame alone does not go, for
        // WHY: what was begun of it ends here.)
        if (!mlxweb_card_failed(card) && mlxweb_card_finish(card)) {
            process.count(why);
            return Outcome::Unknown;
        }
        process.turnOff(nullptr);
        return Outcome::Refused;
    };
    static constexpr const char* noRoom = "pictures it has no room for";
    static constexpr const char* full = "clips as many as those (the next frame's have more room)";
    // The card's picture, and what it lacks of the last frame that this
    // one does not paint.
    if (!m_key)
        m_key = process.newKey();
    SkRegion rest(m_lacks);
    switch (mlxweb_card_surface(card, m_key, m_size.width(), m_size.height())) {
    case 0:
        return refused(noRoom);
    case 2:
        m_lacks.setRect(recorder.frame());
        rest = m_lacks;
        break;
    }
    if (recorder.painted)
        rest.op(*recorder.painted, SkRegion::kDifference_Op);
    else
        rest.setEmpty();
    if (!rest.isEmpty()) {
        if (!last)
            return refused("a part of a frame before there was one");
        auto box = rest.getBounds();
        size_t width = m_size.width();
        // (A key of its own each time: a key's pixels are what they were
        // when it was given, and a frame that did not go leaves one.)
        if (m_last)
            mlxweb_card_forget(card, m_last);
        m_last = process.newKey();
        if (!mlxweb_card_image(card, m_last, box.width(), box.height(), last + box.fTop * width + box.fLeft, width * 4))
            return refused(noRoom);
        for (SkRegion::Iterator each(rest); !each.done(); each.next()) {
            const auto& rect = each.rect();
            int32_t to[4] = { rect.fLeft, rect.fTop, rect.width(), rect.height() };
            if (!mlxweb_card_sprite(card, m_key, to, m_last, rect.fLeft - box.fLeft, rect.fTop - box.fTop, MLXWEB_CARD_SPRITE_COPIES, 0, 256))
                return refused(noRoom);
        }
    }
    // What lies under opaque drawing that comes after it is not painted (a
    // page's white under its background under its tiles).
    Vector<bool> hidden(FillWith { }, recorder.ops.size(), false);
    SkRegion above;
    for (size_t i = recorder.ops.size(); i--;) {
        const auto& op = recorder.ops[i];
        hidden[i] = above.contains(op.box);
        bool replaces = !op.quad && ((op.flags & MLXWEB_CARD_SPRITE_COPIES) || ((op.flags & MLXWEB_CARD_SPRITE_OPAQUE) && op.scale == 256));
        if (replaces && !hidden[i] && above.computeRegionComplexity() < 256)
            above.op(op.box, SkRegion::kUnion_Op);
    }
    // The masks, then the operations in their order.
    Vector<uint32_t> masks(FillWith { }, recorder.covers.size(), MLXWEB_CARD_FULL);
    size_t index = 0;
    for (const auto& op : recorder.ops) {
        if (hidden[index++])
            continue;
        if (op.image && !putImage(card, *op.image))
            return refused(noRoom);
        uint64_t source = op.image ? op.image->uniqueID() : 0;
        int32_t box[4] = { op.box.fLeft, op.box.fTop, op.box.width(), op.box.height() };
        if (!op.quad) {
            if (!mlxweb_card_sprite(card, m_key, box, source, op.x, op.y, op.flags, op.color, op.scale))
                return refused(noRoom);
            continue;
        }
        uint32_t record[MLXWEB_CARD_QUAD_ROOM] = { };
        record[MLXWEB_CARD_Q_FLAGS] = op.flags;
        record[MLXWEB_CARD_Q_COLOR] = op.color;
        record[MLXWEB_CARD_Q_ALPHA] = op.alpha;
        if (!putPlane(record + MLXWEB_CARD_Q_U, op.u, op.box.fLeft, op.box.fTop) || !putPlane(record + MLXWEB_CARD_Q_V, op.v, op.box.fLeft, op.box.fTop) || !putPlane(record + MLXWEB_CARD_Q_E, op.e, op.box.fLeft, op.box.fTop) || !putPlane(record + MLXWEB_CARD_Q_F, op.f, op.box.fLeft, op.box.fTop) || !(op.wide < 32000) || !(op.high < 32000))
            return refused("a drawing as large as that");
        record[MLXWEB_CARD_Q_WIDE] = static_cast<uint32_t>(std::lround(op.wide * 65536));
        record[MLXWEB_CARD_Q_HIGH] = static_cast<uint32_t>(std::lround(op.high * 65536));
        if (op.image) {
            record[MLXWEB_CARD_Q_LEAST_X] = op.reads.fLeft;
            record[MLXWEB_CARD_Q_MOST_X] = op.reads.fRight - 1;
            record[MLXWEB_CARD_Q_LEAST_Y] = op.reads.fTop;
            record[MLXWEB_CARD_Q_MOST_Y] = op.reads.fBottom - 1;
        }
        if (op.matrix >= 0)
            memcpy(record + MLXWEB_CARD_Q_MATRIX, recorder.matrices[op.matrix].data(), 80);
        if (op.cover >= 0) {
            const auto& cover = recorder.covers[op.cover];
            auto& mask = masks[op.cover];
            if (mask == MLXWEB_CARD_FULL)
                mask = mlxweb_card_mask(card, cover.bytes.span().data(), cover.stride, cover.stride, cover.bytes.size() / cover.stride);
            if (mask == MLXWEB_CARD_FULL)
                return refused(full);
            record[MLXWEB_CARD_Q_MASK] = mask + op.coverByte;
            record[MLXWEB_CARD_Q_MASK_STRIDE] = cover.stride;
        }
        uint32_t words = mlxweb_card_words(card, record, MLXWEB_CARD_QUAD_ROOM);
        if (words == MLXWEB_CARD_FULL || !mlxweb_card_quad(card, m_key, box, source, words, op.box.fLeft, op.box.fTop))
            return refused(full);
    }
    return Outcome::Composed;
}

// A frame's pixels: pages of 64 KiB, the largest that a card asks for.
MlxFramePixels::MlxFramePixels(size_t count)
    : m_count(count)
{
    constexpr size_t page = 64 * 1024;
    size_t bytes = roundUpToMultipleOf<page>(count * sizeof(uint32_t));
    if (!bytes)
        return;
    m_pixels = static_cast<uint32_t*>(fastAlignedMalloc(page, bytes));
    memset(m_pixels, 0, bytes);
}

MlxFramePixels::~MlxFramePixels()
{
    if (!m_pixels)
        return;
    MlxCard::singleton().dropPages();
    fastFree(m_pixels);
}

// REGION of the card's picture into PIXELS, whole pages of the frame's
// size, by the card itself, or read where it is not given them.
bool MlxCardCompositor::writeInto(uint32_t* pixels, const SkRegion& region)
{
    {
        auto& process = MlxCard::singleton();
        Locker locker { process.m_lock };
        size_t card = process.open(m_says);
        if (!card)
            return false;
        uint32_t width = m_size.width();
        uint32_t height = m_size.height();
        // (Another host's frame came between and took its place.)
        if (!mlxweb_card_has(card, m_key, width, height))
            return false;
        SkRegion boxes(region);
        if (region.computeRegionComplexity() > 32)
            boxes.setRect(region.getBounds());
        bool written = true;
        for (SkRegion::Iterator each(boxes); written && !each.done(); each.next()) {
            const auto& rect = each.rect();
            int32_t box[4] = { rect.fLeft, rect.fTop, rect.width(), rect.height() };
            written = mlxweb_card_present(card, m_key, box, pixels, width, width, height);
        }
        if (written && mlxweb_card_finish(card)) {
            mlxweb_card_forget(card, std::exchange(m_last, 0));
            return true;
        }
        if (mlxweb_card_failed(card)) {
            process.turnOff(nullptr);
            return false;
        }
    }
    return readInto(pixels, region);
}

// REGION of the card's picture into PIXELS, which have the frame's size.
bool MlxCardCompositor::readInto(uint32_t* pixels, const SkRegion& region)
{
    auto& process = MlxCard::singleton();
    Locker locker { process.m_lock };
    size_t card = process.open(m_says);
    if (!card)
        return false;
    size_t width = m_size.width();
    if (!mlxweb_card_has(card, m_key, m_size.width(), m_size.height()))
        return false;
    // (Each is a copy and a wait of its own: many small ones are one box,
    // which the card's picture has whole.)
    SkRegion boxes(region);
    if (region.computeRegionComplexity() > 6)
        boxes.setRect(region.getBounds());
    for (SkRegion::Iterator each(boxes); !each.done(); each.next()) {
        const auto& rect = each.rect();
        int32_t box[4] = { rect.fLeft, rect.fTop, rect.width(), rect.height() };
        if (!mlxweb_card_read(card, m_key, box, pixels + rect.fTop * width + rect.fLeft, width)) {
            process.turnOff(nullptr);
            return false;
        }
    }
    // (Its place for the last frame's pixels is not kept.)
    mlxweb_card_forget(card, std::exchange(m_last, 0));
    return true;
}

// How far MADE, the card's, is from RIGHT, the processor's, in REGION of
// frames WIDTH pixels wide: the pixels that differ, the most a channel
// does, and the first place.
struct MlxCardDifference {
    size_t pixels { 0 };
    int most { 0 };
    // (Those that differ by more than is allowed.)
    size_t beyond { 0 };
    SkIPoint first { 0, 0 };
    SkIPoint worst { 0, 0 };
};

static MlxCardDifference compare(const uint32_t* made, const uint32_t* right, size_t width, const SkRegion& region, int allowed)
{
    MlxCardDifference difference;
    for (SkRegion::Iterator each(region); !each.done(); each.next()) {
        const auto& rect = each.rect();
        for (int y = rect.fTop; y < rect.fBottom; ++y) {
            const uint32_t* a = made + y * width;
            const uint32_t* b = right + y * width;
            if (!memcmp(a + rect.fLeft, b + rect.fLeft, static_cast<size_t>(rect.width()) * 4))
                continue;
            for (int x = rect.fLeft; x < rect.fRight; ++x) {
                if (a[x] == b[x])
                    continue;
                if (!difference.pixels++)
                    difference.first = { x, y };
                int here = 0;
                for (unsigned shift = 0; shift < 32; shift += 8) {
                    int channel = std::abs(static_cast<int>(a[x] >> shift & 255) - static_cast<int>(b[x] >> shift & 255));
                    here = std::max(here, channel);
                }
                if (here > difference.most) {
                    difference.most = here;
                    difference.worst = { x, y };
                }
                difference.beyond += here > allowed;
            }
        }
    }
    return difference;
}

void MlxCardCompositor::finish(uint32_t* target, bool pages, const uint32_t* last, NOESCAPE const Function<void(const SkRegion*)>& willPaint, NOESCAPE const Function<void(const SkPicture&)>& play)
{
    auto& recorder = *m_recorder;
    auto picture = recorder.end();
    m_composed = false;
    if (!recorder.began)
        return;
    SkRegion region(recorder.frame());
    if (recorder.painted)
        region = *recorder.painted;
    auto started = MonotonicTime::now();
    static bool trace = getenv("MLX_TRACE_COMPOSITOR");
    uint64_t before[MLXWEB_CARD_COUNTS] = { };
    uint64_t after[MLXWEB_CARD_COUNTS] = { };
    auto count = [&](uint64_t* counts) {
        auto& process = MlxCard::singleton();
        Locker locker { process.m_lock };
        if (size_t card = process.open(m_says))
            mlxweb_card_counts(card, counts);
    };
    if (trace)
        count(before);

    bool composed = !region.isEmpty() && compose(last) == Outcome::Composed;
    auto recorded = MonotonicTime::now();
    // The first frames of a size, and with drawing of a new kind, are the
    // processor's: held against it.
    // (Those show the processor's picture. MLX_CARD_CHECK=0 is for a check
    // that wants to see the card's: tools/check_webkit_mlx_card.sh.)
    // (=all: every frame, tools/check_webkit_mlx_canvas.sh.)
    static const char* wanted = getenv("MLX_CARD_CHECK");
    static bool checks = !wanted || strcmp(wanted, "0");
    static bool checksAll = wanted && !strcmp(wanted, "all");
    bool check = checks && composed && (checksAll || m_checked < 2 || (recorder.kinds & ~m_kindsChecked));
    if (composed && !check) {
        willPaint(recorder.painted ? &region : nullptr);
        composed = pages ? writeInto(target, region) : readInto(target, region);
    }
    if (composed && check) {
        Vector<uint32_t> made(static_cast<size_t>(m_size.width()) * m_size.height());
        // (By the way the frames after it go.)
        if (pages) {
            composed = writeInto(target, region);
            for (SkRegion::Iterator each(region); composed && !each.done(); each.next()) {
                const auto& rect = each.rect();
                for (int y = rect.fTop; y < rect.fBottom; ++y) {
                    size_t at = static_cast<size_t>(y) * m_size.width() + rect.fLeft;
                    memcpy(made.mutableSpan().data() + at, target + at, static_cast<size_t>(rect.width()) * 4);
                }
            }
        } else
            composed = readInto(made.mutableSpan().data(), region);
        play(*picture);
        if (composed) {
            // (Beyond that are a turned edge's corners, and a pixel of a
            // hard one now and then that is on its other side, where the
            // pixel's centre lies on it but for a 64th. A card that is wrong
            // is so in more pixels than a sixteenth of such edges.)
            int allowed = recorder.allowed();
            auto difference = compare(made.span().data(), target, m_size.width(), region, allowed);
            size_t strays = recorder.turnedEdges ? recorder.turnedEdges / 16 + 4 : 0;
            if (trace)
                fprintf(stderr, "card frame held against the processor's: %zu pixels differ, by %d at most (%d,%d: %08x for %08x), %zu beyond, kinds %u\n", difference.pixels, difference.most, difference.worst.fX, difference.worst.fY, made[difference.worst.fY * m_size.width() + difference.worst.fX], target[difference.worst.fY * m_size.width() + difference.worst.fX], difference.beyond, recorder.kinds);
            if (difference.beyond > strays) {
                char reason[200];
                snprintf(reason, sizeof(reason), "its picture is not the processor's: %zu pixels differ, %zu by more than %d, by %d at %d,%d of %dx%d (drawing kinds %u)", difference.pixels, difference.beyond, allowed, difference.most, difference.worst.fX, difference.worst.fY, m_size.width(), m_size.height(), recorder.kinds);
                auto& process = MlxCard::singleton();
                Locker locker { process.m_lock };
                process.turnOff(reason);
                composed = false;
            } else {
                ++m_checked;
                m_kindsChecked |= recorder.kinds;
            }
        }
    } else if (!composed)
        play(*picture);
    if (composed)
        m_lacks.setEmpty();
    else
        m_lacks.op(region, SkRegion::kUnion_Op);
    m_composed = composed;
    if (trace) {
        // (Of a card that is lost or closed there are none any more.)
        memcpy(after, before, sizeof(after));
        count(after);
        size_t sprites = 0;
        for (const auto& op : recorder.ops)
            sprites += !op.quad;
        fprintf(stderr, "card frame %s: %zu sprites, %zu quads, uploaded %llu KB in %llu, %llu submits, %llu dispatches, %llu groups, recorded %.2f ms, done %.2f ms, %llu of %llu MB of the card's held%s%s\n", composed ? "composed" : "left to the processor", sprites, recorder.ops.size() - sprites,
            static_cast<unsigned long long>((after[4] - before[4]) / 1024), static_cast<unsigned long long>(after[5] - before[5]), static_cast<unsigned long long>(after[1] - before[1]), static_cast<unsigned long long>(after[2] - before[2]), static_cast<unsigned long long>(after[3] - before[3]),
            (recorded - started).milliseconds(), (MonotonicTime::now() - started).milliseconds(), static_cast<unsigned long long>(after[8] >> 20), static_cast<unsigned long long>(after[7] >> 20), recorder.unknown ? ", does not know " : "", recorder.unknown ? recorder.unknown : "");
    }
    // (The images are not held until the next frame: a tile's surface
    // would copy itself before it is painted again.)
    recorder.ops.shrink(0);
}

} // namespace WebCore

#endif // USE(COORDINATED_GRAPHICS) && USE(SKIA)

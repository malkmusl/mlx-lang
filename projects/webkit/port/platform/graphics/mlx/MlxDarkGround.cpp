// The pass over a recording that paints a page dark (MlxDarkGround.h).
#include "config.h"
#include "MlxDarkGround.h"

#include "MlxDarkImages.h"
#include <algorithm>
#include <bit>
#include <cmath>
#include <limits>
#include <optional>
#include <string.h>
#include <unordered_map>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkBlendMode.h>
#include <skia/core/SkCanvas.h>
#include <skia/core/SkColorFilter.h>
#include <skia/core/SkData.h>
#include <skia/core/SkFont.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkImageFilter.h>
#include <skia/core/SkMaskFilter.h>
#include <skia/core/SkPictureRecorder.h>
#include <skia/core/SkTextBlob.h>
#include <skia/core/SkTypeface.h>
#include <skia/effects/SkGradient.h>
#include <skia/effects/SkImageFilters.h>
#include "src/core/SkRecord.h"
#include "src/core/SkRecords.h"
#include "src/core/SkTextBlobPriv.h"
#include "src/shaders/SkShaderBase.h"
#include "src/shaders/gradients/SkGradientBaseShader.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

// The recorder's record, while it records: Skia names this class its friend.
class SkPictureRecorderReplayTester {
public:
    static SkRecord* record(SkPictureRecorder& recorder) { return recorder.fRecord.get(); }
};

namespace WebCore {

// --- Notes -----------------------------------------------------------------

static constexpr char noteBegins[] = "mlx-dark-begin";
static constexpr char noteEnds[] = "mlx-dark-end";

struct NoteData {
    uint64_t id;
    MlxDarkNote kind;
};

void mlxDarkNoteBegin(SkCanvas& canvas, const SkRect& bounds, MlxDarkNote kind, uint64_t id)
{
    NoteData note { id, kind };
    canvas.drawAnnotation(bounds, noteBegins, SkData::MakeWithCopy(&note, sizeof(note)));
}

void mlxDarkNoteEnd(SkCanvas& canvas)
{
    canvas.drawAnnotation(SkRect::MakeEmpty(), noteEnds, nullptr);
}

size_t mlxDarkBeneathVeil(const MlxDarkPlace* places, size_t count)
{
    auto darkened = [&](size_t i) { return places[i].author != places[i].shown; };
    size_t turned = 0;
    for (size_t i = 0; i < count; ++i)
        turned += darkened(i);
    size_t best = 0, most = 0;
    for (size_t i = 0; i < count; ++i) {
        if (turned * 3 >= count && !darkened(i))
            continue;
        size_t like = 0;
        for (size_t j = 0; j < count; ++j)
            like += places[j].author == places[i].author && places[j].shown == places[i].shown && places[j].picture == places[i].picture;
        if (like > most) {
            most = like;
            best = i;
        }
    }
    return best;
}

// --- What a layer remembers ------------------------------------------------

static bool holds(const SkRect& rect, float x, float y)
{
    return x >= rect.fLeft && x < rect.fRight && y >= rect.fTop && y < rect.fBottom;
}

const MlxDarkGround::Area* MlxDarkGround::at(float x, float y) const
{
    for (size_t i = m_areas.size(); i--;) {
        if (holds(m_areas[i].rect, x, y))
            return &m_areas[i];
    }
    return nullptr;
}

const MlxDarkGround::Area* MlxDarkGround::veil(float x, float y, const SkColor4f& color) const
{
    auto near = [](SkColor one, SkColor other) {
        auto apart = [](U8CPU a, U8CPU b) { return a > b ? a - b : b - a; };
        return std::max({ apart(SkColorGetR(one), SkColorGetR(other)), apart(SkColorGetG(one), SkColorGetG(other)), apart(SkColorGetB(one), SkColorGetB(other)) }) <= 1;
    };
    for (size_t i = m_areas.size(); i--;) {
        auto& area = m_areas[i];
        if (area.veil && holds(area.rect, x, y) && !area.picture && near(area.author, mlxDarkWord(mlxDarkOver(color, SkColor4f::FromColor(area.beneathAuthor)))))
            return &area;
    }
    return nullptr;
}

void MlxDarkGround::clear()
{
    m_areas.clear();
    m_foreign.clear();
    m_again = SkRect::MakeEmpty();
}

void MlxDarkGround::choose(const SkRect& rect)
{
    auto near = [](float one, float other) { return std::abs(one - other) <= 1.5f; };
    for (auto& area : m_areas) {
        auto& [left, top, right, bottom] = area.rect;
        // (From side to side of it: a sheet, or what is left of one.)
        bool across = near(left, rect.fLeft) && near(right, rect.fRight) && top > rect.fTop - 1.5f && bottom < rect.fBottom + 1.5f;
        bool along = near(top, rect.fTop) && near(bottom, rect.fBottom) && left > rect.fLeft - 1.5f && right < rect.fRight + 1.5f;
        if (area.picture || area.choice || (!across && !along))
            continue;
        area.choice = true;
        if (area.author != area.shown)
            m_again.join(rect);
    }
}

std::vector<MlxDarkGround::Area> MlxDarkGround::chosen() const
{
    std::vector<Area> areas;
    std::copy_if(m_areas.begin(), m_areas.end(), std::back_inserter(areas), [](auto& area) { return area.choice; });
    return areas;
}

void MlxDarkGround::replace(const SkRect& region, std::vector<Area>&& areas)
{
    // The lowest area often is the one that was there, painted again in a
    // piece: it stays whole.
    size_t first = 0;
    std::vector<Area> kept;
    kept.reserve(m_areas.size() + areas.size());
    bool lowest = !areas.empty() && areas[0].rect.contains(region);
    for (auto& area : m_areas) {
        if (!SkRect::Intersects(area.rect, region)) {
            kept.push_back(area);
            continue;
        }
        if (region.contains(area.rect))
            continue;
        if (lowest && area.rect.contains(region)) {
            lowest = false;
            if (area.author == areas[0].author && area.shown == areas[0].shown && area.picture == areas[0].picture) {
                first = 1;
                kept.push_back(area);
                continue;
            }
        }
        // What of it lies outside the region, in up to four pieces.
        auto piece = [&](float left, float top, float right, float bottom) {
            if (right - left < 0.5f || bottom - top < 0.5f)
                return;
            kept.push_back(area);
            kept.back().rect = SkRect::MakeLTRB(left, top, right, bottom);
            kept.back().cut |= (left != area.rect.fLeft) << MlxDarkLeft | (top != area.rect.fTop) << MlxDarkTop | (right != area.rect.fRight) << MlxDarkRight | (bottom != area.rect.fBottom) << MlxDarkBottom;
        };
        auto& rect = area.rect;
        float top = std::max(rect.fTop, region.fTop);
        float bottom = std::min(rect.fBottom, region.fBottom);
        piece(rect.fLeft, rect.fTop, rect.fRight, top);
        piece(rect.fLeft, bottom, rect.fRight, rect.fBottom);
        piece(rect.fLeft, top, std::max(rect.fLeft, region.fLeft), bottom);
        piece(std::min(rect.fRight, region.fRight), top, rect.fRight, bottom);
    }
    kept.insert(kept.end(), areas.begin() + first, areas.end());
    // (A page of very many boxes: the small ones are forgotten.)
    constexpr size_t most = 4096;
    if (kept.size() > most) {
        std::vector<float> sizes;
        sizes.reserve(kept.size());
        for (auto& area : kept)
            sizes.push_back(area.rect.width() * area.rect.height());
        auto middle = sizes.end() - most / 2;
        std::nth_element(sizes.begin(), middle, sizes.end());
        float least = *middle;
        // (Of a thousand rows of one size the oldest.)
        auto equal = std::count(sizes.begin(), middle, least);
        std::erase_if(kept, [&](auto& area) {
            float size = area.rect.width() * area.rect.height();
            return size < least || (size == least && equal-- > 0);
        });
    }
    m_areas = std::move(kept);
}

void MlxDarkGround::setForeign(const SkRect& region, std::vector<Foreign>&& found)
{
    std::erase_if(m_foreign, [&](auto& place) { return holds(region, place.point.fX, place.point.fY); });
    for (auto& place : found) {
        if (m_foreign.size() >= 64)
            break;
        m_foreign.push_back(place);
    }
}

// --- The pass --------------------------------------------------------------

namespace {

constexpr int none = -1;

// What a draw is, before its colour is known.
enum class Kind : uint8_t {
    Area, // Fills a shape.
    Ink, // Text, or a fill cut to the shape of text.
    Sign, // A shape that may be an icon's part.
    Line,
    Shadow,
    Picture,
    Pattern, // A picture's shader.
    Drawing, // A whole vector image: what its note holds.
};

// How a layer (saveLayer) lies on what is beneath it.
enum class Laid : uint8_t {
    Over,
    Kept, // A mask, or a mode that reads right with the author's colours.
    Darkening, // multiply, darken, color-burn
};

struct Group {
    int record { none };
    int parent { none };
    Laid laid { Laid::Over };
    SkBlendMode mode { SkBlendMode::kSrcOver };
    float alpha { 1 };
    // A mask is laid on it: what it fills has the mask's shape.
    bool masked { false };
    // The mask is a text's (background-clip: text).
    bool lettered { false };
    bool pictures { false };
    // (Darkening: whether its ground turned, once that is known.)
    std::optional<bool> turned;
};

struct Fade {
    enum class Shape : uint8_t { Linear, Radial, Other } shape { Shape::Other };
    // From the recording's pixels to the gradient's own.
    SkMatrix inverse;
    SkPoint points[2];
    float radii[2] { 0, 0 };
    SkTileMode tile { SkTileMode::kClamp };
    // Between two stops: the colours times their alpha (as CSS has it).
    bool premultiplied { false };
    std::vector<float> positions;
    std::vector<SkColor4f> author;
    std::vector<SkColor4f> shown;
    // Over what it lay, as seen.
    MlxDarkPlace beneath;
};

// A picture that may be transparent in parts: what is at a place of it.
struct Frame {
    // All of the picture, in the recording's pixels.
    SkRect whole;
    MlxDarkImageVerdict verdict;
    MlxDarkPlace beneath;
    float alpha { 1 };
};

struct Draw {
    int record { none };
    int ground { none };
    int group { none };
    int note { none };
    int fade { none };
    int frame { none };
    // The last of the shadows painted for it, just before; the box that it
    // is the rim of, painted just after.
    int shadow { none };
    int rimOf { none };
    // As a ground, in m_shapes.
    int shape { none };
    Kind kind { Kind::Area };
    bool translucent { false };
    // Laid over by a mode of its own (mix-blend-mode).
    bool blends { false };
    // Ends at the recording's edge, so it may go on in the layer (a fill is
    // cut to what is painted again); and: goes on, it is known how far.
    bool cutLeft { false }, cutTop { false }, cutRight { false }, cutBottom { false };
    // Of those, the sides that end there all the same (findEnds()).
    uint8_t ended { 0 };
    bool goesOn { false };
    // Its middle is outside of the recording: what lay there before.
    bool elsewhere { false };
    // A light veil: what it lies on, all over it (m_veils).
    int veil { none };
    // The author's own choice of colour to show, or a part he wants kept.
    bool kept { false };
    // Only the shape of what is painted into it: no ground.
    bool mask { false };
    bool resolved { false };
    bool picture { false };
    // A picture that one looks through.
    bool open { false };
    // What it lies on, once that was told.
    bool placed { false };
    MlxDarkPlace on { };
    bool bold { false };
    // A path that is no box.
    bool shaped { false };
    // Words on the middle line of it, or of its like beside it; how much of
    // that line is free before and after them (CSS pixels).
    bool named { false };
    float before { 1000 };
    float after { 1000 };
    // Where it shows (the recording's pixels) and where in it not, where its
    // ground was looked for, and its whole size in CSS pixels (a text's: of
    // the font).
    SkRect area { SkRect::MakeEmpty() };
    SkRect hole { SkRect::MakeEmpty() };
    SkPoint middle { 0, 0 };
    float width { 0 };
    float height { 0 };
    // A text's first word and last.
    float starts { 0 };
    float ends { 0 };
    SkColor4f color { SkColors::kTransparent };
    // An even translucent one: its colour, before and now, in its groups.
    bool film { false };
    SkColor4f filmAuthor { SkColors::kTransparent };
    SkColor4f filmShown { SkColors::kTransparent };
    // As seen (opaque), before and now: what it is as a ground (a film's, in
    // its middle).
    SkColor4f author { SkColors::kTransparent };
    SkColor4f shown { SkColors::kTransparent };
    // What lies on it.
    unsigned texts { 0 };
    unsigned lines { 0 };
    unsigned others { 0 };
    unsigned lighter { 0 };
};

struct Veil {
    static constexpr int steps = 5;
    static SkPoint point(const SkRect& area, int i) { return { area.fLeft + area.width() * (i % steps + 0.5f) / steps, area.fTop + area.height() * (i / steps + 0.5f) / steps }; }
    int grounds[steps * steps];
};

struct Shape {
    int draw;
    const SkPath* path { nullptr };
    SkMatrix inverse;
    int cut { none };
    // Its nodes, row by row of its cells.
    int node { none };
    SkIRect cells { SkIRect::MakeEmpty() };
};

// A shape that what follows is cut to, within another one.
struct Cut {
    const SkPath* path;
    SkMatrix inverse;
    int outer;
};

struct NoteRange {
    MlxDarkNote kind;
    uint64_t id;
    int draw { none };
    std::shared_ptr<const MlxDarkImageVerdict> verdict { };
};

bool isNeutral(const MlxDarkTone& tone)
{
    return tone.chroma() < 0.05f;
}

bool sameColor(const SkColor4f& one, const SkColor4f& other)
{
    constexpr float step = 1.5f / 255;
    return std::abs(one.fR - other.fR) < step && std::abs(one.fG - other.fG) < step && std::abs(one.fB - other.fB) < step;
}

SkColor4f between(const SkColor4f& one, const SkColor4f& other, float part)
{
    return { one.fR + (other.fR - one.fR) * part, one.fG + (other.fG - one.fG) * part, one.fB + (other.fB - one.fB) * part, one.fA + (other.fA - one.fA) * part };
}

// Whether the edges of the two are nowhere farther apart than FAR.
bool around(const SkRect& one, const SkRect& other, float far)
{
    return std::abs(one.fLeft - other.fLeft) <= far && std::abs(one.fTop - other.fTop) <= far && std::abs(one.fRight - other.fRight) <= far && std::abs(one.fBottom - other.fBottom) <= far;
}

SkColor4f opaque(const SkColor4f& color)
{
    return { color.fR, color.fG, color.fB, 1 };
}

struct AreaFacts;

class Pass {
public:
    Pass(SkRecord& record, const MlxDarkRecording& where, MlxDarkPalette& palette)
        : m_record(record)
        , m_where(where)
        , m_palette(palette)
        , m_css(1 / std::max(where.scale, 0.01f))
        , m_bounds(SkRect::MakeWH(where.rect.width(), where.rect.height()))
        , m_columns(static_cast<int>(std::ceil(m_bounds.width() / cell)) + 1)
        , m_rows(static_cast<int>(std::ceil(m_bounds.height() / cell)) + 1)
        , m_heads(static_cast<size_t>(m_columns) * m_rows, none)
        , m_floors(static_cast<size_t>(m_columns) * m_rows, none)
    {
        m_draws.reserve(record.count());
        auto& layer = where.layer;
        m_whole = layer.isEmpty() || (where.rect.fLeft <= layer.fLeft + 1 && where.rect.fTop <= layer.fTop + 1 && where.rect.fRight >= layer.fRight - 1 && where.rect.fBottom >= layer.fBottom - 1);
        m_edgeLeft = !layer.isEmpty() && where.rect.fLeft > layer.fLeft + 1;
        m_edgeTop = !layer.isEmpty() && where.rect.fTop > layer.fTop + 1;
        m_edgeRight = !layer.isEmpty() && where.rect.fRight < layer.fRight - 1;
        m_edgeBottom = !layer.isEmpty() && where.rect.fBottom < layer.fBottom - 1;
        m_state.clip = layer.isEmpty() ? m_bounds : layer.makeOffset(-where.rect.fLeft, -where.rect.fTop);
        m_state.clip.join(m_bounds);
        if (where.laid != MlxDarkRecording::Laid::Over) {
            Group group;
            group.laid = where.laid == MlxDarkRecording::Laid::Kept ? Laid::Kept : Laid::Darkening;
            m_groups.push_back(group);
            m_state.group = 0;
        }
    }

    MlxDarkOutcome run();

    // The visitor of SkRecord::mutate, for the first walk: what is there.
    template<typename T> void operator()(T*) { }
    void operator()(SkRecords::Save*) { m_states.push_back(m_state); }
    void operator()(SkRecords::SaveBehind*) { m_states.push_back(m_state); }
    void operator()(SkRecords::Restore*)
    {
        if (m_states.empty())
            return;
        m_state = m_states.back();
        m_states.pop_back();
    }
    void operator()(SkRecords::SaveLayer*);
    void operator()(SkRecords::SetMatrix* op) { m_state.matrix = op->matrix; }
    void operator()(SkRecords::SetM44* op) { m_state.matrix = op->matrix.asM33(); }
    void operator()(SkRecords::Concat* op) { m_state.matrix.preConcat(op->matrix); }
    void operator()(SkRecords::Concat44* op) { m_state.matrix.preConcat(op->matrix.asM33()); }
    void operator()(SkRecords::Translate* op) { m_state.matrix.preTranslate(op->dx, op->dy); }
    void operator()(SkRecords::Scale* op) { m_state.matrix.preScale(op->sx, op->sy); }
    void operator()(SkRecords::ClipRect* op)
    {
        if (op->opAA.op() == SkClipOp::kIntersect)
            clip(op->rect);
        else
            cut(op->rect);
    }
    void operator()(SkRecords::ClipRRect* op)
    {
        if (op->opAA.op() == SkClipOp::kIntersect)
            clip(op->rrect.getBounds());
        else
            cut(op->rrect.getBounds());
    }
    void operator()(SkRecords::ClipPath* op)
    {
        bool within = (op->opAA.op() == SkClipOp::kIntersect) != op->path.isInverseFillType();
        if (within) {
            if (op->path.isInverseFillType())
                return;
            if (SkMatrix inverse; !op->path.isRect(nullptr) && !op->path.isRRect(nullptr) && m_state.matrix.invert(&inverse)) {
                m_cuts.push_back({ &op->path, inverse, m_state.cut });
                m_state.cut = static_cast<int>(m_cuts.size()) - 1;
            }
            clip(op->path.getBounds());
        } else if (op->path.isRect(nullptr) || op->path.isRRect(nullptr) || op->path.isOval(nullptr))
            cut(op->path.getBounds());
    }
    void operator()(SkRecords::ClipRegion* op)
    {
        if (op->op == SkClipOp::kIntersect && !m_state.clip.intersect(SkRect::Make(op->region.getBounds())))
            m_state.clip.setEmpty();
    }
    void operator()(SkRecords::ClipShader*) { m_state.cutToShape = true; }
    void operator()(SkRecords::DrawAnnotation*);

    void operator()(SkRecords::DrawPaint* op) { fill(op->paint, m_state.clip, true); }
    void operator()(SkRecords::DrawRect* op) { box(op->paint, op->rect); }
    void operator()(SkRecords::DrawRRect* op) { box(op->paint, op->rrect.getBounds()); }
    void operator()(SkRecords::DrawOval* op) { box(op->paint, op->oval); }
    void operator()(SkRecords::DrawArc* op) { sign(op->paint, op->oval, nullptr); }
    void operator()(SkRecords::DrawDRRect* op);
    void operator()(SkRecords::DrawRegion* op) { box(op->paint, SkRect::Make(op->region.getBounds())); }
    void operator()(SkRecords::DrawPath* op) { sign(op->paint, op->path.getBounds(), &op->path); }
    void operator()(SkRecords::DrawPoints* op);
    void operator()(SkRecords::DrawTextBlob* op);
    void operator()(SkRecords::DrawImage* op) { picture(op->paint.data(), op->image.get(), SkRect::MakeXYWH(op->left, op->top, op->image->width(), op->image->height()), SkRect::MakeWH(op->image->width(), op->image->height())); }
    void operator()(SkRecords::DrawImageRect* op) { picture(op->paint.data(), op->image.get(), op->dst, op->src); }
    void operator()(SkRecords::DrawImageLattice* op) { picture(op->paint.data(), op->image.get(), op->dst, SkRect::MakeEmpty()); }

private:
    static constexpr float cell = 64;

    struct State {
        SkMatrix matrix;
        SkRect clip { SkRect::MakeEmpty() };
        // What is cut out of the clip (the largest of it).
        SkRect hole { SkRect::MakeEmpty() };
        int group { none };
        // In m_cuts.
        int cut { none };
        bool cutToShape { false };
    };

    struct Node {
        int shape;
        int next;
    };

    // --- The first walk.
    void clip(const SkRect& rect)
    {
        SkRect device = m_state.matrix.mapRect(rect);
        // (An edge at the recording's is only what is painted again.)
        if (m_edgeLeft && std::abs(device.fLeft) <= 1)
            device.fLeft = m_state.clip.fLeft;
        if (m_edgeTop && std::abs(device.fTop) <= 1)
            device.fTop = m_state.clip.fTop;
        if (m_edgeRight && std::abs(device.fRight - m_bounds.fRight) <= 1)
            device.fRight = m_state.clip.fRight;
        if (m_edgeBottom && std::abs(device.fBottom - m_bounds.fBottom) <= 1)
            device.fBottom = m_state.clip.fBottom;
        if (!m_state.clip.intersect(device))
            m_state.clip.setEmpty();
    }
    void cut(const SkRect& rect)
    {
        if (!m_state.matrix.rectStaysRect())
            return;
        SkRect device = m_state.matrix.mapRect(rect);
        if (device.width() * device.height() > m_state.hole.width() * m_state.hole.height())
            m_state.hole = device;
    }
    Draw* add(Kind, const SkRect& local, const SkColor4f& color, SkBlendMode);
    void fill(const SkPaint&, const SkRect& device, bool unbounded, const SkPath* = nullptr);
    void box(const SkPaint&, const SkRect&);
    void sign(const SkPaint&, const SkRect&, const SkPath*);
    void picture(const SkPaint*, const SkImage*, const SkRect& destination, const SkRect& source);
    void setFrame(Draw&, const SkRect& whole);
    bool special(const SkPaint&, const SkRect&);
    void addFade(Draw&, const SkGradientBaseShader&, const SkMatrix& local);
    void finish(Draw&, bool ground, const SkPath* = nullptr);
    void setGround(const SkRect& device, int draw, const SkPath*);
    // The last painted at a point; the last before the draw INDEX.
    int groundAt(float x, float y) const;
    int groundUnder(int index, float x, float y) const;
    int groundFrom(int node, float x, float y, int before) const;
    int cellOf(float x, float y) const
    {
        // (No place is none of them, NaN neither.)
        return x >= 0 && y >= 0 && x < m_columns * cell && y < m_rows * cell ? static_cast<int>(y / cell) * m_columns + static_cast<int>(x / cell) : none;
    }
    bool isWithin(const SkPath&, const SkMatrix& inverse, float x, float y) const;
    void erase(const SkRect&);
    void findChoices();
    void findField(Draw&);
    void findEmblems();
    void findSheaves();
    void findSheafBeneath(Draw&);
    void findRows();
    SkRect wholeOf(const Draw&) const;
    void findEnds(Draw&, const MlxDarkPlace&);
    bool wasChosen(const Draw&) const;

    // --- The second: the colours.
    SkRect inLayer(const SkRect& rect) const { return SkRect::MakeLTRB((rect.fLeft + m_where.rect.fLeft) * m_css, (rect.fTop + m_where.rect.fTop) * m_css, (rect.fRight + m_where.rect.fLeft) * m_css, (rect.fBottom + m_where.rect.fTop) * m_css); }
    MlxDarkPlace placeOf(Draw&);
    MlxDarkPlace placeOfVeil(Draw&);
    MlxDarkPlace placeBeneath(SkPoint, bool noted = true);
    AreaFacts factsOf(const Draw&, const SkColor4f& color, const SkColor4f& author);
    bool joinsField(const Draw&, const MlxDarkPlace&);
    MlxDarkPlace placeAt(int draw, float x, float y);
    MlxDarkPlace placeUnder(int draw, float x, float y);
    void resolve(int);
    void resolveArea(Draw&, const MlxDarkPlace&);
    bool floats(const Draw&);
    void resolveInk(Draw&, const MlxDarkPlace&);
    void resolveLine(int, const MlxDarkPlace&);
    void resolveShadow(Draw&, const MlxDarkPlace&);
    void resolvePicture(Draw&, const MlxDarkPlace&);
    void resolveDrawing(Draw&, const MlxDarkPlace&);
    void settle(Draw&, const MlxDarkImageVerdict&, const MlxDarkPlace&);
    void resolveInDrawing(Draw&);
    void resolveFade(Draw&, const MlxDarkPlace&, MlxDarkRole);
    const Draw* paperOfFilm(const Draw&, const SkColor4f&) const;
    void setStops(Draw&);
    const MlxDarkGround::Area* remembered(const Draw&, SkColor author) const;
    bool isKept(const Draw&) const;
    float groupAlpha(int group) const
    {
        float alpha = 1;
        for (; group != none; group = m_groups[group].parent)
            alpha *= m_groups[group].alpha;
        return alpha;
    }
    const Group* keptGroup(int group) const
    {
        for (; group != none; group = m_groups[group].parent) {
            if (m_groups[group].laid == Laid::Kept)
                return &m_groups[group];
        }
        return nullptr;
    }
    Group* darkeningGroup(int group)
    {
        for (; group != none; group = m_groups[group].parent) {
            if (m_groups[group].laid == Laid::Darkening)
                return &m_groups[group];
        }
        return nullptr;
    }
    bool isMasked(int group) const { return group != none && m_groups[group].masked; }
    bool isLettered(int group) const { return group != none && m_groups[group].lettered; }
    void setColor(int record, const SkColor4f&);
    // A colour as it is seen through the layer's filter, and back.
    SkColor4f lens(const SkColor4f& color) const
    {
        if (m_where.seen != MlxDarkRecording::Seen::Inverted)
            return color;
        return { 1 - color.fR, 1 - color.fG, 1 - color.fB, color.fA };
    }
    void setPaint(int record, const std::function<void(SkPaint&)>&);
    bool paintFlat(int record);
    void remember();
    // The recording's rectangle, in the layer's CSS pixels.
    SkRect region() const { return SkRect::MakeLTRB(m_where.rect.fLeft * m_css, m_where.rect.fTop * m_css, m_where.rect.fRight * m_css, m_where.rect.fBottom * m_css); }

    SkRecord& m_record;
    const MlxDarkRecording& m_where;
    MlxDarkPalette& m_palette;
    float m_css;
    SkRect m_bounds;
    int m_columns;
    int m_rows;
    bool m_whole { true };
    bool m_edgeLeft, m_edgeTop, m_edgeRight, m_edgeBottom;

    int m_index { 0 };
    State m_state;
    std::vector<State> m_states;
    std::vector<Group> m_groups;
    std::vector<Draw> m_draws;
    std::vector<Fade> m_fades;
    std::vector<Veil> m_veils;
    std::vector<Frame> m_frames;
    std::vector<NoteRange> m_notes;
    std::vector<int> m_openNotes;
    int m_note { none };
    // The grounds by cells of the recording, the last painted first.
    std::vector<Shape> m_shapes;
    std::vector<Cut> m_cuts;
    std::vector<Node> m_nodes;
    std::vector<int> m_heads;
    // The last of a cell's nodes that covers all of it.
    std::vector<int> m_floors;
    // What looking for grounds took: past the most it looks less far, so
    // that no page makes this longer than its painting.
    static constexpr uint64_t mostSteps = 4'000'000;
    static constexpr uint64_t mostPathPoints = 4'000'000;
    mutable uint64_t m_steps { 0 };
    mutable uint64_t m_pathPoints { 0 };
    // How many films on each other are looked through at a point: the next is
    // taken as it is at its middle.
    static constexpr int mostFilms = 16;
    int m_films { 0 };
    // (After so many looks beneath one, no deeper than the next.)
    static constexpr int mostLooks = 200'000;
    int m_looks { 0 };
    // How far down a stack of grounds something is looked for.
    static constexpr int mostGrounds = 64;
    // The first after the last shadow looked at that is none (resolveShadow).
    int m_afterShadows { 0 };
    std::vector<MlxDarkGround::Foreign> m_foreign;
    // Of the layer's areas those shown true till now, and the stacks of
    // them that go on beyond this piece (CSS pixels).
    std::vector<MlxDarkGround::Area> m_chosen;
    std::vector<SkRect> m_sheaves;
    unsigned m_changed { 0 };
    MlxDarkOutcome m_outcome;
};

// --- The first walk: what is there -------------------------------------------

int Pass::groundAt(float x, float y) const
{
    int cell = cellOf(x, y);
    return cell == none ? none : groundFrom(m_heads[cell], x, y, std::numeric_limits<int>::max());
}

int Pass::groundUnder(int index, float x, float y) const
{
    int cell = cellOf(x, y);
    if (cell == none)
        return none;
    // (From its own place in the cell on, not from the last one painted: of a
    // thousand films on each other each is asked for what is beneath it.)
    if (int own = m_draws[index].shape; own != none) {
        auto& shape = m_shapes[own];
        if (SkIPoint at { cell % m_columns, cell / m_columns }; shape.cells.contains(at.fX, at.fY)) {
            int node = shape.node + (at.fY - shape.cells.fTop) * shape.cells.width() + at.fX - shape.cells.fLeft;
            // (Nothing is known beneath what covers all of the cell.)
            return node < m_floors[cell] ? none : groundFrom(m_nodes[node].next, x, y, index);
        }
    }
    return groundFrom(m_heads[cell], x, y, index);
}

// Whether PATH has the point in it: in its box, once many points of paths
// were gone through (a map's outline under a thousand names).
bool Pass::isWithin(const SkPath& path, const SkMatrix& inverse, float x, float y) const
{
    auto point = inverse.mapPoint({ x, y });
    if (!path.getBounds().contains(point.fX, point.fY))
        return path.isInverseFillType();
    if (m_pathPoints >= mostPathPoints)
        return true;
    m_pathPoints += path.countPoints() + 8;
    return path.contains(point.fX, point.fY);
}

int Pass::groundFrom(int node, float x, float y, int before) const
{
    // (Thousands of small boxes in one cell: the last ones are looked at.)
    for (int steps = m_steps < mostSteps ? mostSteps : 256; node != none && steps--; node = m_nodes[node].next) {
        ++m_steps;
        auto& shape = m_shapes[m_nodes[node].shape];
        auto& draw = m_draws[shape.draw];
        if (shape.draw >= before || !holds(draw.area, x, y) || holds(draw.hole, x, y))
            continue;
        if (shape.path && !isWithin(*shape.path, shape.inverse, x, y))
            continue;
        bool isCutOff = false;
        int cuts = 32;
        for (int cut = shape.cut; cut != none && !isCutOff && cuts--; cut = m_cuts[cut].outer)
            isCutOff = !isWithin(*m_cuts[cut].path, m_cuts[cut].inverse, x, y);
        if (!isCutOff)
            return shape.draw;
    }
    return none;
}

void Pass::setGround(const SkRect& device, int draw, const SkPath* path)
{
    Shape shape { draw, nullptr, { }, m_state.cut };
    if (path && m_state.matrix.invert(&shape.inverse))
        shape.path = path;
    shape.node = static_cast<int>(m_nodes.size());
    int left = std::max(0, static_cast<int>(device.fLeft / cell));
    int top = std::max(0, static_cast<int>(device.fTop / cell));
    int right = std::min(m_columns - 1, static_cast<int>(device.fRight / cell));
    int bottom = std::min(m_rows - 1, static_cast<int>(device.fBottom / cell));
    shape.cells = SkIRect::MakeLTRB(left, top, right + 1, bottom + 1);
    int index = m_draws[draw].shape = static_cast<int>(m_shapes.size());
    m_shapes.push_back(shape);
    for (int row = top; row <= bottom; ++row) {
        for (int column = left; column <= right; ++column) {
            int& head = m_heads[static_cast<size_t>(row) * m_columns + column];
            // (What a whole cell is covered with is all there is in it, unless
            // one sees through it.)
            bool covers = !shape.path && shape.cut == none && m_draws[draw].hole.isEmpty() && !m_draws[draw].translucent && device.fLeft <= column * cell && device.fTop <= row * cell && device.fRight >= std::min((column + 1) * cell, m_bounds.fRight) && device.fBottom >= std::min((row + 1) * cell, m_bounds.fBottom);
            int next = covers ? none : head;
            head = static_cast<int>(m_nodes.size());
            if (covers)
                m_floors[static_cast<size_t>(row) * m_columns + column] = head;
            m_nodes.push_back({ index, next });
        }
    }
}

// Nothing lies there any more (cleared to transparent).
void Pass::erase(const SkRect& device)
{
    if (device.contains(m_bounds)) {
        std::fill(m_heads.begin(), m_heads.end(), none);
        std::fill(m_floors.begin(), m_floors.end(), static_cast<int>(m_nodes.size()));
    }
}

void Pass::operator()(SkRecords::SaveLayer* op)
{
    m_states.push_back(m_state);
    Group group;
    group.record = m_index;
    group.parent = m_state.group;
    if (const SkPaint* paint = op->paint) {
        group.alpha = paint->getAlphaf();
        group.mode = paint->asBlendMode().value_or(SkBlendMode::kSrcOver);
        switch (group.mode) {
        case SkBlendMode::kSrcOver:
        case SkBlendMode::kSrc:
        case SkBlendMode::kSrcATop:
        case SkBlendMode::kDstOver:
        // (Their own opposites: what is turned over a turned ground looks as
        // it did, turned. luminosity takes the lightness that is turned.)
        case SkBlendMode::kOverlay:
        case SkBlendMode::kHardLight:
        case SkBlendMode::kSoftLight:
        case SkBlendMode::kLuminosity:
        // (plus-lighter: two that fade into each other, both of them dark.)
        case SkBlendMode::kPlus:
            break;
        case SkBlendMode::kMultiply:
        case SkBlendMode::kDarken:
        case SkBlendMode::kColorBurn:
            group.laid = Laid::Darkening;
            break;
        case SkBlendMode::kSrcIn:
        case SkBlendMode::kSrcOut:
            // It is seen in the shape of what the layer around it holds
            // (background-clip: text: of its letters).
            group.masked = true;
            if (m_state.group != none) {
                for (size_t i = m_draws.size(); i-- && m_draws[i].record > m_groups[m_state.group].record;) {
                    auto& draw = m_draws[i];
                    if (draw.group != m_state.group)
                        continue;
                    draw.mask = draw.kept = true;
                    group.lettered |= draw.kind == Kind::Ink;
                }
            }
            break;
        case SkBlendMode::kDstIn:
        case SkBlendMode::kDstOut:
        case SkBlendMode::kDstATop:
        case SkBlendMode::kXor:
        case SkBlendMode::kModulate:
            // A mask on the layer around it.
            group.laid = Laid::Kept;
            if (m_state.group != none)
                m_groups[m_state.group].masked = true;
            break;
        default:
            // difference and exclusion with the author's colours show what
            // the ground is not, light on a dark one; hue, saturation and
            // color take their lightness from the ground; screen, lighten and
            // color-dodge add light, which a dark ground shows.
            group.laid = Laid::Kept;
            break;
        }
        if (paint->getColorFilter())
            group.laid = Laid::Kept;
    }
    m_state.group = static_cast<int>(m_groups.size());
    m_groups.push_back(group);
}

void Pass::operator()(SkRecords::DrawAnnotation* op)
{
    if (!strcmp(op->key.c_str(), noteBegins) && op->value && op->value->size() == sizeof(NoteData)) {
        NoteData data;
        memcpy(&data, op->value->data(), sizeof(data));
        SkRect rect = op->rect;
        m_openNotes.push_back(m_note);
        // (What a drawing holds is the drawing's.)
        if (m_note != none && m_notes[m_note].kind == MlxDarkNote::VectorImage)
            return;
        int note = static_cast<int>(m_notes.size());
        m_notes.push_back({ data.kind, data.id });
        if (data.kind == MlxDarkNote::VectorImage) {
            if (auto* draw = add(Kind::Drawing, rect, SkColors::kTransparent, SkBlendMode::kSrcOver)) {
                m_notes.back().draw = static_cast<int>(draw - m_draws.data());
                draw->note = note;
                setFrame(*draw, rect);
                finish(*draw, true);
            }
        }
        m_note = note;
    } else if (!strcmp(op->key.c_str(), noteEnds) && !m_openNotes.empty()) {
        m_note = m_openNotes.back();
        m_openNotes.pop_back();
    }
}

// A draw of LOCAL's extent that shows at all, with its ground.
Draw* Pass::add(Kind kind, const SkRect& local, const SkColor4f& color, SkBlendMode mode)
{
    if (m_note != none && m_notes[m_note].kind == MlxDarkNote::Taken)
        return nullptr;
    SkRect device = m_state.matrix.mapRect(local);
    Draw draw;
    draw.record = m_index;
    draw.kind = kind;
    draw.color = lens(color);
    SkRect visible = device;
    if (!visible.intersect(m_state.clip))
        return nullptr;
    draw.area = visible;
    if (!draw.area.intersect(m_bounds))
        return nullptr;
    draw.starts = draw.area.fLeft;
    draw.ends = draw.area.fRight;
    draw.group = m_state.group;
    draw.note = m_note;
    draw.width = device.width() * m_css;
    draw.height = device.height() * m_css;
    auto cut = [](float edge, float bound) { return std::abs(edge - bound) <= 1; };
    draw.cutLeft = m_edgeLeft && cut(device.fLeft, 0);
    draw.cutTop = m_edgeTop && cut(device.fTop, 0);
    draw.cutRight = m_edgeRight && cut(device.fRight, m_bounds.fRight);
    draw.cutBottom = m_edgeBottom && cut(device.fBottom, m_bounds.fBottom);
    draw.blends = mode != SkBlendMode::kSrcOver;
    draw.translucent = color.fA * groupAlpha(m_state.group) < 0.998f || draw.blends;
    draw.goesOn = visible.fLeft < -1 || visible.fTop < -1 || visible.fRight > m_bounds.fRight + 1 || visible.fBottom > m_bounds.fBottom + 1;
    // Its ground: under its middle (of what shows).
    draw.middle = { std::clamp(device.centerX(), visible.fLeft, visible.fRight - 0.01f), std::clamp(device.centerY(), visible.fTop, visible.fBottom - 0.01f) };
    if (draw.hole = m_state.hole; kind == Kind::Area && draw.hole.intersect(visible)) {
        // What is left round the hole: a border's side, a page's part beside
        // a window in it. Its ground lies under the broadest side.
        auto& hole = draw.hole;
        const float sides[4] = { hole.fTop - visible.fTop, visible.fBottom - hole.fBottom, hole.fLeft - visible.fLeft, visible.fRight - hole.fRight };
        int broadest = static_cast<int>(std::max_element(sides, sides + 4) - sides);
        if (sides[broadest] * m_css <= 6)
            draw.kind = Kind::Line;
        if (sides[broadest] > 0 && holds(hole, draw.middle.fX, draw.middle.fY)) {
            float half = sides[broadest] / 2;
            switch (broadest) {
            case 0: draw.middle.fY = visible.fTop + half; break;
            case 1: draw.middle.fY = visible.fBottom - half; break;
            case 2: draw.middle.fX = visible.fLeft + half; break;
            default: draw.middle.fX = visible.fRight - half; break;
            }
        }
        // (A frame is of the box that it holds, which may end within it: not
        // of the picture around both.)
        if (draw.kind == Kind::Line) {
            int inside = groundAt(hole.centerX(), hole.centerY());
            if (inside != none && m_draws[inside].kind == Kind::Area && around(m_draws[inside].area, hole, 3 / m_css))
                draw.middle = { hole.centerX(), hole.centerY() };
        }
    } else
        draw.hole.setEmpty();
    if (!holds(m_bounds, draw.middle.fX, draw.middle.fY)) {
        draw.elsewhere = m_where.ground && !m_whole;
        if (!draw.elsewhere || !m_where.ground->at((draw.middle.fX + m_where.rect.fLeft) * m_css, (draw.middle.fY + m_where.rect.fTop) * m_css)) {
            draw.elsewhere = false;
            draw.middle = { std::clamp(draw.middle.fX, draw.area.fLeft, draw.area.fRight - 0.01f), std::clamp(draw.middle.fY, draw.area.fTop, draw.area.fBottom - 0.01f) };
        }
    }
    if (!draw.elsewhere) {
        draw.ground = groundAt(draw.middle.fX, draw.middle.fY);
        // (What it covers on all sides is not what it lies on: a sign, a
        // button beneath a box.)
        auto covered = [&](const Draw& below) {
            return draw.kind == Kind::Area && draw.color.fA > 0.85f && draw.hole.isEmpty() && below.area != draw.area && draw.area.contains(below.area)
                && below.area.width() * below.area.height() * 2 < draw.area.width() * draw.area.height();
        };
        // (Nor what ends beneath it, if most of it lies on what is below.)
        auto ends = [&](const Draw& below) {
            SkRect part = draw.area;
            return draw.kind == Kind::Area && draw.color.fA > 0.85f && draw.hole.isEmpty() && below.kind == Kind::Area && below.ground != none
                && m_draws[below.ground].kind == Kind::Area && m_draws[below.ground].area.contains(draw.area)
                && (!part.intersect(below.area) || part.width() * part.height() * 2 < draw.area.width() * draw.area.height());
        };
        while (draw.ground != none && (m_draws[draw.ground].mask || covered(m_draws[draw.ground]) || ends(m_draws[draw.ground])))
            draw.ground = m_draws[draw.ground].ground;
    }
    // (A pale gradient's colours are told later: it is none.)
    if (float alpha = draw.color.fA * groupAlpha(draw.group); kind == Kind::Area && draw.hole.isEmpty() && alpha >= 0.15f && alpha < 0.95f && (draw.width >= 240 || draw.cutLeft || draw.cutRight) && (draw.height >= 120 || draw.cutTop || draw.cutBottom)
        && std::min({ draw.color.fR, draw.color.fG, draw.color.fB }) > 0.75f) {
        draw.veil = static_cast<int>(m_veils.size());
        auto& veil = m_veils.emplace_back();
        for (int i = 0; i < Veil::steps * Veil::steps; ++i) {
            auto point = Veil::point(draw.area, i);
            veil.grounds[i] = groundAt(point.fX, point.fY);
        }
    }
    m_draws.push_back(draw);
    return &m_draws.back();
}

// DRAW is complete: it lies on its ground, and is one itself (GROUND).
void Pass::finish(Draw& draw, bool ground, const SkPath* path)
{
    if (keptGroup(draw.group)) {
        auto& group = m_groups[draw.group];
        if (draw.kind == Kind::Ink && group.parent != none && m_groups[group.parent].masked)
            m_groups[group.parent].lettered = true;
        return;
    }
    if (draw.ground != none && (draw.note == none || draw.kind == Kind::Drawing || m_notes[draw.note].kind != MlxDarkNote::VectorImage)) {
        auto& below = m_draws[draw.ground];
        if (draw.kind == Kind::Ink) {
            ++below.texts;
            // (On its middle line, as a button's name.)
            if (std::abs(draw.area.centerY() - below.area.centerY()) * m_css <= 5) {
                below.named = true;
                below.before = std::min(below.before, (draw.starts - below.area.fLeft) * m_css);
                below.after = std::min(below.after, (below.area.fRight - draw.ends) * m_css);
            }
        } else if (draw.kind == Kind::Line) {
            // (A border of its own colour is the box.)
            if (!(sameColor(draw.color, below.color) && around(draw.area, below.area, 4 / m_css)))
                ++below.lines;
        }
        else if (draw.kind != Kind::Shadow)
            ++below.others;
        if (draw.kind == Kind::Area && draw.width >= 64 && draw.height >= 32 && draw.color.fA > 0.8f && draw.fade == none) {
            // A lighter paper on it: it is a ground, not a thing.
            auto& own = draw.color;
            auto& its = below.color;
            if (std::min({ own.fR, own.fG, own.fB }) > 0.92f && own.fR + own.fG + own.fB > its.fR + its.fG + its.fB + 0.02f)
                ++below.lighter;
        }
    }
    if (int last = static_cast<int>(&draw - m_draws.data()) - 1; last >= 0 && draw.kind == Kind::Area && draw.width >= 48 && draw.height >= 24) {
        auto& before = m_draws[last];
        if (before.kind == Kind::Shadow && !before.hole.isEmpty() && around(before.hole, draw.area, 3 / m_css))
            draw.shadow = last;
        // (A round border first, then what it holds, is how WebCore keeps
        // the one from shining through at the other's edge.)
        else if ((before.kind == Kind::Sign || before.kind == Kind::Line) && draw.ground != last && before.fade == none && draw.fade == none && before.area != draw.area && before.area.contains(draw.area) && around(before.area, draw.area, 6 / m_css))
            before.rimOf = last + 1;
    }
    // (A drawing's shapes are nobody's ground: the drawing is.)
    if (draw.kind != Kind::Drawing && draw.note != none && m_notes[draw.note].kind == MlxDarkNote::VectorImage)
        return;
    if (ground && draw.area.width() >= 2 && draw.area.height() >= 2)
        setGround(draw.area, static_cast<int>(&draw - m_draws.data()), path);
}

// Shadows, masks and rubbers: draws that are nobody's ground.
bool Pass::special(const SkPaint& paint, const SkRect& local)
{
    auto mode = paint.asBlendMode().value_or(SkBlendMode::kSrcOver);
    if ((mode == SkBlendMode::kSrc && !paint.getShader() && paint.getAlphaf() <= 0) || mode == SkBlendMode::kClear) {
        SkRect device = m_state.matrix.mapRect(local);
        if (device.intersect(m_state.clip))
            erase(device);
        return true;
    }
    if (paint.getImageFilter() || paint.getMaskFilter()) {
        // (What a box's shadow leaves out is the box; or it is painted under
        // the whole of it.)
        SkRect box = m_state.hole;
        if (!box.intersect(m_state.clip) || !box.intersect(m_bounds))
            box.setEmpty();
        if (auto* draw = add(Kind::Shadow, local, paint.getColor4f(), mode)) {
            draw->hole = box.isEmpty() ? draw->area : box;
            finish(*draw, false);
        } else {
            // (A box's shadow is painted far beside it and moved there by
            // the filter: it lies where the clip lets it.)
            Draw shadow;
            shadow.record = m_index;
            shadow.kind = Kind::Shadow;
            shadow.color = lens(paint.getColor4f());
            shadow.area = m_state.clip;
            shadow.group = m_state.group;
            shadow.note = m_note;
            shadow.hole = box;
            if (shadow.area.intersect(m_bounds)) {
                shadow.middle = { shadow.area.centerX(), shadow.area.centerY() };
                shadow.ground = groundAt(shadow.middle.fX, shadow.middle.fY);
                m_draws.push_back(shadow);
            }
        }
        return true;
    }
    switch (mode) {
    case SkBlendMode::kDst:
    case SkBlendMode::kDstIn:
    case SkBlendMode::kDstOut:
    case SkBlendMode::kSrcIn:
    case SkBlendMode::kSrcOut:
    case SkBlendMode::kXor:
        if (m_state.group != none)
            m_groups[m_state.group].masked = true;
        return true;
    default:
        return false;
    }
}

// The mean of a gradient's stops; one that is hardly there has little to say.
static SkColor4f middleOf(const std::vector<SkColor4f>& colors)
{
    SkColor4f sum { 0, 0, 0, 0 };
    for (auto& color : colors) {
        for (int i = 0; i < 3; ++i)
            sum[i] += color[i] * color.fA;
        sum.fA += color.fA;
    }
    for (int i = 0; i < 3 && sum.fA > 0; ++i)
        sum[i] /= sum.fA;
    sum.fA /= std::max<size_t>(1, colors.size());
    return sum;
}

void Pass::addFade(Draw& draw, const SkGradientBaseShader& shader, const SkMatrix& local)
{
    Fade fade;
    SkShaderBase::GradientInfo info;
    info.fColorCount = 0;
    switch (shader.asGradient(&info, nullptr)) {
    case SkShaderBase::GradientType::kLinear:
        fade.shape = Fade::Shape::Linear;
        break;
    case SkShaderBase::GradientType::kRadial:
        info.fPoint[1] = info.fPoint[0];
        info.fRadius[1] = info.fRadius[0];
        info.fRadius[0] = 0;
        fade.shape = Fade::Shape::Radial;
        break;
    case SkShaderBase::GradientType::kConical:
        fade.shape = Fade::Shape::Radial;
        break;
    default:
        break;
    }
    fade.points[0] = info.fPoint[0];
    fade.points[1] = info.fPoint[1];
    fade.radii[0] = info.fRadius[0];
    fade.radii[1] = info.fRadius[1];
    fade.tile = shader.getTileMode();
    fade.premultiplied = shader.interpolateInPremul();
    if (!SkMatrix::Concat(m_state.matrix, local).invert(&fade.inverse))
        fade.shape = Fade::Shape::Other;
    auto colors = shader.colors();
    fade.author.reserve(colors.size());
    for (auto& color : colors)
        fade.author.push_back(lens(color));
    fade.positions.reserve(colors.size());
    for (size_t i = 0; i < colors.size(); ++i)
        fade.positions.push_back(shader.getPos(i));
    draw.fade = static_cast<int>(m_fades.size());
    for (auto& color : colors)
        draw.translucent |= color.fA < 0.998f;
    draw.color = middleOf(fade.author);
    m_fades.push_back(std::move(fade));
}

// A fill of the shape in LOCAL (its bounds) with PAINT.
void Pass::fill(const SkPaint& paint, const SkRect& rect, bool unbounded, const SkPath* path)
{
    // (A stroke is what is round something, nobody's ground.)
    bool ground = paint.getStyle() != SkPaint::kStroke_Style;
    // (DrawPaint: the clip, in the recording's pixels.)
    SkRect local = rect;
    SkMatrix matrix = m_state.matrix;
    if (unbounded)
        m_state.matrix.reset();
    if (!special(paint, local)) {
        auto mode = paint.asBlendMode().value_or(SkBlendMode::kSrcOver);
        Kind kind = m_state.cutToShape ? Kind::Ink : Kind::Area;
        auto* shader = paint.getShader();
        SkColor4f constant;
        if (shader && !as_SB(shader)->isConstant(&constant)) {
            SkMatrix inner;
            sk_sp<SkShader> wrapped = as_SB(shader)->makeAsALocalMatrixShader(&inner);
            auto* base = as_SB(wrapped ? wrapped.get() : shader);
            if (base->type() == SkShaderBase::ShaderType::kGradientBase) {
                if (auto* draw = add(kind, local, paint.getColor4f(), mode)) {
                    if (unbounded)
                        std::swap(m_state.matrix, matrix);
                    addFade(*draw, *static_cast<const SkGradientBaseShader*>(base), wrapped ? inner : SkMatrix::I());
                    if (unbounded)
                        std::swap(m_state.matrix, matrix);
                    finish(*draw, ground && draw->kind == Kind::Area, path);
                }
            } else if (auto* draw = add(Kind::Pattern, local, paint.getColor4f(), mode)) {
                for (int group = draw->group; group != none; group = m_groups[group].parent)
                    m_groups[group].pictures = true;
                finish(*draw, ground, path);
            }
        } else {
            auto color = shader ? constant : paint.getColor4f();
            if (color.fA > 0.002f) {
                if (auto* draw = add(kind, local, color, mode))
                    finish(*draw, ground && draw->kind == Kind::Area, path);
            }
        }
    }
    if (unbounded)
        m_state.matrix = matrix;
}

void Pass::box(const SkPaint& paint, const SkRect& rect)
{
    bool strokes = paint.getStyle() == SkPaint::kStroke_Style;
    if (strokes || paint.getShader()) {
        if (!strokes) {
            fill(paint, rect, false);
            return;
        }
        if (special(paint, rect))
            return;
        SkRect outer = rect;
        outer.outset(paint.getStrokeWidth() / 2, paint.getStrokeWidth() / 2);
        if (auto* draw = add(Kind::Line, outer, paint.getColor4f(), SkBlendMode::kSrcOver))
            finish(*draw, false);
        return;
    }
    // Thin ones are lines.
    float scaleX = std::abs(m_state.matrix.getScaleX()) + std::abs(m_state.matrix.getSkewX());
    float scaleY = std::abs(m_state.matrix.getScaleY()) + std::abs(m_state.matrix.getSkewY());
    float thin = std::min(rect.width() * scaleX, rect.height() * scaleY) * m_css;
    float length = std::max(rect.width() * scaleX, rect.height() * scaleY) * m_css;
    if (thin > 4 && thin <= 8 && length >= 40 * thin)
        thin = 4; // A thick rule between a page's parts.
    if (thin <= 4 && !m_state.cutToShape && !special(paint, rect)) {
        if (paint.getAlphaf() > 0.002f) {
            // (A turned one is part of a sign: an arrow, a cross.)
            bool turned = !m_state.matrix.rectStaysRect() && length <= 48;
            if (auto* draw = add(turned ? Kind::Sign : Kind::Line, rect, paint.getColor4f(), paint.asBlendMode().value_or(SkBlendMode::kSrcOver)))
                finish(*draw, false);
        }
        return;
    }
    if (thin > 4 || m_state.cutToShape)
        fill(paint, rect, false);
}

void Pass::operator()(SkRecords::DrawDRRect* op)
{
    auto& outer = op->outer.getBounds();
    auto& inner = op->inner.getBounds();
    if (special(op->paint, outer))
        return;
    float thick = std::max({ inner.fLeft - outer.fLeft, inner.fTop - outer.fTop, outer.fRight - inner.fRight, outer.fBottom - inner.fBottom });
    float scale = std::max(std::abs(m_state.matrix.getScaleX()), std::abs(m_state.matrix.getSkewX()));
    if (op->paint.getShader()) {
        SkRect hole = m_state.hole;
        cut(inner);
        fill(op->paint, outer, false);
        m_state.hole = hole;
        return;
    }
    if (auto* draw = add(thick * scale * m_css <= 6 ? Kind::Line : Kind::Sign, outer, op->paint.getColor4f(), op->paint.asBlendMode().value_or(SkBlendMode::kSrcOver)))
        finish(*draw, false);
}

void Pass::operator()(SkRecords::DrawPoints* op)
{
    if (!op->count)
        return;
    SkRect bounds = SkRect::BoundsOrEmpty({ op->pts.data(), op->count });
    float half = std::max(op->paint.getStrokeWidth() / 2, 0.5f);
    bounds.outset(half, half);
    if (special(op->paint, bounds))
        return;
    if (op->paint.getShader())
        return;
    if (auto* draw = add(Kind::Line, bounds, op->paint.getColor4f(), op->paint.asBlendMode().value_or(SkBlendMode::kSrcOver)))
        finish(*draw, false);
}

// Whether PATH is a box. (Written with steps, h-5.4 and h5.4, a corner comes
// back beside itself by a rounding: no rectangle to Skia.)
static bool isBox(const SkPath& path)
{
    if (path.isRect(nullptr))
        return true;
    if (path.getSegmentMasks() != SkPath::kLine_SegmentMask || path.countPoints() < 4 || path.countPoints() > 5)
        return false;
    auto bounds = path.getBounds();
    const float near = std::max(bounds.width(), bounds.height()) * 0.0001f;
    auto points = path.points();
    SkPoint before = points.back();
    for (auto point : points) {
        bool corner = std::min(point.fX - bounds.fLeft, bounds.fRight - point.fX) <= near && std::min(point.fY - bounds.fTop, bounds.fBottom - point.fY) <= near;
        if (!corner || (std::abs(point.fX - before.fX) > near && std::abs(point.fY - before.fY) > near))
            return false;
        before = point;
    }
    return true;
}

// A path: an icon's part, a chart's line, or a shape that others lie on.
void Pass::sign(const SkPaint& paint, const SkRect& rect, const SkPath* path)
{
    SkRect outer = rect;
    bool strokes = paint.getStyle() == SkPaint::kStroke_Style;
    float scale = std::max(std::abs(m_state.matrix.getScaleX()), std::abs(m_state.matrix.getSkewX()));
    float thin = std::min(rect.width(), rect.height()) * scale * m_css;
    if (strokes)
        outer.outset(paint.getStrokeWidth() / 2, paint.getStrokeWidth() / 2);
    else if (path && thin <= 8 && std::max(rect.width(), rect.height()) * scale * m_css >= (thin <= 4 ? 24 : 40) * thin) {
        // What is long and thin is a line, whatever draws it (a border's side
        // is a box with slanting ends).
        box(paint, rect);
        return;
    }
    if (paint.getShader() || m_state.cutToShape) {
        fill(paint, outer, false, path && !isBox(*path) ? path : nullptr);
        return;
    }
    if (special(paint, outer) || paint.getAlphaf() <= 0.002f)
        return;
    auto* draw = add(Kind::Sign, outer, paint.getColor4f(), paint.asBlendMode().value_or(SkBlendMode::kSrcOver));
    if (!draw)
        return;
    if (path && draw->ground != none && draw->width >= 10 && draw->height >= 10) {
        // A ring that runs along the edge of what it lies on: a border.
        if (around(m_draws[draw->ground].area, draw->area, 6 / m_css) && (strokes || !path->contains(rect.centerX(), rect.centerY()))) {
            draw->kind = Kind::Line;
            finish(*draw, false);
            return;
        }
    }
    if (strokes && std::min(draw->width, draw->height) >= 64 && paint.getStrokeWidth() * scale * m_css <= 2) {
        // A large thin drawing: a chart's line, a circle for decoration.
        draw->kind = Kind::Line;
        finish(*draw, false);
        return;
    }
    bool ground = !strokes && draw->width >= 8 && draw->height >= 8;
    // (A path that is a box: rounded corners, a cut one.)
    if (path && isBox(*path))
        path = nullptr;
    draw->shaped = path && !path->isRRect(nullptr);
    finish(*draw, ground, path);
}

void Pass::operator()(SkRecords::DrawTextBlob* op)
{
    if (special(op->paint, op->blob->bounds().makeOffset(op->x, op->y)) || (op->paint.getAlphaf() <= 0.002f && !op->paint.getShader()))
        return;
    auto bounds = op->blob->bounds().makeOffset(op->x, op->y);
    // Its font, and where the words themselves begin and end on their line.
    float size = 16;
    bool bold = false;
    bool level = true;
    float line = 0;
    float starts = SK_ScalarInfinity;
    float ends = -SK_ScalarInfinity;
    for (SkTextBlobRunIterator run(op->blob.get()); !run.done(); run.next()) {
        bool first = starts > ends;
        if (first) {
            size = run.font().getSize();
            if (auto* typeface = run.font().getTypeface())
                bold = typeface->fontStyle().weight() >= SkFontStyle::kSemiBold_Weight;
        }
        bool across = run.positioning() == SkTextBlobRunIterator::kHorizontal_Positioning;
        if (!run.glyphCount() || !(across || run.positioning() == SkTextBlobRunIterator::kFull_Positioning)) {
            level = false;
            break;
        }
        auto* places = run.pos();
        unsigned last = run.glyphCount() - 1;
        float y = run.offset().y() + (across ? 0 : places[1]);
        if (first)
            line = y;
        level = level && std::abs(y - line) < 0.5f && (across || std::abs(places[2 * last + 1] - places[1]) < 0.5f);
        float x = run.offset().x();
        float begins = x + places[0];
        float closes = x + places[across ? last : 2 * last];
        starts = std::min({ starts, begins, closes });
        ends = std::max({ ends, begins, closes });
    }
    // (The bounds are the font's largest glyph's: the text's own height, and
    // the last letter's width about.)
    if (level) {
        if (bounds.height() > size * 1.5f) {
            bounds.fTop = op->y + line - size * 0.8f;
            bounds.fBottom = op->y + line + size * 0.2f;
        }
        starts = std::max(op->x + starts, bounds.fLeft);
        ends = std::clamp(op->x + ends + size * 0.6f, starts, std::max(starts, bounds.fRight));
    } else {
        starts = bounds.fLeft;
        ends = bounds.fRight;
    }
    auto mode = op->paint.asBlendMode().value_or(SkBlendMode::kSrcOver);
    auto* draw = add(Kind::Ink, bounds, op->paint.getColor4f(), mode);
    if (!draw)
        return;
    float scale = std::max(std::abs(m_state.matrix.getScaleY()), std::abs(m_state.matrix.getSkewY()));
    draw->height = size * scale * m_css;
    draw->bold = bold;
    auto words = m_state.matrix.mapRect(SkRect::MakeLTRB(starts, bounds.fTop, ends, bounds.fBottom));
    draw->starts = std::clamp(words.fLeft, draw->area.fLeft, draw->area.fRight);
    draw->ends = std::clamp(words.fRight, draw->starts, draw->area.fRight);
    if (auto* shader = op->paint.getShader()) {
        SkMatrix inner;
        sk_sp<SkShader> wrapped = as_SB(shader)->makeAsALocalMatrixShader(&inner);
        auto* base = as_SB(wrapped ? wrapped.get() : shader);
        if (base->type() != SkShaderBase::ShaderType::kGradientBase) {
            m_draws.pop_back();
            return;
        }
        addFade(*draw, *static_cast<const SkGradientBaseShader*>(base), wrapped ? inner : SkMatrix::I());
    }
    finish(*draw, false);
}

void Pass::setFrame(Draw& draw, const SkRect& whole)
{
    auto& matrix = m_state.matrix;
    if (draw.width < 64 || draw.height < 24 || !matrix.isScaleTranslate() || matrix.getScaleX() <= 0 || matrix.getScaleY() <= 0)
        return;
    draw.frame = static_cast<int>(m_frames.size());
    m_frames.push_back({ .whole = matrix.mapRect(whole) });
}

void Pass::picture(const SkPaint* paint, const SkImage* image, const SkRect& destination, const SkRect& source)
{
    auto mode = paint ? paint->asBlendMode().value_or(SkBlendMode::kSrcOver) : SkBlendMode::kSrcOver;
    if (!image || (paint && special(*paint, destination)))
        return;
    auto color = SkColors::kWhite;
    color.fA = paint ? paint->getAlphaf() : 1;
    if (auto* draw = add(Kind::Picture, destination, color, mode)) {
        for (int group = draw->group; group != none; group = m_groups[group].parent)
            m_groups[group].pictures = true;
        if (!image->isOpaque() && !source.isEmpty()) {
            float across = destination.width() / source.width();
            float down = destination.height() / source.height();
            setFrame(*draw, SkRect::MakeXYWH(destination.fLeft - source.fLeft * across, destination.fTop - source.fTop * down, image->width() * across, image->height() * down));
        }
        finish(*draw, true);
    }
}

// Colours that are the content:
//
// - Boxes in which a page lets choose a colour or shows its palette (or a
//   bar divided into colours): at least three in a row or a column, of one
//   size or side by side, with nothing on them, and nearly all different; of several hues, or large and each another colour
//   (the small ones of a chart's legend are a scale of one colour, a
//   calendar's days are alike).
// - A colour picker's: a field of one hue, or a gradient to it, that fades
//   to black (and to white) in one more gradient of just its size; and any
//   gradient through many hues.
// - The same with each box lying on the one before, a little shorter: only a
//   strip of each is seen. (One that moves is a layer of its own meanwhile.)
// - An emblem's: stripes painted one after the other, side by side, each a
//   colour of its own, a black one among them (a flag).
void Pass::findChoices()
{
    if (m_where.ground)
        m_chosen = m_where.ground->chosen();
    findEmblems();
    findSheaves();
    findRows();
    std::vector<int> boxes;
    for (size_t i = 0; i < m_draws.size(); ++i) {
        auto& draw = m_draws[i];
        if (draw.fade != none && draw.note == none && !isMasked(draw.group))
            findField(draw);
        if (draw.kind != Kind::Area || draw.fade != none || draw.texts || draw.others || draw.translucent || draw.note != none)
            continue;
        if (draw.width < 10 || draw.height < 10 || draw.width > 400 || draw.height > 400)
            continue;
        boxes.push_back(static_cast<int>(i));
        // (Of a row that is painted again in part.)
        draw.kept |= !m_whole && wasChosen(draw);
    }
    if (boxes.size() < 3)
        return;
    auto isSquare = [](const Draw& draw) {
        return draw.width <= 120 && draw.height <= 120 && draw.width <= 3 * draw.height && draw.height <= 3 * draw.width;
    };
    auto name = [&](const SkColor4f& color) {
        MlxDarkTone tone = m_palette.tone(color);
        if (tone.chroma() < 0.03f)
            return tone.l > 0.8f ? 100 : tone.l > 0.4f ? 101 : 102;
        return static_cast<int>(std::floor((std::atan2(tone.b, tone.a) + 3.14159265f) / 0.7f));
    };
    // (By their row, or their column.)
    for (bool rows : { true, false }) {
        auto across = [&](const Draw& draw) { return rows ? draw.area.centerY() : draw.area.centerX(); };
        auto along = [&](const Draw& draw) { return rows ? draw.area.centerX() : draw.area.centerY(); };
        std::sort(boxes.begin(), boxes.end(), [&](int one, int other) {
            float a = std::round(across(m_draws[one]) / 2), b = std::round(across(m_draws[other]) / 2);
            return a != b ? a < b : along(m_draws[one]) < along(m_draws[other]);
        });
        for (size_t start = 0; start < boxes.size();) {
            auto& first = m_draws[boxes[start]];
            size_t end = start + 1;
            while (end < boxes.size()) {
                auto& before = m_draws[boxes[end - 1]];
                auto& next = m_draws[boxes[end]];
                if (std::abs(across(next) - across(first)) > 2)
                    break;
                // (Side by side, of any length, as thick as each other.)
                bool touches = std::abs(rows ? next.area.fLeft - before.area.fRight : next.area.fTop - before.area.fBottom) <= 1 && std::abs(rows ? next.height - first.height : next.width - first.width) <= 2;
                if (!touches) {
                    if (!isSquare(first) || std::abs(next.width - first.width) > 2 || std::abs(next.height - first.height) > 2)
                        break;
                    float step = (along(next) - along(before)) * m_css;
                    if (step < 4 || step > 4 * std::max(first.width, first.height))
                        break;
                }
                ++end;
            }
            size_t count = end - start;
            if (count >= 3) {
                std::vector<int> names;
                std::vector<SkColor> colors;
                for (size_t i = start; i < end; ++i) {
                    names.push_back(name(m_draws[boxes[i]].color));
                    colors.push_back(mlxDarkWord(m_draws[boxes[i]].color));
                }
                std::sort(names.begin(), names.end());
                std::sort(colors.begin(), colors.end());
                size_t kinds = std::unique(names.begin(), names.end()) - names.begin();
                size_t different = std::unique(colors.begin(), colors.end()) - colors.begin();
                bool large = first.width >= 28 && first.height >= 28 && first.width * first.height >= 1000;
                bool apart = large && different == count;
                for (size_t i = start + 1; apart && i < end; ++i)
                    apart = m_palette.tone(m_draws[boxes[i]].color).distance(m_palette.tone(m_draws[boxes[i - 1]].color)) >= 0.04f;
                if ((kinds >= 3 && different * 4 >= count * 3) || apart) {
                    for (size_t i = start; i < end; ++i)
                        m_draws[boxes[i]].kept = true;
                }
            }
            start = end;
        }
    }
}

void Pass::findEmblems()
{
    auto isStripe = [](const Draw& draw) {
        return (draw.kind == Kind::Area || draw.kind == Kind::Sign || draw.kind == Kind::Line) && draw.fade == none && draw.note == none && !draw.translucent && !draw.shaped && draw.width <= 400 && draw.height <= 400;
    };
    auto near = [](float one, float other) { return std::abs(one - other) <= 1; };
    // Whether ONE and OTHER lie side by side: 1 in a column, 2 in a row.
    auto beside = [&](const SkRect& one, const SkRect& other) {
        if (near(one.fLeft, other.fLeft) && near(one.fRight, other.fRight) && (near(one.fBottom, other.fTop) || near(one.fTop, other.fBottom)))
            return 1;
        if (near(one.fTop, other.fTop) && near(one.fBottom, other.fBottom) && (near(one.fRight, other.fLeft) || near(one.fLeft, other.fRight)))
            return 2;
        return 0;
    };
    for (size_t start = 0; start + 2 < m_draws.size();) {
        size_t end = start + 1;
        int way = 0;
        if (isStripe(m_draws[start])) {
            for (; end < m_draws.size() && isStripe(m_draws[end]); ++end) {
                int next = beside(m_draws[end - 1].area, m_draws[end].area);
                if (!next || (way && next != way))
                    break;
                way = next;
            }
        }
        if (end - start >= 3) {
            unsigned strong = 0;
            bool black = false;
            for (size_t i = start; i < end; ++i) {
                MlxDarkTone tone = m_palette.tone(m_draws[i].color);
                strong += tone.chroma() > 0.1f;
                black |= tone.l < 0.35f && isNeutral(tone);
            }
            for (size_t i = start; black && strong >= 2 && i < end; ++i)
                m_draws[i].kept = true;
        }
        start = end;
    }
}

// Where DRAW is in the layer (CSS pixels): of one that is cut to the piece
// painted again as far as the layer remembers it.
SkRect Pass::wholeOf(const Draw& draw) const
{
    auto rect = inLayer(draw.area);
    if (!m_where.ground || m_whole)
        return rect;
    auto color = mlxDarkWord(draw.color);
    auto near = [](float one, float other) { return std::abs(one - other) <= 1.5f; };
    // From the middle of a side outwards, over what lies on it and is as
    // wide.
    auto follow = [&](float SkRect::*side, float step) {
        bool across = side == &SkRect::fLeft || side == &SkRect::fRight;
        float at = rect.*side + step;
        for (int sheets = 0; sheets < 4; ++sheets) {
            auto* area = across ? m_where.ground->at(at, rect.centerY()) : m_where.ground->at(rect.centerX(), at);
            if (!area || !(across ? near(area->rect.fTop, rect.fTop) && near(area->rect.fBottom, rect.fBottom) : near(area->rect.fLeft, rect.fLeft) && near(area->rect.fRight, rect.fRight)))
                return;
            if (area->author == color) {
                rect.*side = area->rect.*side;
                return;
            }
            at = area->rect.*side + step;
        }
    };
    if (draw.cutLeft)
        follow(&SkRect::fLeft, -1);
    if (draw.cutTop)
        follow(&SkRect::fTop, -1);
    if (draw.cutRight)
        follow(&SkRect::fRight, 1);
    if (draw.cutBottom)
        follow(&SkRect::fBottom, 1);
    return rect;
}

bool Pass::wasChosen(const Draw& draw) const
{
    if (m_chosen.empty())
        return false;
    auto rect = wholeOf(draw);
    auto color = mlxDarkWord(draw.color);
    return std::any_of(m_chosen.begin(), m_chosen.end(), [&](auto& area) { return area.author == color && around(area.rect, rect, 1.5f); });
}

// Whether SHEET lies on BELOW and is shorter at one end, and there only.
static bool isShorter(const SkRect& sheet, const SkRect& below)
{
    const float ends[4] = { sheet.fLeft - below.fLeft, sheet.fTop - below.fTop, below.fRight - sheet.fRight, below.fBottom - sheet.fBottom };
    return std::count_if(ends, ends + 4, [](float end) { return std::abs(end) <= 1; }) == 3 && std::count_if(ends, ends + 4, [](float end) { return end > 3; }) == 1;
}

void Pass::findSheaves()
{
    auto isSheet = [](const Draw& draw) {
        return draw.kind == Kind::Area && draw.fade == none && draw.note == none && !draw.translucent && !draw.texts && !draw.lines && draw.others <= 1 && draw.width >= 10 && draw.height >= 10 && draw.width <= 400 && draw.height <= 400;
    };
    for (size_t start = 0; start < m_draws.size();) {
        size_t end = start + 1;
        if (isSheet(m_draws[start])) {
            m_draws[start].kept |= wasChosen(m_draws[start]);
            auto lowest = wholeOf(m_draws[start]);
            auto below = lowest;
            for (; end < m_draws.size() && isSheet(m_draws[end]) && m_draws[end].ground == static_cast<int>(end) - 1; ++end) {
                auto sheet = wholeOf(m_draws[end]);
                if (!isShorter(sheet, below) || m_palette.tone(m_draws[end].color).distance(m_palette.tone(m_draws[end - 1].color)) < 0.03f)
                    break;
                m_draws[end].kept |= wasChosen(m_draws[end]);
                below = sheet;
            }
            if (end - start >= 3) {
                for (size_t i = start; i < end; ++i)
                    m_draws[i].kept = true;
                if (!m_whole)
                    m_sheaves.push_back(lowest);
            }
        }
        start = end;
    }
    if (m_draws.size() == 1 && m_whole && m_where.sheet && isSheet(m_draws[0]) && !m_draws[0].kept)
        findSheafBeneath(m_draws[0]);
}

// A sheet that is a layer of its own (as long as it moves), on others in
// the layers beneath.
void Pass::findSheafBeneath(Draw& draw)
{
    auto lowest = inLayer(draw.area);
    auto tone = m_palette.tone(draw.color);
    SkPoint point { lowest.centerX(), lowest.centerY() };
    for (int sheets = 1; sheets < 4; ++sheets) {
        MlxDarkGround::Area below;
        if (!m_where.sheet(point, below) || below.picture || below.rect.width() > 400 || below.rect.height() > 400 || !isShorter(lowest, below.rect))
            break;
        auto other = m_palette.tone(SkColor4f::FromColor(below.author));
        if (tone.distance(other) < 0.03f)
            break;
        draw.kept |= sheets == 2 || below.choice;
        // (The next one is seen beyond the end of this one.)
        auto& rect = below.rect;
        if (rect.fBottom > lowest.fBottom + 3)
            point.fY = rect.fBottom + 1;
        else if (rect.fTop < lowest.fTop - 3)
            point.fY = rect.fTop - 1;
        else if (rect.fRight > lowest.fRight + 3)
            point.fX = rect.fRight + 1;
        else
            point.fX = rect.fLeft - 1;
        lowest = rect;
        tone = other;
    }
    if (draw.kept && m_where.choose)
        m_where.choose(lowest);
}

// The cells of a table's row, a bar's keys: one empty among those that bear
// words is painted as they are.
void Pass::findRows()
{
    std::unordered_map<uint64_t, SkRect> rows;
    auto key = [](const Draw& draw) {
        return static_cast<uint64_t>(mlxDarkWord(draw.color)) << 32 | static_cast<uint32_t>(draw.ground + 1);
    };
    auto isCell = [](const Draw& draw) {
        return draw.kind == Kind::Area && draw.fade == none && draw.height <= 48 && draw.width <= 400;
    };
    for (int way = 0; way < 2; ++way) {
        // (Back as well: the empty one may be the first.)
        rows.clear();
        for (size_t i = 0; i < m_draws.size(); ++i) {
            auto& draw = m_draws[way ? m_draws.size() - 1 - i : i];
            if (!isCell(draw))
                continue;
            if (draw.named) {
                rows[key(draw)] = draw.area;
                continue;
            }
            if (rows.empty())
                continue;
            auto row = rows.find(key(draw));
            if (row != rows.end() && std::abs(row->second.fTop - draw.area.fTop) <= 1 && std::abs(row->second.fBottom - draw.area.fBottom) <= 1)
                draw.named = true;
        }
    }
}

void Pass::findField(Draw& draw)
{
    auto& fade = m_fades[draw.fade];
    // Hues: sixths of the circle that a strong colour is in.
    unsigned hues = 0;
    bool toBlack = false;
    bool toNothing = false;
    for (auto& stop : fade.author) {
        MlxDarkTone tone = m_palette.tone(opaque(stop));
        if (stop.fA > 0.9f && tone.chroma() > 0.12f)
            hues |= 1u << std::clamp(static_cast<int>((std::atan2(tone.b, tone.a) + 3.14159265f) / 1.04719755f), 0, 5);
        toBlack |= stop.fA > 0.99f && tone.l < 0.02f;
        toNothing |= stop.fA < 0.01f;
    }
    if (std::popcount(hues) >= 4) {
        draw.kept = true;
        return;
    }
    if (!toBlack || !toNothing || fade.author.size() != 2 || draw.width < 40 || draw.height < 40 || draw.width > 640 || draw.height > 640)
        return;
    std::vector<Draw*> under;
    for (int index = draw.ground; index != none && under.size() < 3; index = m_draws[index].ground) {
        auto& other = m_draws[index];
        if (other.kind != Kind::Area || std::abs(other.area.fLeft - draw.area.fLeft) > 1 || std::abs(other.area.fTop - draw.area.fTop) > 1 || std::abs(other.area.fRight - draw.area.fRight) > 1 || std::abs(other.area.fBottom - draw.area.fBottom) > 1)
            break;
        under.push_back(&other);
    }
    // (One of them has the hue.)
    bool strong = false;
    for (auto* other : under) {
        if (other->fade == none)
            strong |= other->color.fA > 0.9f && m_palette.tone(opaque(other->color)).chroma() > 0.1f;
        else {
            for (auto& stop : m_fades[other->fade].author)
                strong |= stop.fA > 0.9f && m_palette.tone(opaque(stop)).chroma() > 0.1f;
        }
    }
    if (!strong)
        return;
    draw.kept = true;
    for (auto* other : under)
        other->kept = true;
}

// --- The second walk: the colours ----------------------------------------------

static float along(const Fade& fade, SkPoint point)
{
    point = fade.inverse.mapPoint(point);
    float t = 0.5f;
    auto line = fade.points[1] - fade.points[0];
    if (fade.shape == Fade::Shape::Linear) {
        float length = line.dot(line);
        if (length > 0)
            t = (point - fade.points[0]).dot(line) / length;
    } else if (fade.shape == Fade::Shape::Radial) {
        float span = fade.radii[1] - fade.radii[0];
        if (std::abs(span) > 0.001f)
            t = ((point - fade.points[1]).length() - fade.radii[0]) / span;
    }
    if (fade.tile == SkTileMode::kRepeat)
        t -= std::floor(t);
    else if (fade.tile == SkTileMode::kMirror) {
        t = std::abs(std::fmod(t, 2.f));
        t = t > 1 ? 2 - t : t;
    }
    return std::clamp(t, 0.f, 1.f);
}

static SkColor4f fadeColor(const Fade& fade, const std::vector<SkColor4f>& colors, float t)
{
    size_t next = 0;
    while (next < colors.size() && fade.positions[next] < t)
        ++next;
    if (!next)
        return colors.front();
    if (next >= colors.size())
        return colors.back();
    float from = fade.positions[next - 1];
    float to = fade.positions[next];
    float part = to > from ? (t - from) / (to - from) : 0;
    auto& one = colors[next - 1];
    auto& other = colors[next];
    auto color = between(one, other, part);
    if (fade.premultiplied && color.fA > 0 && one.fA != other.fA) {
        for (int i = 0; i < 3; ++i)
            color[i] = (one[i] * one.fA * (1 - part) + other[i] * other.fA * part) / color.fA;
    }
    return color;
}

// What lies at a point beneath the draw INDEX.
MlxDarkPlace Pass::placeUnder(int index, float x, float y)
{
    int ground = groundUnder(index, x, y);
    for (int steps = mostGrounds; ground != none && m_draws[ground].mask && steps--;)
        ground = m_draws[ground].ground;
    if (ground == none)
        return placeBeneath({ x, y });
    ++m_films;
    ++m_looks;
    auto place = placeAt(ground, x, y);
    --m_films;
    return place;
}

MlxDarkPlace Pass::placeAt(int index, float x, float y)
{
    auto& draw = m_draws[index];
    if (!draw.resolved)
        resolve(index);
    if (draw.frame != none) {
        auto& frame = m_frames[draw.frame];
        SkColor4f author, shown;
        if (frame.verdict.at((x - frame.whole.fLeft) / frame.whole.width(), (y - frame.whole.fTop) / frame.whole.height(), author, shown)) {
            author.fA *= frame.alpha;
            shown.fA *= frame.alpha;
            MlxDarkPlace place { mlxDarkOver(author, frame.beneath.author), mlxDarkOver(shown, frame.beneath.shown), frame.beneath.picture };
            // Mostly there, and as it was: what lies on it stays.
            if (author.fA >= 0.5f && sameColor(opaque(author), opaque(shown))) {
                place.author = place.shown;
                place.picture = true;
            }
            return place;
        }
    }
    if (m_films >= (m_looks < mostLooks ? mostFilms : 1))
        return { draw.author, draw.shown, draw.picture };
    if (draw.film) {
        auto place = placeUnder(index, x, y);
        return { mlxDarkOver(draw.filmAuthor, place.author), mlxDarkOver(draw.filmShown, place.shown), place.picture && draw.filmAuthor.fA < 0.85f };
    }
    if (draw.fade == none)
        return { draw.author, draw.shown, draw.picture };
    // A gradient: its colours at that point.
    auto& fade = m_fades[draw.fade];
    auto beneath = draw.translucent && !draw.blends ? placeUnder(index, x, y) : fade.beneath;
    float t = along(fade, { x, y });
    auto author = mlxDarkOver(fadeColor(fade, fade.author, t), beneath.author);
    auto shown = mlxDarkOver(fadeColor(fade, fade.shown.empty() ? fade.author : fade.shown, t), beneath.shown);
    return { author, shown, draw.picture };
}

// What DRAW lies on.
MlxDarkPlace Pass::placeOf(Draw& draw)
{
    if (draw.veil != none && draw.fade == none)
        return placeOfVeil(draw);
    if (draw.ground != none && (draw.kind == Kind::Picture || draw.kind == Kind::Drawing)) {
        // A logo in several layers: each lies on what is beneath them all,
        // not on the one before.
        auto& below = m_draws[draw.ground];
        if ((below.kind == Kind::Picture || below.kind == Kind::Drawing) && around(below.area, draw.area, 2 / m_css)) {
            resolve(draw.ground);
            if (below.open && !below.picture)
                return below.on;
        }
    }
    auto [x, y] = draw.middle;
    if (draw.ground != none)
        return placeAt(draw.ground, x, y);
    MlxDarkPlace place;
    if (draw.elsewhere) {
        // (An area's own piece there, painted before: what it lies on.)
        if (auto* area = m_where.ground->at((x + m_where.rect.fLeft) * m_css, (y + m_where.rect.fTop) * m_css)) {
            bool own = draw.kind == Kind::Area && area->author == mlxDarkWord(draw.color);
            place.author = SkColor4f::FromColor(own ? area->beneathAuthor : area->author);
            place.shown = SkColor4f::FromColor(own ? area->beneathShown : area->shown);
            place.picture = area->picture;
            return place;
        }
    }
    return placeBeneath(draw.middle);
}

// What a light veil lies on: as it was told before for a piece of it, or by
// what is all over it.
MlxDarkPlace Pass::placeOfVeil(Draw& draw)
{
    if (m_where.ground && !m_whole) {
        auto color = draw.color;
        color.fA *= groupAlpha(draw.group);
        if (auto* area = m_where.ground->veil((draw.middle.fX + m_where.rect.fLeft) * m_css, (draw.middle.fY + m_where.rect.fTop) * m_css, color))
            return { SkColor4f::FromColor(area->beneathAuthor), SkColor4f::FromColor(area->beneathShown), false };
    }
    constexpr int count = Veil::steps * Veil::steps;
    std::array<MlxDarkPlace, count> places;
    for (int i = 0; i < count; ++i) {
        auto point = Veil::point(draw.area, i);
        if (int ground = m_veils[draw.veil].grounds[i]; ground != none)
            places[i] = placeAt(ground, point.fX, point.fY);
        else
            places[i] = placeBeneath(point, false);
    }
    int best = static_cast<int>(mlxDarkBeneathVeil(places.data(), count));
    return m_veils[draw.veil].grounds[best] == none ? placeBeneath(Veil::point(draw.area, best)) : places[best];
}

// What lies at a point in the layers beneath, or the page's paper. (NOTED:
// when that changes, this is to be painted again.)
MlxDarkPlace Pass::placeBeneath(SkPoint local, bool noted)
{
    MlxDarkPlace place;
    SkPoint point { (local.fX + m_where.rect.fLeft) * m_css, (local.fY + m_where.rect.fTop) * m_css };
    if (m_where.beneath && m_where.beneath(point, place)) {
        place.author = lens(place.author);
        place.shown = lens(place.shown);
        auto author = mlxDarkWord(place.author);
        auto shown = mlxDarkWord(place.shown);
        bool known = false;
        for (auto& other : m_foreign)
            known |= other.author == author && other.shown == shown && std::abs(other.point.fX - point.fX) < 64 && std::abs(other.point.fY - point.fY) < 64;
        if (noted && !known && m_foreign.size() < 64)
            m_foreign.push_back({ point, author, shown });
        return place;
    }
    // The page's paper.
    place.author = lens(SkColors::kWhite);
    place.shown = lens(m_palette.color(SkColors::kWhite, MlxDarkRole::Section, SkColors::kWhite, SkColors::kWhite));
    place.picture = false;
    return place;
}

void Pass::setPaint(int index, const std::function<void(SkPaint&)>& change)
{
    struct Changer {
        const std::function<void(SkPaint&)>& change;
        template<typename T> void operator()(T* op)
        {
            if constexpr (T::kTags & SkRecords::kHasPaint_Tag)
                apply(op->paint);
        }
        void apply(SkPaint& paint) { change(paint); }
        void apply(SkRecords::Optional<SkPaint>& paint)
        {
            if (paint)
                change(*paint);
        }
    };
    Changer changer { change };
    m_record.mutate(index, changer);
}

void Pass::setColor(int index, const SkColor4f& color)
{
    ++m_changed;
    setPaint(index, [&](SkPaint& paint) {
        paint.setShader(nullptr);
        paint.setColor4f(lens(color));
    });
}

// A picture without a hole that is of one colour all over becomes a box to
// paint with a colour: no pixel of it is read any more. False where it is
// not that easy.
bool Pass::paintFlat(int index)
{
    auto flat = [](SkPaint& paint) {
        paint.setShader(nullptr);
        paint.setColorFilter(nullptr);
        paint.setStyle(SkPaint::kFill_Style);
    };
    struct Finder {
        const decltype(flat)& flat;
        SkPaint paint { };
        SkRect rect { };
        bool isImage { false };
        bool isDone { false };
        void take(const SkRecords::Optional<SkPaint>& from, const SkRect& area)
        {
            if (from)
                paint = *from;
            rect = area;
            isImage = true;
        }
        void operator()(SkRecords::DrawImage* op) { take(op->paint, SkRect::MakeXYWH(op->left, op->top, op->image->width(), op->image->height())); }
        void operator()(SkRecords::DrawImageRect* op)
        {
            // (Past its edges a picture is not painted.)
            if (SkRect::Make(op->image->bounds()).contains(op->src))
                take(op->paint, op->dst);
        }
        void operator()(SkRecords::DrawImageLattice*) { }
        template<typename T> void operator()(T* op)
        {
            if constexpr ((T::kTags & SkRecords::kHasPaint_Tag) && requires { op->paint.getShader(); }) {
                SkTileMode modes[2];
                auto* shader = op->paint.getShader();
                if (shader && shader->isAImage(nullptr, modes) && modes[0] != SkTileMode::kDecal && modes[1] != SkTileMode::kDecal) {
                    flat(op->paint);
                    isDone = true;
                }
            }
        }
    };
    Finder finder { flat };
    m_record.mutate(index, finder);
    if (finder.isImage) {
        flat(finder.paint);
        new (m_record.replace<SkRecords::DrawRect>(index)) SkRecords::DrawRect { finder.paint, finder.rect };
        return true;
    }
    return finder.isDone;
}

bool Pass::isKept(const Draw& draw) const
{
    if (draw.kept || keptGroup(draw.group))
        return true;
    if (!m_where.kept.empty()) {
        float x = (draw.area.centerX() + m_where.rect.fLeft) * m_css;
        float y = (draw.area.centerY() + m_where.rect.fTop) * m_css;
        for (auto& rect : m_where.kept) {
            if (holds(rect, x, y) && draw.area.width() * m_css <= rect.width() + 2 && draw.area.height() * m_css <= rect.height() + 2)
                return true;
        }
    }
    return false;
}

// What a piece of a layer painted again finds of DRAW, an area of colour
// AUTHOR (as seen) that goes on outside the piece: its part beside it.
const MlxDarkGround::Area* Pass::remembered(const Draw& draw, SkColor author) const
{
    if (!m_where.ground || m_whole || m_where.ground->isEmpty())
        return nullptr;
    auto& rect = draw.area;
    bool left = m_edgeLeft && rect.fLeft <= 1;
    bool top = m_edgeTop && rect.fTop <= 1;
    bool right = m_edgeRight && rect.fRight >= m_bounds.fRight - 1;
    bool bottom = m_edgeBottom && rect.fBottom >= m_bounds.fBottom - 1;
    if (!left && !top && !right && !bottom)
        return nullptr;
    // Just outside, at three places of each such edge.
    for (float part : { 0.5f, 0.1f, 0.9f }) {
        float x = rect.fLeft + rect.width() * part;
        float y = rect.fTop + rect.height() * part;
        float out = 1.5f / m_css;
        for (auto [cut, point] : { std::pair { left, SkPoint { -out, y } }, { right, SkPoint { m_bounds.fRight + out, y } }, { top, SkPoint { x, -out } }, { bottom, SkPoint { x, m_bounds.fBottom + out } } }) {
            if (!cut)
                continue;
            auto* area = m_where.ground->at((point.fX + m_where.rect.fLeft) * m_css, (point.fY + m_where.rect.fTop) * m_css);
            if (area && area->author == author && !area->picture)
                return area;
        }
    }
    return nullptr;
}

void Pass::resolveFade(Draw& draw, const MlxDarkPlace& place, MlxDarkRole role)
{
    auto& fade = m_fades[draw.fade];
    fade.beneath = place;
    fade.shown.reserve(fade.author.size());
    bool changed = false;
    bool clear = std::any_of(fade.author.begin(), fade.author.end(), [](auto& stop) { return stop.fA < 0.05f; });
    for (auto& stop : fade.author) {
        // (A stop is as its colour is, whatever its alpha: it fades.)
        auto color = m_palette.color(opaque(stop), role, place.author, place.shown);
        // (To the page's own colour, over a picture, a coloured shape: the
        // page's.)
        if (clear && !sameColor(opaque(stop), place.author)) {
            int steps = mostGrounds;
            for (int index = draw.ground; index != none && steps--; index = m_draws[index].ground) {
                auto& below = m_draws[index];
                if (below.kind == Kind::Area && below.color.fA >= 0.998f && below.fade == none && sameColor(below.author, opaque(stop))) {
                    color = below.shown;
                    break;
                }
            }
        }
        color.fA = stop.fA;
        changed |= !sameColor(color, stop);
        fade.shown.push_back(color);
    }
    draw.author = mlxDarkOver(draw.color, place.author);
    draw.shown = mlxDarkOver(middleOf(fade.shown), place.shown);
    if (changed)
        setStops(draw);
}

// DRAW painted with its gradient's colours as they are to be shown.
void Pass::setStops(Draw& draw)
{
    auto& fade = m_fades[draw.fade];
    ++m_changed;
    std::vector<SkColor4f> stops;
    stops.reserve(fade.shown.size());
    for (auto& color : fade.shown)
        stops.push_back(lens(color));
    setPaint(draw.record, [&](SkPaint& paint) {
        auto* shader = paint.getShader();
        SkMatrix local;
        sk_sp<SkShader> wrapped = as_SB(shader)->makeAsALocalMatrixShader(&local);
        auto* base = as_SB(wrapped ? wrapped.get() : shader);
        auto* old = static_cast<const SkGradientBaseShader*>(base);
        SkShaderBase::GradientInfo info;
        info.fColorCount = 0;
        auto type = old->asGradient(&info, nullptr);
        SkGradient colors { { { stops.data(), stops.size() }, { fade.positions.data(), fade.positions.size() }, old->getTileMode(), old->colorSpace() }, old->interpolation() };
        const SkMatrix* matrix = wrapped ? &local : nullptr;
        sk_sp<SkShader> made;
        switch (type) {
        case SkShaderBase::GradientType::kLinear:
            made = SkShaders::LinearGradient(info.fPoint, colors, matrix);
            break;
        case SkShaderBase::GradientType::kRadial:
            made = SkShaders::RadialGradient(info.fPoint[0], info.fRadius[0], colors, matrix);
            break;
        case SkShaderBase::GradientType::kConical:
            made = SkShaders::TwoPointConicalGradient(info.fPoint[0], info.fRadius[0], info.fPoint[1], info.fRadius[1], colors, matrix);
            break;
        case SkShaderBase::GradientType::kSweep: {
            float from = -info.fPoint[1].fY * 360;
            float to = (1 / info.fPoint[1].fX - info.fPoint[1].fY) * 360;
            made = SkShaders::SweepGradient(info.fPoint[0], from, to, colors, matrix);
            break;
        }
        default:
            break;
        }
        if (made)
            paint.setShader(std::move(made));
    });
}

// A box painted again alone, as one under the pointer is (a row, a button, a
// card), ends where the piece does: known by what lay there, on the same
// ground, with the same end; and beside it lies another colour (else it goes
// on there, or is one with that).
void Pass::findEnds(Draw& draw, const MlxDarkPlace& place)
{
    bool* cuts[4] = { &draw.cutLeft, &draw.cutTop, &draw.cutRight, &draw.cutBottom };
    if (!m_where.ground || m_whole || std::none_of(cuts, cuts + 4, [](bool* cut) { return *cut; }))
        return;
    auto rect = inLayer(draw.area);
    const float ends[4] = { rect.fLeft, rect.fTop, rect.fRight, rect.fBottom };
    auto author = mlxDarkWord(draw.author);
    auto beneathAuthor = mlxDarkWord(place.author);
    auto beneathShown = mlxDarkWord(place.shown);
    for (int side = 0; side < 4; ++side) {
        if (!*cuts[side])
            continue;
        bool across = side == MlxDarkLeft || side == MlxDarkRight;
        float in = side == MlxDarkLeft || side == MlxDarkTop ? 1 : -1;
        bool endsHere = false, goesOn = false;
        for (float part : { 0.5f, 0.1f, 0.9f }) {
            auto at = [&](float off) {
                return across ? m_where.ground->at(ends[side] + off, rect.fTop + rect.height() * part) : m_where.ground->at(rect.fLeft + rect.width() * part, ends[side] + off);
            };
            if (auto* beside = at(-1.5f * in); beside && beside->author == author && draw.fade == none)
                goesOn = true;
            auto* known = at(in);
            if (!known || known->cut >> side & 1 || known->beneathAuthor != beneathAuthor || known->beneathShown != beneathShown)
                continue;
            const float others[4] = { known->rect.fLeft, known->rect.fTop, known->rect.fRight, known->rect.fBottom };
            endsHere |= std::abs(others[side] - ends[side]) <= 1;
        }
        if (endsHere)
            draw.ended |= 1 << side;
        if (endsHere && !goesOn)
            *cuts[side] = false;
    }
}

// An area by what is known of it: its colour (translucent as it is), its
// size in CSS pixels, and the width that it lies in.
struct AreaFacts {
    SkColor4f color;
    SkColor4f author;
    float width { 0 };
    float height { 0 };
    float whole { 0 };
    bool cut { false };
    bool faded { false };
    bool masked { false };
    bool lighter { false };
    bool alone { false };
    // Words are on its middle line; at its start, with room after them.
    bool named { false };
    bool begun { false };
    // As high as a field to write in and right beside it.
    bool joined { false };
    // The whole layer's.
    float opacity { 1 };
};

// A field to write in, light on what stayed: long and low, empty or with
// words at its start (in the middle: a button, white to be seen).
static bool isField(const AreaFacts& area, const MlxDarkPlace& place, const MlxDarkTone& own)
{
    return (area.alone || area.begun || (!area.named && !place.picture)) && area.width >= 100 && area.height >= 20 && area.height <= 64 && area.width >= 3 * area.height && area.color.fA >= 0.85f && own.l > 0.9f;
}

// What it is for; nothing: it stays.
static std::optional<MlxDarkRole> roleOf(const AreaFacts& area, const MlxDarkPlace& place, MlxDarkPalette& palette)
{
    auto& color = area.color;
    float width = area.width;
    float height = area.height;
    MlxDarkTone tone = palette.tone(area.author);
    MlxDarkTone own = palette.tone(opaque(color));
    if (sameColor(place.author, place.shown)) {
        // On a dark ground, a photo or a field that stayed: only what is
        // light, covers it and is large (or a band across it) turns, a field
        // to write in, on a dark page's ground as on a coloured band, and
        // the button that is one with it.
        bool large = (width >= 160 && height >= 64 && width * height >= 24000) || (width >= 480 && height >= 24 && width >= area.whole * 0.6f && !area.alone);
        bool field = area.joined || isField(area, place, own);
        if (!(large || field) || color.fA < 0.85f || own.l < 0.8f || (own.chroma() > 0.09f && !area.faded))
            return { };
        return MlxDarkRole::Section;
    }
    // On a strong colour that only became deeper, a white button is still
    // one, and stands as it does on such a colour that stayed. (No button: a
    // sign, a field, a band across it, what is of the ground's own colour.)
    MlxDarkTone before = palette.tone(place.author);
    MlxDarkTone now = palette.tone(place.shown);
    if (!place.picture && before.chroma() > 0.1f && now.chroma() > 0.08f && now.l >= 0.4f && now.l < before.l && !(width >= 160 && height >= 64 && width * height >= 24000)) {
        bool sign = area.masked || (area.alone && width <= 24 && height <= 24);
        bool band = width >= 480 && width >= area.whole * 0.6f;
        if (!sign && !band && !isField(area, place, own) && !sameColor(area.author, place.author))
            return { };
    }
    // A veil over a part of the page darkens it still.
    float alpha = color.fA * area.opacity;
    if (!area.faded && alpha < 0.85f && alpha >= 0.15f && own.l < 0.8f && isNeutral(own) && width >= 240 && height >= 120)
        return own.l < 0.4f ? std::nullopt : std::optional { MlxDarkRole::Veil };
    // A dark band, a dark panel: the author's dark design.
    if (!area.faded && !area.masked && color.fA >= 0.85f && tone.l < 0.5f && height >= 24 && (width * height >= 16000 || (width >= 240 && width >= area.whole * 0.6f)))
        return { };

    bool large = width >= 200 && height >= 120 && width * height >= 90000;
    // A strong tint means something, however large; under lighter papers it
    // is a ground like others.
    bool meant = tone.l > 0.6f && tone.chroma() > 0.012f && tone.chroma() < 0.1f && tone.distance(palette.tone(place.author)) >= 0.055f;
    if ((area.lighter && tone.l >= 0.8f) || (large && !(meant && !area.cut)))
        return MlxDarkRole::Section;
    // Nothing on it and small, or cut to an icon's shape by a mask: a sign.
    if (!area.faded && ((area.alone && width <= 24 && height <= 24) || (area.masked && width <= 200 && height <= 200)) && tone.contrast(palette.tone(place.author)) >= 1.5f)
        return MlxDarkRole::LargeText;
    // A button, a tag, a key, a bar's heading, a row of a list.
    if (area.named && height <= 48 && width <= 400)
        return MlxDarkRole::Button;
    return MlxDarkRole::Object;
}

// The colour a drop shadow's filter gives (GraphicsContextSkia's), and
// whether it blurs.
static bool shadowColor(const SkImageFilter* filter, SkColor& color, bool& blurs)
{
    for (int depth = 0; filter && depth < 6; ++depth) {
        SkColorFilter* node = nullptr;
        if (filter->isColorFilterNode(&node)) {
            sk_sp<SkColorFilter> held(node);
            SkBlendMode mode;
            if (!held->asAColorMode(&color, &mode))
                return false;
            // (An inset one: the colour outside, a black shadow within.)
            auto* inner = filter->countInputs() ? filter->getInput(0) : nullptr;
            SkColor other;
            bool blursWithin = inner != nullptr;
            if (inner && shadowColor(inner, other, blursWithin))
                blurs = blursWithin;
            else {
                // (A blur by nothing is a blur by its type: does it spread?)
                auto box = SkRect::MakeWH(100, 100);
                blurs = inner && inner->computeFastBounds(box).width() > box.width() + 0.5f;
            }
            return true;
        }
        filter = filter->countInputs() ? filter->getInput(0) : nullptr;
    }
    return false;
}

// The drop shadow's FILTER with COLOR in the place of its own; null when it
// is built in another way than WebCore's (its colour over the blur, moved).
static sk_sp<SkImageFilter> shadowInColor(const SkImageFilter& filter, const SkColor4f& color)
{
    SkColorFilter* node = nullptr;
    if (filter.isColorFilterNode(&node)) {
        sk_sp<SkColorFilter> held(node);
        SkColor old;
        SkBlendMode mode;
        if (!held->asAColorMode(&old, &mode) || mode != SkBlendMode::kSrcIn)
            return nullptr;
        return SkImageFilters::ColorFilter(SkColorFilters::Blend(color, nullptr, mode), sk_ref_sp(filter.getInput(0)));
    }
    auto* moved = filter.countInputs() == 1 ? filter.getInput(0) : nullptr;
    if (!moved || !moved->isColorFilterNode(nullptr))
        return nullptr;
    // Only moved, wherever it is and however large?
    auto way = [&](const SkRect& box) {
        auto before = moved->computeFastBounds(box), after = filter.computeFastBounds(box);
        bool same = std::abs(before.width() - after.width()) < 0.01f && std::abs(before.height() - after.height()) < 0.01f;
        return same ? std::optional { SkPoint { after.fLeft - before.fLeft, after.fTop - before.fTop } } : std::nullopt;
    };
    auto offset = way(SkRect::MakeLTRB(0, 0, 64, 64)), other = way(SkRect::MakeLTRB(-4096, -2048, 4096, 8192));
    if (!offset || !other || SkPoint::Distance(*offset, *other) > 0.01f)
        return nullptr;
    auto inner = shadowInColor(*moved, color);
    return inner ? SkImageFilters::MatrixTransform(SkMatrix::Translate(offset->fX, offset->fY), SkFilterMode::kLinear, std::move(inner)) : nullptr;
}

// Whether DRAW, a box, casts a blurred shadow: it floats.
bool Pass::floats(const Draw& draw)
{
    for (int index = draw.shadow; index >= 0 && index > draw.shadow - 6 && m_draws[index].kind == Kind::Shadow; --index) {
        auto& shadow = m_draws[index];
        if (!around(shadow.hole, draw.area, 3 / m_css))
            break;
        const SkImageFilter* filter = nullptr;
        setPaint(shadow.record, [&](SkPaint& paint) { filter = paint.getImageFilter(); });
        SkColor word = mlxDarkWord(shadow.color);
        bool blurs = true;
        if (filter && !shadowColor(filter, word, blurs))
            continue;
        if (blurs && SkColorGetA(word) >= 8)
            return true;
    }
    return false;
}

AreaFacts Pass::factsOf(const Draw& draw, const SkColor4f& color, const SkColor4f& author)
{
    AreaFacts facts { color, author };
    // An edge that the recording cuts: how far it goes on is not known.
    facts.width = draw.cutLeft || draw.cutRight ? 100000 : draw.width;
    facts.height = draw.cutTop || draw.cutBottom ? 100000 : draw.height;
    facts.whole = m_where.layer.isEmpty() ? m_bounds.width() * m_css : m_where.layer.width() * m_css;
    facts.cut = draw.cutLeft && draw.cutTop && draw.cutRight && draw.cutBottom;
    facts.faded = draw.fade != none;
    facts.masked = isMasked(draw.group);
    facts.lighter = draw.lighter;
    facts.alone = !draw.texts && !draw.others && !draw.lines;
    facts.named = draw.named;
    // (A button's name stands in its middle, or before its arrow.)
    facts.begun = draw.named && (draw.after >= 2 * draw.before + 8 || (draw.after >= draw.before + 12 && draw.before <= 16 && !draw.others));
    facts.opacity = m_where.opacity;
    return facts;
}

// Whether DRAW, small and light on PLACE, is as high as a field to write in
// that lies there and begins where that ends: a search's button.
bool Pass::joinsField(const Draw& draw, const MlxDarkPlace& place)
{
    if (draw.fade != none || draw.width > 72 || draw.height < 20 || draw.height > 64)
        return false;
    int own = static_cast<int>(&draw - m_draws.data());
    int last = std::min(own + 8, static_cast<int>(m_draws.size()) - 1);
    for (int index = std::max(own - 8, 0); index <= last; ++index) {
        auto& other = m_draws[index];
        if (index == own || other.kind != Kind::Area || other.ground != draw.ground || other.fade != none)
            continue;
        if (std::abs(other.area.fTop - draw.area.fTop) * m_css > 1.5f || std::abs(other.area.fBottom - draw.area.fBottom) * m_css > 1.5f)
            continue;
        if (std::min(std::abs(other.area.fRight - draw.area.fLeft), std::abs(draw.area.fRight - other.area.fLeft)) * m_css > 3)
            continue;
        if (isField(factsOf(other, other.color, mlxDarkOver(other.color, place.author)), place, m_palette.tone(opaque(other.color))))
            return true;
    }
    return false;
}

// A film of the paper's own colour over the tints that lie on it (a wave in a
// header, white at a quarter, over pale ones): the author's page does not show
// it beside them. The paper, or null.
const Draw* Pass::paperOfFilm(const Draw& draw, const SkColor4f& color) const
{
    // (With words on it a denser one is a card.)
    if (draw.fade != none || draw.note != none || color.fA >= (draw.texts ? 0.4f : 0.6f) || draw.ground == none)
        return nullptr;
    int steps = mostGrounds;
    for (int index = draw.ground; index != none && steps--; index = m_draws[index].ground) {
        auto& below = m_draws[index];
        if (below.kind != Kind::Area || below.note != none || below.picture)
            return nullptr;
        if (below.color.fA >= 0.998f && below.fade == none)
            return index != draw.ground && below.resolved && sameColor(below.author, opaque(color)) && !sameColor(below.author, below.shown) ? &below : nullptr;
    }
    return nullptr;
}

void Pass::resolveArea(Draw& draw, const MlxDarkPlace& place)
{
    float outside = groupAlpha(draw.group);
    SkColor4f color = draw.color;
    color.fA *= outside;
    draw.author = mlxDarkOver(color, place.author);
    draw.shown = mlxDarkOver(color, place.shown);
    draw.film = color.fA < 0.998f && draw.fade == none && !draw.blends;
    draw.filmAuthor = draw.filmShown = color;
    draw.picture = place.picture && color.fA < 0.85f;
    if (isKept(draw))
        return;
    if (isLettered(draw.group)) {
        // (Its shape is a text's.)
        if (!sameColor(place.author, place.shown)) {
            if (draw.fade != none)
                resolveFade(draw, place, MlxDarkRole::LargeText);
            else
                resolveInk(draw, place);
        }
        return;
    }
    findEnds(draw, place);
    auto facts = factsOf(draw, color, draw.author);
    facts.joined = sameColor(place.author, place.shown) && joinsField(draw, place);
    auto wanted = roleOf(facts, place, m_palette);
    auto word = mlxDarkWord(draw.author);
    auto* before = draw.translucent || draw.fade != none ? nullptr : remembered(draw, word);
    if (sameColor(place.author, place.shown) && !m_whole && m_where.ground) {
        // A field, a button: what a piece shows of it and of its band may be
        // too little to tell. As it was.
        auto rect = inLayer(draw.area);
        for (float part : { 0.5f, 0.1f, 0.9f }) {
            auto* known = before ? before : m_where.ground->at(rect.fLeft + rect.width() * part, rect.fTop + rect.height() * part);
            if (!known || known->author != word || known->beneathAuthor != mlxDarkWord(place.author) || known->beneathShown != mlxDarkWord(place.shown))
                continue;
            wanted = known->shown == known->author ? std::nullopt : std::optional { MlxDarkRole::Section };
            break;
        }
    }
    if (!wanted)
        return;
    // The paper of a layer of its own (a header that stays while the page
    // moves, a dialog) keeps its shade, whatever it lies on just now.
    if (!before && draw.ground == none && !draw.elsewhere && draw.fade == none && !draw.translucent && color.fA >= 0.998f && m_where.ground && m_where.beneath) {
        auto rect = inLayer(draw.area);
        for (float part : { 0.5f, 0.02f, 0.98f }) {
            auto* known = m_where.ground->at(rect.fLeft + rect.width() * part, rect.fTop + rect.height() * part);
            if (!known || known->author != word || known->picture)
                continue;
            if (known->shown != word)
                before = known;
            break;
        }
    }
    auto role = *wanted;
    if (draw.fade != none) {
        // (Some draw their lines as gradients.)
        resolveFade(draw, place, std::min(draw.width, draw.height) <= 4 ? MlxDarkRole::Line : role);
        return;
    }
    SkColor4f result;
    if (before)
        result = SkColor4f::FromColor(before->shown);
    else if (auto* paper = paperOfFilm(draw, color)) {
        result = paper->shown;
        result.fA = color.fA;
    } else {
        result = m_palette.color(color, role, place.author, place.shown);
        // Paper on the same paper: seen by its shadow alone, which a dark
        // page does not show. What floats is lighter there; what does not is
        // one with it.
        auto own = m_palette.tone(opaque(color));
        const bool white = color.fA >= 0.85f && own.l > 0.98f && own.chroma() < 0.01f;
        if (white && draw.ground != none && m_draws[draw.ground].veil != none && m_draws[draw.ground].fade == none && draw.width >= 200 && draw.height >= 48 && !sameColor(place.author, place.shown)) {
            // (A dialog on its veil, whatever shines through that.)
            result = mlxDarkRaised(opaque(result));
            result.fA = color.fA;
        } else if (color.fA >= 0.85f && !place.picture && sameColor(draw.author, place.author) && !sameColor(place.author, place.shown)) {
            if (draw.shadow != none && floats(draw)) {
                result = mlxDarkRaised(place.shown);
                result.fA = color.fA;
            } else if (color.fA >= 0.998f)
                result = place.shown;
        } else if (white && place.picture && draw.shadow != none && floats(draw)) {
            // (A menu over a photo and the page below it.)
            result = mlxDarkRaised(opaque(result));
            result.fA = color.fA;
        }
    }
    if (!sameColor(result, color) || std::abs(result.fA - color.fA) > 0.002f) {
        draw.shown = mlxDarkOver(result, place.shown);
        draw.filmShown = result;
        result.fA = std::min(1.f, result.fA / std::max(outside, 0.01f));
        setColor(draw.record, result);
    }
}

void Pass::resolveInk(Draw& draw, const MlxDarkPlace& place)
{
    float outside = groupAlpha(draw.group);
    SkColor4f color = draw.color;
    color.fA *= outside;
    draw.author = mlxDarkOver(color, place.author);
    draw.shown = mlxDarkOver(color, place.shown);
    draw.film = color.fA < 0.998f && draw.fade == none && !draw.blends;
    draw.filmAuthor = draw.filmShown = color;
    if (isKept(draw))
        return;
    bool large = draw.kind == Kind::Sign || draw.height >= 24 || (draw.bold && draw.height >= 18.66f);
    auto role = large ? MlxDarkRole::LargeText : MlxDarkRole::Text;
    if (sameColor(place.author, place.shown)) {
        // As the author has it; but the dark text he forgot on a ground that
        // is dark only since his page follows the desktop is made readable.
        // (Of the ground's own colour: it is not to be read.)
        if (draw.kind != Kind::Ink || draw.fade != none || place.picture || draw.color.fA < 0.5f)
            return;
        MlxDarkTone ground = m_palette.tone(place.shown);
        float contrast = m_palette.tone(mlxDarkOver(draw.color, place.shown)).contrast(ground);
        if (ground.l > 0.4f || contrast >= 1.6f || contrast <= 1.05f)
            return;
        draw.shown = mlxDarkReadable(draw.color, place.shown, 7);
        setColor(draw.record, draw.shown);
        return;
    }
    if (draw.fade != none) {
        resolveFade(draw, place, role);
        return;
    }
    // Huge and hardly seen, a word or a shape behind the page's own: as faint
    // as it was, no more.
    bool huge = draw.kind == Kind::Sign ? std::min(draw.width, draw.height) >= 64 : draw.height >= 40;
    if (huge && m_palette.tone(draw.author).contrast(m_palette.tone(place.author)) < 1.5f)
        role = MlxDarkRole::Line;
    auto result = m_palette.color(color, role, place.author, place.shown);
    if (!sameColor(result, color) || std::abs(result.fA - color.fA) > 0.002f) {
        draw.shown = mlxDarkOver(result, place.shown);
        draw.filmShown = result;
        result.fA = std::min(1.f, result.fA / std::max(outside, 0.01f));
        setColor(draw.record, result);
    }
}

void Pass::resolveLine(int index, const MlxDarkPlace& place)
{
    auto& draw = m_draws[index];
    // A strip of an area that lies beside the piece painted again.
    if (draw.color.fA > 0.998f) {
        if (auto* before = remembered(draw, mlxDarkWord(draw.color)); before && (draw.width <= 4 ? draw.cutLeft || draw.cutRight : draw.cutTop || draw.cutBottom)) {
            draw.author = draw.color;
            draw.shown = SkColor4f::FromColor(before->shown);
            if (!isKept(draw) && !sameColor(draw.author, draw.shown))
                setColor(draw.record, draw.shown);
            return;
        }
    }
    // A line under or through a text is the text's.
    auto word = mlxDarkWord(draw.color);
    for (int step : { -1, 1, -2, 2 }) {
        int other = index + step;
        if (other < 0 || other >= static_cast<int>(m_draws.size()))
            continue;
        auto& text = m_draws[other];
        if (text.kind == Kind::Ink && text.fade == none && text.ground == draw.ground && mlxDarkWord(text.color) == word && text.area.fLeft < draw.area.fRight && draw.area.fLeft < text.area.fRight) {
            draw.height = text.height;
            draw.bold = text.bold;
            resolveInk(draw, place);
            return;
        }
    }
    float outside = groupAlpha(draw.group);
    SkColor4f color = draw.color;
    color.fA *= outside;
    draw.author = mlxDarkOver(color, place.author);
    draw.shown = mlxDarkOver(color, place.shown);
    if (isKept(draw) || sameColor(place.author, place.shown))
        return;
    // (Of its ground's own colour: not to be seen now either.)
    auto result = color.fA >= 0.998f && sameColor(color, place.author) ? place.shown : m_palette.color(color, MlxDarkRole::Line, place.author, place.shown);
    if (!sameColor(result, color) || std::abs(result.fA - color.fA) > 0.002f) {
        draw.shown = mlxDarkOver(result, place.shown);
        result.fA = std::min(1.f, result.fA / std::max(outside, 0.01f));
        setColor(draw.record, result);
    }
}

void Pass::resolveShadow(Draw& draw, const MlxDarkPlace& place)
{
    draw.author = place.author;
    draw.shown = place.shown;
    if (isKept(draw) || m_where.seen != MlxDarkRecording::Seen::AsItIs)
        return;
    if (sameColor(place.author, place.shown)) {
        // What it lies on stayed: it follows its box.
        int& box = m_afterShadows;
        if (int index = static_cast<int>(&draw - m_draws.data()); box <= index)
            box = index + 1;
        while (box < static_cast<int>(m_draws.size()) && m_draws[box].kind == Kind::Shadow)
            ++box;
        if (draw.hole.isEmpty() || box >= static_cast<int>(m_draws.size()) || m_draws[box].shadow == none || !around(draw.hole, m_draws[box].area, 3 / m_css))
            return;
        resolve(box);
        if (sameColor(m_draws[box].author, m_draws[box].shown))
            return;
    }
    const SkImageFilter* filter = nullptr;
    setPaint(draw.record, [&](SkPaint& paint) { filter = paint.getImageFilter(); });
    SkColor word = mlxDarkWord(draw.color);
    bool blurs = true;
    if (filter && !shadowColor(filter, word, blurs))
        return;
    auto color = SkColor4f::FromColor(word);
    MlxDarkTone tone = m_palette.tone(color);
    SkColor4f result = color;
    if (!blurs) {
        // A line around a box, painted as a shadow.
        result = m_palette.color(color, MlxDarkRole::Line, place.author, place.shown);
    } else if (tone.l > m_palette.tone(place.shown).l + 0.03f && isNeutral(tone)) {
        // A light one under dark ink on a light ground is a dark one under
        // light ink on a dark ground, and the grey one of a box is darker
        // than what it falls on: never a glow.
        result = { 0, 0, 0, color.fA };
    }
    if (sameColor(result, color) && std::abs(result.fA - color.fA) < 0.002f)
        return;
    ++m_changed;
    setPaint(draw.record, [&](SkPaint& paint) {
        if (!filter) {
            paint.setColor4f(result);
            return;
        }
        if (auto changed = shadowInColor(*filter, result)) {
            paint.setImageFilter(std::move(changed));
            return;
        }
        // (Over what it gives, the alpha relative to that. A blend, as the
        // shadow's own: a matrix is computed in floats, over the whole of
        // the shadow's layer.)
        auto over = result;
        over.fA = std::min(1.f, result.fA / std::max(color.fA, 0.01f));
        paint.setImageFilter(SkImageFilters::ColorFilter(SkColorFilters::Blend(over, nullptr, SkBlendMode::kSrcIn), paint.refImageFilter()));
    });
}

void Pass::resolvePicture(Draw& draw, const MlxDarkPlace& place)
{
    draw.author = place.author;
    draw.shown = place.shown;
    draw.picture = true;
    if (!m_where.pictures || isKept(draw)) {
        // Unknown: a photo. What lies on it is the author's.
        draw.author = draw.shown = SkColors::kGray;
        return;
    }
    MlxDarkImagePlace at;
    at.authorGround = place.author;
    at.ground = place.shown;
    at.shown = SkSize::Make(draw.width / m_css, draw.height / m_css);
    at.tiled = draw.kind == Kind::Pattern;
    if (draw.note != none) {
        at.kind = m_notes[draw.note].kind;
        at.id = m_notes[draw.note].id;
    }
    auto* darkening = darkeningGroup(draw.group);
    at.multiplied = darkening && !sameColor(place.author, place.shown);
    MlxDarkImageVerdict verdict;
    struct Changer {
        Pass& pass;
        Draw& draw;
        MlxDarkImagePlace& at;
        MlxDarkImageVerdict& verdict;
        void set(const SkImage* image, const SkRect& source, sk_sp<const SkImage>& slot, SkRecords::Optional<SkPaint>& paint)
        {
            auto mode = paint ? paint->asBlendMode().value_or(SkBlendMode::kSrcOver) : SkBlendMode::kSrcOver;
            bool own = mode == SkBlendMode::kMultiply || mode == SkBlendMode::kDarken;
            if (own)
                at.multiplied = !sameColor(at.authorGround, at.ground);
            verdict = pass.m_where.pictures->image(*image, source, at);
            if (verdict.image) {
                slot = verdict.image;
                ++pass.m_changed;
            }
            if (paint && own && at.multiplied)
                paint->setBlendMode(SkBlendMode::kSrcOver);
            if (paint && verdict.alpha < 1) {
                paint->setAlphaf(paint->getAlphaf() * verdict.alpha);
                ++pass.m_changed;
            }
        }
        void setShader(SkPaint& paint)
        {
            auto mode = paint.asBlendMode().value_or(SkBlendMode::kSrcOver);
            bool own = mode == SkBlendMode::kMultiply || mode == SkBlendMode::kDarken;
            if (own)
                at.multiplied = !sameColor(at.authorGround, at.ground);
            sk_sp<SkShader> made;
            verdict = pass.m_where.pictures->shader(*paint.getShader(), at, made);
            if (made) {
                paint.setShader(std::move(made));
                ++pass.m_changed;
            }
            if (own && at.multiplied)
                paint.setBlendMode(SkBlendMode::kSrcOver);
            if (verdict.alpha < 1)
                paint.setAlphaf(paint.getAlphaf() * verdict.alpha);
        }
        void operator()(SkRecords::DrawImage* op) { set(op->image.get(), SkRect::MakeWH(op->image->width(), op->image->height()), op->image, op->paint); }
        void operator()(SkRecords::DrawImageRect* op) { set(op->image.get(), op->src, op->image, op->paint); }
        void operator()(SkRecords::DrawImageLattice* op) { set(op->image.get(), SkRect::Make(op->src), op->image, op->paint); }
        template<typename T> void operator()(T* op)
        {
            if constexpr ((T::kTags & SkRecords::kHasPaint_Tag) && requires { op->paint.getShader(); }) {
                if (op->paint.getShader())
                    setShader(op->paint);
            }
        }
    };
    Changer changer { *this, draw, at, verdict };
    m_record.mutate(draw.record, changer);
    if (verdict.kind == MlxDarkImageVerdict::Kind::Flat && !sameColor(place.author, place.shown)) {
        // One colour all over: an area of it.
        if (verdict.color.fA >= 0.998f && paintFlat(draw.record)) {
            float alpha = draw.color.fA;
            draw.color = lens(verdict.authorColor);
            draw.color.fA = alpha;
            draw.kind = Kind::Area;
            draw.frame = none;
            setColor(draw.record, draw.color);
            resolveArea(draw, place);
            return;
        }
        draw.color = verdict.authorColor;
        auto word = m_changed;
        auto role = draw.width >= 200 && draw.height >= 120 ? MlxDarkRole::Section : MlxDarkRole::Object;
        auto color = m_palette.color(verdict.authorColor, role, place.author, place.shown);
        verdict.color = color;
        if (word == m_changed && !sameColor(color, verdict.authorColor)) {
            const float matrix[20] = { 0, 0, 0, 0, color.fR, 0, 0, 0, 0, color.fG, 0, 0, 0, 0, color.fB, 0, 0, 0, 1, 0 };
            ++m_changed;
            setPaint(draw.record, [&](SkPaint& paint) { paint.setColorFilter(SkColorFilters::Matrix(matrix)); });
        }
        draw.picture = false;
    }
    settle(draw, verdict, place);
}

// What a picture leaves as a ground.
void Pass::settle(Draw& draw, const MlxDarkImageVerdict& verdict, const MlxDarkPlace& place)
{
    auto author = verdict.authorColor;
    auto shown = verdict.color;
    float alpha = draw.kind == Kind::Drawing ? 1 : draw.color.fA * groupAlpha(draw.group);
    if (verdict.kind != MlxDarkImageVerdict::Kind::Flat) {
        author.fA *= alpha;
        shown.fA *= alpha;
    }
    if (draw.frame != none) {
        auto& frame = m_frames[draw.frame];
        frame.verdict = verdict;
        frame.beneath = place;
        frame.alpha = alpha;
    }
    draw.author = mlxDarkOver(author, place.author);
    draw.shown = mlxDarkOver(shown, place.shown);
    draw.picture = place.picture;
    draw.open = author.fA < 0.9f;
    if (verdict.kind == MlxDarkImageVerdict::Kind::Leave || verdict.kind == MlxDarkImageVerdict::Kind::Calm) {
        // Mostly there: a photo, and what lies on it stays.
        if (author.fA >= 0.5f) {
            draw.author = draw.shown;
            draw.picture = true;
        }
    }
}

// A vector image as a whole; its shapes then follow its verdict.
void Pass::resolveDrawing(Draw& draw, const MlxDarkPlace& place)
{
    draw.author = place.author;
    draw.shown = place.shown;
    draw.picture = place.picture;
    if (!m_where.pictures || isKept(draw))
        return;
    MlxDarkImagePlace at;
    at.authorGround = place.author;
    at.ground = place.shown;
    at.shown = SkSize::Make(draw.width / m_css, draw.height / m_css);
    at.multiplied = darkeningGroup(draw.group) && !sameColor(place.author, place.shown);
    auto& note = m_notes[draw.note];
    at.kind = note.kind;
    at.id = note.id;
    note.verdict = m_where.pictures->vector ? m_where.pictures->vector(note.id, at) : nullptr;
    if (note.verdict)
        settle(draw, *note.verdict, place);
}

// A shape of a vector image.
void Pass::resolveInDrawing(Draw& draw)
{
    auto& note = m_notes[draw.note];
    auto& verdict = *note.verdict;
    auto whole = note.draw != none ? m_draws[note.draw].area : SkRect::MakeEmpty();
    if (draw.fade != none) {
        auto& fade = m_fades[draw.fade];
        bool changed = false;
        for (auto& stop : fade.author) {
            auto color = verdict.changed(opaque(stop), draw.area, whole);
            color.fA = stop.fA;
            changed |= !sameColor(color, stop);
            fade.shown.push_back(color);
        }
        if (changed)
            setStops(draw);
        return;
    }
    if (draw.kind == Kind::Picture || draw.kind == Kind::Pattern) {
        if (auto filter = verdict.filter()) {
            ++m_changed;
            setPaint(draw.record, [&](SkPaint& paint) { paint.setColorFilter(filter); });
        }
        return;
    }
    if (draw.kind == Kind::Shadow)
        return;
    auto color = verdict.changed(draw.color, draw.area, whole);
    if (!sameColor(color, draw.color))
        setColor(draw.record, color);
}

void Pass::resolve(int index)
{
    auto& draw = m_draws[index];
    if (draw.resolved)
        return;
    draw.resolved = true;
    bool inside = draw.note != none && m_notes[draw.note].kind == MlxDarkNote::VectorImage;
    if (inside) {
        auto& note = m_notes[draw.note];
        if (note.draw != none)
            resolve(note.draw);
        if (note.verdict) {
            resolveInDrawing(draw);
            return;
        }
    }
    auto place = draw.on = placeOf(draw);
    draw.placed = true;
    if (draw.rimOf != none) {
        // A line of the box within, not of what lies around both.
        auto [x, y] = m_draws[draw.rimOf].middle;
        auto within = placeAt(draw.rimOf, x, y);
        if (!within.picture && !sameColor(within.author, within.shown)) {
            place = within;
            draw.kind = Kind::Line;
        }
    }
    if (auto* group = darkeningGroup(draw.group); group && !keptGroup(draw.group)) {
        // Ink on paper by multiplying; on a dark ground by its opposite,
        // screen, with turned colours. A picture comes without its paper
        // (MlxDarkImagePlace's multiplied): laid over.
        if (!group->turned) {
            group->turned = !sameColor(place.author, place.shown);
            if (*group->turned && !isKept(draw)) {
                auto mode = group->pictures ? SkBlendMode::kSrcOver : group->mode == SkBlendMode::kDarken ? SkBlendMode::kLighten : SkBlendMode::kScreen;
                if (group->record == none)
                    m_outcome.groundTurned = true;
                else {
                    ++m_changed;
                    setPaint(group->record, [&](SkPaint& paint) { paint.setBlendMode(mode); });
                }
            }
        }
    }
    switch (draw.kind) {
    case Kind::Area:
        resolveArea(draw, place);
        break;
    case Kind::Ink:
        resolveInk(draw, place);
        break;
    case Kind::Sign: {
        // A large shape is an area, one that bears something lighter a box;
        // what stands out is ink.
        MlxDarkTone tone = m_palette.tone(draw.color);
        // (But a drawing's shape, empty, and no wave from edge to edge.)
        bool bears = draw.texts || draw.others || draw.lines;
        bool wide = draw.width >= 480 && draw.height >= 24;
        if (draw.shaped && !bears && draw.height >= 120 && draw.area.width() < 0.95f * m_bounds.width())
            wide = false;
        bool pale = tone.contrast(m_palette.tone(place.author)) < 1.5f;
        // (On what is dark already a control with something in it: a box.)
        bool control = bears && !draw.shaped && tone.l > 0.8f && draw.width >= 64 && draw.height >= 20 && sameColor(place.author, place.shown);
        if (wide || pale || control || (bears && tone.l < 0.5f && draw.width >= 16 && draw.height >= 16))
            resolveArea(draw, place);
        else
            resolveInk(draw, place);
        break;
    }
    case Kind::Line:
        resolveLine(index, place);
        break;
    case Kind::Shadow:
        resolveShadow(draw, place);
        break;
    case Kind::Picture:
    case Kind::Pattern:
        resolvePicture(draw, place);
        break;
    case Kind::Drawing:
        resolveDrawing(draw, place);
        break;
    }
}

// The areas of this recording, for the next.
void Pass::remember()
{
    if (!m_where.ground)
        return;
    std::vector<MlxDarkGround::Area> areas;
    for (auto& shape : m_shapes) {
        auto& draw = m_draws[shape.draw];
        if (!draw.resolved)
            continue;
        auto place = draw.placed ? draw.on : placeOf(draw);
        MlxDarkGround::Area area { inLayer(draw.area), mlxDarkWord(draw.author), mlxDarkWord(draw.shown), mlxDarkWord(place.author), mlxDarkWord(place.shown), draw.picture, draw.kept, draw.veil != none };
        area.cut = (draw.cutLeft << MlxDarkLeft | draw.cutTop << MlxDarkTop | draw.cutRight << MlxDarkRight | draw.cutBottom << MlxDarkBottom) & ~draw.ended;
        if (draw.hole.isEmpty()) {
            areas.push_back(area);
            continue;
        }
        auto whole = area.rect;
        auto hole = inLayer(draw.hole);
        area.cut = 15;
        for (auto& side : { SkRect::MakeLTRB(whole.fLeft, whole.fTop, whole.fRight, hole.fTop), SkRect::MakeLTRB(whole.fLeft, hole.fBottom, whole.fRight, whole.fBottom), SkRect::MakeLTRB(whole.fLeft, hole.fTop, hole.fLeft, hole.fBottom), SkRect::MakeLTRB(hole.fRight, hole.fTop, whole.fRight, hole.fBottom) }) {
            if (side.width() < 1 || side.height() < 1)
                continue;
            area.rect = side;
            areas.push_back(area);
        }
    }
    m_where.ground->replace(region(), std::move(areas));
    m_where.ground->setForeign(region(), std::move(m_foreign));
    // (What is beyond this piece may have been painted as no choice.)
    for (auto& sheaf : m_sheaves)
        m_where.ground->choose(sheaf);
}

MlxDarkOutcome Pass::run()
{
    for (m_index = 0; m_index < m_record.count(); ++m_index)
        m_record.mutate(m_index, *this);
    auto& outcome = m_outcome;
    for (auto& draw : m_draws)
        outcome.pictures |= draw.kind == Kind::Picture || draw.kind == Kind::Pattern || draw.kind == Kind::Drawing;
    outcome.draws = static_cast<unsigned>(m_draws.size());
    if (m_where.seen != MlxDarkRecording::Seen::AsItIs && (m_where.seen != MlxDarkRecording::Seen::Inverted || outcome.pictures)) {
        // As recorded: only what it lies on is of interest, under its middle.
        if (!m_draws.empty()) {
            Draw all;
            all.kind = Kind::Picture;
            all.area = m_bounds;
            all.middle = { m_bounds.centerX(), m_bounds.centerY() };
            auto place = placeOf(all);
            outcome.groundTurned = !sameColor(place.author, place.shown);
            outcome.invert = outcome.groundTurned && m_where.seen != MlxDarkRecording::Seen::White;
        }
        if (m_where.ground)
            m_where.ground->setForeign(region(), std::move(m_foreign));
        return outcome;
    }
    findChoices();
    for (size_t i = 0; i < m_draws.size(); ++i)
        resolve(static_cast<int>(i));
    remember();
    outcome.changed = m_changed;
    // The share of the recording that was light and is dark, by its cells.
    unsigned turned = 0;
    for (int head : m_heads) {
        int draw = head == none ? none : m_shapes[m_nodes[head].shape].draw;
        if (draw != none && m_palette.tone(m_draws[draw].author).l > 0.6f && m_palette.tone(m_draws[draw].shown).l < 0.5f)
            ++turned;
    }
    outcome.turned = static_cast<float>(turned) / m_heads.size();
    return outcome;
}

} // namespace

SkColor4f mlxDarkFill(const MlxDarkFilled& layer, const MlxDarkPlace& place, MlxDarkPalette& palette)
{
    AreaFacts facts { layer.color, mlxDarkOver(layer.color, place.author), layer.size.width(), layer.size.height(), layer.whole };
    facts.opacity = layer.opacity;
    facts.masked = layer.masked;
    facts.alone = layer.alone;
    auto role = roleOf(facts, place, palette);
    return role ? palette.color(layer.color, *role, place.author, place.shown) : layer.color;
}

MlxDarkOutcome mlxDarkenRecord(SkRecord& record, const MlxDarkRecording& where, MlxDarkPalette& palette)
{
    return Pass(record, where, palette).run();
}

MlxDarkOutcome mlxDarkenRecording(SkPictureRecorder& recorder, const MlxDarkRecording& where, MlxDarkPalette& palette)
{
    auto* record = SkPictureRecorderReplayTester::record(recorder);
    return record ? mlxDarkenRecord(*record, where, palette) : MlxDarkOutcome { };
}

} // namespace WebCore

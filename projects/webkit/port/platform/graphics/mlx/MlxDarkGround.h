// Painting a page dark (PORT.md, "Forced dark mode"): the pass over a
// recording that gives every draw its colour.
//
// WebCore paints the page into an SkRecord as it paints any other. Before
// the record becomes an SkPicture, one pass goes over it. It follows the
// matrix, the clip and the layers, and finds for every draw the ground: the
// topmost area painted before it at that place (or, where the layer is
// transparent, what lies there in the layers beneath), as the author has it
// and as it is painted now. It also sees what comes on top of an area. So it
// knows what a draw is for, asks MlxDarkColors.h for its colour, and changes
// the paint where it stands in the record. Nothing else of the page knows.
//
// - What lies on a ground that did not change does not change: the white
//   text of a dark header, the veil over a photo and the black headline on
//   it, the white button on a blue field.
// - A large light area turns dark wherever it lies; a small one on a dark
//   ground is a button and stays.
// - A row of small empty boxes of quite different colours is a choice of
//   colours: they are shown true.
// - Pictures are MlxDarkImages.h's.
//
// Part of a layer is painted again all the time (a link under the pointer):
// the piece must fit what is around it. So a layer remembers its areas
// (MlxDarkGround), and an area cut by the piece's edge takes the colour that
// lies next to it.
#pragma once

#include "MlxDarkColors.h"

#include <functional>
#include <memory>
#include <skia/core/SkColor.h>
#include <skia/core/SkPoint.h>
#include <skia/core/SkRect.h>
#include <skia/core/SkRefCnt.h>
#include <skia/core/SkSize.h>
#include <stdint.h>
#include <utility>
#include <vector>

class SkCanvas;
class SkImage;
class SkPictureRecorder;
class SkRecord;
class SkShader;

namespace WebCore {

struct MlxDarkImagePlace;
struct MlxDarkImageVerdict;

// Notes that whoever paints leaves in a recording (as annotations: nothing
// is drawn), for the pass, which takes them out: what the draws between
// begin and end are. (Taken: a picture taken of the page as it is painted
// now, a view transition's: it is dark already, and nobody's ground.)
enum class MlxDarkNote : uint8_t { None, VectorImage, Bitmap, Canvas, Video, Taken };
void mlxDarkNoteBegin(SkCanvas&, const SkRect& bounds, MlxDarkNote, uint64_t id);
void mlxDarkNoteEnd(SkCanvas&);

// What lies at a place (opaque colours; a picture's are its mean).
struct MlxDarkPlace {
    SkColor4f author { SkColors::kWhite };
    SkColor4f shown { SkColors::kWhite };
    bool picture { false };
};

// What a light veil lies on (a dialog's, over a page with a dark banner in
// its middle), of the PLACES at points spread over it: it fades into the
// page's ground, so where a third of them was darkened, the place that most
// of those are; the most of all otherwise.
size_t mlxDarkBeneathVeil(const MlxDarkPlace* places, size_t count);

enum MlxDarkSide : uint8_t { MlxDarkLeft, MlxDarkTop, MlxDarkRight, MlxDarkBottom };

// The areas a layer's recordings painted, in the layer's own coordinates
// (CSS pixels), the later on top: what lies where, and what became of it.
class MlxDarkGround {
public:
    struct Area {
        SkRect rect;
        // The colours as seen (words, opaque), and of what lay beneath.
        SkColor author;
        SkColor shown;
        SkColor beneathAuthor;
        SkColor beneathShown;
        bool picture;
        // One of a choice of colours, shown true.
        bool choice;
        // A light one that others shine through.
        bool veil { false };
        // Sides (of 1 << MlxDarkSide) where only the piece ended.
        uint8_t cut { 0 };
    };

    const Area* at(float x, float y) const;
    // The area of a translucent COLOR there, also with others on it.
    const Area* veil(float x, float y, const SkColor4f& color) const;
    // REGION was painted again: AREAS lie there now.
    void replace(const SkRect& region, std::vector<Area>&&);
    bool isEmpty() const { return m_areas.empty(); }
    void clear();

    // The places where a draw of this layer lay on another layer, and what
    // it found: when that changes, the layer is to be painted again.
    struct Foreign {
        SkPoint point;
        SkColor author;
        SkColor shown;
    };
    const std::vector<Foreign>& foreign() const { return m_foreign; }
    void setForeign(const SkRect& region, std::vector<Foreign>&&);
    void forgetForeign() { m_foreign.clear(); }

    // RECT was found to be a choice of colours, a stack of sheets: those of
    // this layer are shown true from now on, and RECT is to be painted again
    // for it if one is not.
    void choose(const SkRect& rect);
    std::vector<Area> chosen() const;
    // What is to be painted again (empty: nothing); told once.
    SkRect takeAgain() { return std::exchange(m_again, SkRect::MakeEmpty()); }

private:
    std::vector<Area> m_areas;
    std::vector<Foreign> m_foreign;
    SkRect m_again { SkRect::MakeEmpty() };
};

// MlxDarkImages.h's functions, or none (pictures then stay).
struct MlxDarkPictures {
    MlxDarkImageVerdict (*image)(const SkImage&, const SkRect& source, const MlxDarkImagePlace&);
    MlxDarkImageVerdict (*shader)(const SkShader&, const MlxDarkImagePlace&, sk_sp<SkShader>& result);
    std::shared_ptr<const MlxDarkImageVerdict> (*vector)(uint64_t id, const MlxDarkImagePlace&);
};

// The recording and where it belongs.
struct MlxDarkRecording {
    // Its rectangle and the whole layer's, in the layer's own pixels, and
    // how many of those make a CSS pixel.
    SkRect rect { SkRect::MakeEmpty() };
    SkRect layer { SkRect::MakeEmpty() };
    float scale { 1 };
    // What the layer remembers (null: nothing).
    MlxDarkGround* ground { nullptr };
    // What lies at a point (of the layer, CSS pixels) in the layers beneath;
    // false when nothing is known: then it is the page's white.
    std::function<bool(SkPoint, MlxDarkPlace&)> beneath;
    // The area seen there, also beside the layer, its rectangle in the
    // layer's coordinates; and to tell those layers of a choice of colours
    // that they and this one make (MlxDarkGround::choose).
    std::function<bool(SkPoint, MlxDarkGround::Area&)> sheet;
    std::function<void(const SkRect&)> choose;
    // Parts of the layer (CSS pixels) that the author wants as they are
    // (color-scheme: only light).
    std::vector<SkRect> kept;
    // How the whole layer lies on those beneath (mix-blend-mode on a layer
    // that is composited): over them; or by a mode that reads right with the
    // author's colours; or by one that only darkens (multiply, darken):
    // where the ground turned, the caller lays the layer on it by the
    // outcome's `lighten` or `over`.
    enum class Laid : uint8_t { Over, Kept, Darkening } laid { Laid::Over };
    // What a filter on the whole layer makes of lightness (filter: invert,
    // brightness(0)): the layer's colours are chosen as they are seen
    // through it. One that leaves a black or a white shape of everything,
    // and an inverted picture, stay as recorded: where the outcome says
    // that the ground turned, the caller inverts what the filter shows.
    enum class Seen : uint8_t { AsItIs, Inverted, Black, White } seen { Seen::AsItIs };
    // The whole layer's own, as the author has it (only a veil asks).
    float opacity { 1 };
    const MlxDarkPictures* pictures { nullptr };
};

struct MlxDarkOutcome {
    unsigned draws { 0 };
    unsigned changed { 0 };
    // Of the recording's rectangle: the part whose ground was light and is
    // dark now (0 to 1).
    float turned { 0 };
    // For the whole layer (`laid`, `seen`): what it lies on turned dark; it
    // holds pictures; and what the filter shows is to be inverted.
    bool groundTurned { false };
    bool pictures { false };
    bool invert { false };
};

// Gives every draw of RECORD its colour.
MlxDarkOutcome mlxDarkenRecord(SkRecord&, const MlxDarkRecording&, MlxDarkPalette&);
// The same for what RECORDER has recorded, before it is finished.
MlxDarkOutcome mlxDarkenRecording(SkPictureRecorder&, const MlxDarkRecording&, MlxDarkPalette&);

// An area of one colour that is no draw of a recording: a layer of one
// colour, which the compositor fills.
struct MlxDarkFilled {
    SkColor4f color;
    // In CSS pixels, and how wide what it lies in is.
    SkSize size;
    float whole;
    // The layer's opacity as it is seen; whether a mask cuts it to a shape;
    // whether nothing lies on it.
    float opacity { 1 };
    bool masked { false };
    bool alone { false };
};

// What it becomes over PLACE.
SkColor4f mlxDarkFill(const MlxDarkFilled&, const MlxDarkPlace&, MlxDarkPalette&);

} // namespace WebCore

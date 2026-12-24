// A host's frames composed on the graphics card without a graphics ring
// (PORT.md, "Compositing on the card without a graphics ring"): the second
// choice of MlxLayerTreeHost, after ANGLE on a Vulkan device with graphics
// and before the processor. SkiaCompositingLayer paints the layers as for
// the processor, onto a canvas that draws nothing: it writes down what the
// card can do (tiles, colours, clips, opacity, scales and rotations) for
// libmlxwebport's painter (port/MlxWebCard.h, compute kernels), and beside
// it a picture of all of it. A frame with a call the card does not know is
// painted by the processor, from that picture, whole; so is one that the
// card fails at. The reasons are counted, and said.
//
// The process has one card, taken by one host's compositor at a time (the
// tab that shows). It is opened by the first frame, on the compositor's
// thread, and turned off for good, with one line, by an error of the
// device's or by a picture that is not the processor's: the first frames
// of each size and with each kind of drawing are painted by both.
#pragma once

#include "IntSize.h"
#include <memory>
#include <optional>
#include <span>
#include <wtf/Function.h>
#include <wtf/Noncopyable.h>
#include <wtf/StdLibExtras.h>
#include <wtf/TZoneMallocInlines.h>
#include <wtf/text/WTFString.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkRegion.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

class SkCanvas;
class SkPicture;

namespace WebCore {

class MlxCardRecorder;

// A frame's pixels, N32 and transparent at first, in whole pages that are
// theirs alone: the card writes into them itself, and lets go of them
// before they are given back.
class MlxFramePixels {
    WTF_MAKE_NONCOPYABLE(MlxFramePixels);
public:
    MlxFramePixels() = default;
    explicit MlxFramePixels(size_t count);
    MlxFramePixels(MlxFramePixels&& other)
        : m_pixels(std::exchange(other.m_pixels, nullptr))
        , m_count(std::exchange(other.m_count, 0))
    {
    }
    MlxFramePixels& operator=(MlxFramePixels&& other)
    {
        std::swap(m_pixels, other.m_pixels);
        std::swap(m_count, other.m_count);
        return *this;
    }
    ~MlxFramePixels();

    std::span<const uint32_t> span() const { return unsafeMakeSpan(m_pixels, m_count); }
    std::span<uint32_t> mutableSpan() { return unsafeMakeSpan(m_pixels, m_count); }

private:
    uint32_t* m_pixels { nullptr };
    size_t m_count { 0 };
};

class MlxCardCompositor {
    WTF_MAKE_NONCOPYABLE(MlxCardCompositor);
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxCardCompositor);
public:
    // Null when MLX_COMPOSITING names another compositor. (SAYS: the line
    // that tells where frames are composed is printed though nobody asked:
    // the browser's.)
    static std::unique_ptr<MlxCardCompositor> create(bool says);
    ~MlxCardCompositor();

    // Whether the card composes: opened at the first call; false for good
    // once it is off.
    bool ready();

    // The canvas a frame of SIZE is painted on, one frame at a time.
    SkCanvas& begin(const IntSize&);

    // What was painted made a frame in TARGET, which has the size's pixels
    // (written by the card itself when they are MlxFramePixels: PAGES);
    // LAST, the frame before, what the card may lack of it (null when there
    // is none: the frame was painted whole). WILLPAINT is told of the
    // region that is painted into TARGET before it is (null: all of it),
    // and not when nothing was painted; PLAY paints the picture into it by
    // the processor.
    void finish(uint32_t* target, bool pages, const uint32_t* last, NOESCAPE const Function<void(const SkRegion*)>& willPaint, NOESCAPE const Function<void(const SkPicture&)>& play);

    // Whether the last frame was the card's.
    bool composed() const { return m_composed; }

    // The bytes of the card's memory that pictures are in, every host's.
    static size_t held();

private:
    explicit MlxCardCompositor(bool says);
    void forget();
    enum class Outcome : uint8_t { Composed, Refused, Unknown };
    Outcome compose(const uint32_t* last);
    bool readInto(uint32_t* pixels, const SkRegion&);
    bool writeInto(uint32_t* pixels, const SkRegion&);

    bool m_says;
    bool m_composed { false };
    IntSize m_size;
    // The card's picture of the frame, and where it is not the last one's;
    // and that of the last frame's pixels which this one gave it.
    uint64_t m_key { 0 };
    SkRegion m_lacks;
    uint64_t m_last { 0 };
    std::unique_ptr<MlxCardRecorder> m_recorder;
    // Frames held against the processor's: of this size, and the kinds of
    // drawing that were among them.
    unsigned m_checked { 0 };
    unsigned m_kindsChecked { 0 };
};

// The raster image AFTER is BEFORE but for the rows from TOP to BOTTOM (a
// tile that was painted in part): the card, which may have BEFORE, takes
// only those.
void mlxCardImageFollows(uint32_t before, uint32_t after, int top, int bottom);

} // namespace WebCore

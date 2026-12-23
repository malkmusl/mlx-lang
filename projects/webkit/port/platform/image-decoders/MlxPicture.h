// The pixels of the pictures the Mlx port's decoders give (PORT.md,
// "Images"): decoded when somebody first needs them, on the thread that
// does, once, and kept as long as an image of them is.
//
// WebCore asks its decoder for an image while it paints, on the main
// thread, unless it has chosen to have the picture decoded on a thread
// beside it. The image it gets here has no pixels yet: the main thread
// only records what is painted (SkiaPaintingEngineMlx.cpp), and the
// painting thread whose tile first shows the picture decodes it. The frame
// waits for it, so nothing flashes, and the page does not. What asks for
// pixels at once (a canvas, WebGL, a single pixel's colour) has them
// decoded there and then.
//
// A large picture drawn at half its size or less is decoded at 1/2, 1/4 or
// 1/8 of it: where WebCore says beforehand how large it is drawn
// (MlxImageDecoder.cpp), and where it does not, when it is drawn
// (MlxPictureCanvas.h).
#pragma once

#include "FloatSize.h"
#include "IntSize.h"
#include "PlatformImage.h"
#include "SharedBuffer.h"
#include <wtf/Function.h>
#include <wtf/Lock.h>
#include <wtf/Seconds.h>
#include <wtf/ThreadSafeRefCounted.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkBitmap.h>
#include <skia/core/SkImage.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

// One frame at one size.
class MlxPicture : public ThreadSafeRefCounted<MlxPicture> {
public:
    virtual ~MlxPicture() = default;

    // An image of the pixels, which are made when it is first drawn.
    sk_sp<SkImage> image();

    // The pixels (none without memory for them).
    SkBitmap bitmap();

    // Makes the pixels, for WebCore's decoding threads, one for each
    // picture: only so many decode at a time, so that a page full of
    // pictures leaves processors for the page, and those asked for last
    // first.
    void decodeInTurn();

    // Whether IMAGE was made of a file still coming.
    static bool isPartial(const SkImage&);

    // Whether there are images now that `reduced` has smaller ones of, and
    // IMAGE at 1 / 2^SHIFT of its size, when it is one of them.
    static bool someCanBeReduced();
    static sk_sp<SkImage> reduced(const SkImage&, unsigned shift);

    // The largest SHIFT (0 to 3) that leaves a picture of SIZE no smaller
    // than it is DRAWN: 0 for one that is not large, as what it costs is
    // not worth other pixels.
    static unsigned shiftForDrawing(const IntSize&, const FloatSize& drawn);

    // Whether it is large and whole, and then the picture at 1 / 2^SHIFT of
    // its size, decoded for itself.
    virtual bool canBeReduced() const { return false; }
    virtual RefPtr<MlxPicture> reduced(unsigned) { return nullptr; }

    IntSize size() const { return m_size; }

protected:
    // OPAQUE: nothing in it is see-through, as is known beforehand.
    MlxPicture(const IntSize&, bool opaque, bool partial);

    // Writes the picture's words into the rows of STRIDE bytes at PIXELS;
    // how many rows are there.
    virtual size_t decode(void* pixels, size_t stride) = 0;

private:
    const IntSize m_size;
    Lock m_lock;
    SkImageInfo m_info WTF_GUARDED_BY_LOCK(m_lock);
    SkBitmap m_bitmap WTF_GUARDED_BY_LOCK(m_lock);
    const bool m_partial;
};

// A file's picture, at 1 / 2^SHIFT of its size (the lengths rounded up).
class MlxFilePicture final : public MlxPicture {
public:
    static Ref<MlxFilePicture> create(uint32_t format, Ref<const SharedBuffer>&&, const IntSize&, unsigned shift, bool opaque, bool partial);

    unsigned shift() const { return m_shift; }
    // (One that was made smaller already is not made smaller again: that
    // would take a second decoding for little.)
    bool canBeReduced() const final { return !m_shift && shiftForDrawing(m_size, { 1, 1 }); }
    RefPtr<MlxPicture> reduced(unsigned) final;

private:
    MlxFilePicture(uint32_t format, Ref<const SharedBuffer>&&, const IntSize&, unsigned shift, bool opaque, bool partial);
    size_t decode(void* pixels, size_t stride) final;

    const uint32_t m_format;
    const Ref<const SharedBuffer> m_data;
    const IntSize m_size;
    const unsigned m_shift;
    const bool m_isOpaqueFile;
    const bool m_isPartialFile;
};

// An animated WebP. Its frames are decoded one at a time, when they are
// asked for, one after the other as each is made of those before it.
class MlxAnimation final : public ThreadSafeRefCounted<MlxAnimation> {
public:
    static RefPtr<MlxAnimation> open(Ref<const SharedBuffer>&&, const IntSize&);
    ~MlxAnimation();

    size_t frameCount() const { return m_frameCount; }
    // (0: for ever.)
    unsigned loops() const { return m_loops; }
    Seconds duration(size_t index) const;
    const IntSize& size() const { return m_size; }

    bool frame(size_t index, void* pixels, size_t stride);

private:
    MlxAnimation(uintptr_t handle, Ref<const SharedBuffer>&&, const IntSize&);

    const Ref<const SharedBuffer> m_data;
    const IntSize m_size;
    size_t m_frameCount;
    unsigned m_loops;
    Lock m_lock;
    const uintptr_t m_handle;
    // WebCore asks for the second frame ahead before it draws the first:
    // the first is then kept as the decoder passes it, for whoever draws
    // it, or the animation would be played from its start again.
    Vector<uint8_t> m_first WTF_GUARDED_BY_LOCK(m_lock);
    bool m_begun WTF_GUARDED_BY_LOCK(m_lock) { false };
};

// A frame of an animation.
class MlxFramePicture final : public MlxPicture {
public:
    static Ref<MlxFramePicture> create(Ref<MlxAnimation>&& animation, size_t index) { return adoptRef(*new MlxFramePicture(WTF::move(animation), index)); }

private:
    MlxFramePicture(Ref<MlxAnimation>&&, size_t index);
    size_t decode(void* pixels, size_t stride) final;

    const Ref<MlxAnimation> m_animation;
    const size_t m_index;
};

} // namespace WebCore

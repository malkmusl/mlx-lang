// The pixels of the pictures the Mlx port's decoders give (PORT.md,
// "Images"): decoded when somebody first needs them, on the thread that
// does, once, and kept while somebody looks at them.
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
//
// What nobody looked at for a while is given back, and decoded again when
// it is drawn again: a page's tiles hold what it shows, and its pictures
// are drawn only when tiles are painted. Pixels that lie unused go after a
// minute, and after a few seconds, the longest unused first, where all of
// them are more than fits the bound (PORT.md, "Memory"). An animation is
// played in three of its pictures: the one its frames are made in, which
// is kept as long as there is room, as the next frame would else take all
// those before it, and its last two frames.
#pragma once

#include "FloatSize.h"
#include "IntSize.h"
#include "PlatformImage.h"
#include "SharedBuffer.h"
#include <array>
#include <atomic>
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
    virtual ~MlxPicture();

    // An image of the pixels, which are made when it is first drawn.
    sk_sp<SkImage> image();

    // The pixels (none without memory for them).
    SkBitmap bitmap();

    // Makes the pixels, for WebCore's decoding threads, one for each
    // picture: only so many decode at a time, so that a page full of
    // pictures leaves processors for the page, and those asked for last
    // first.
    void decodeInTurn();

    // The pixels of IMAGE, when it is a picture's (none else): they stay
    // as long as what is given here does. (SkImage::peekPixels says where
    // pixels are and not for how long: those of a picture that is asked so
    // are never given back.)
    static SkBitmap pixels(const SkImage&);
    static bool isOne(const SkImage&);

    // Gives back what nobody looked at for some seconds, whatever the
    // bound (the memory runs short: MlxMemory.cpp).
    static void letGoUnused();
    // The bytes of all pixels that may be given back.
    static size_t keptBytes();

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

    // The pixels, as INFO describes them (or opaque, when they turn out to
    // be).
    virtual SkBitmap make(const SkImageInfo&) = 0;

    // Pixels as INFO says that DECODE writes into the rows of STRIDE bytes
    // it is given; it says how many rows are there.
    static SkBitmap decoded(SkImageInfo, NOESCAPE const Function<size_t(void* pixels, size_t stride)>& decode);

private:
    friend class MlxPictureImage;
    friend class MlxAnimation;
    static void giveBack(bool allUnused);
    static void giveBackLater() WTF_REQUIRES_LOCK(s_keptLock);

    const IntSize m_size;
    Lock m_lock;
    SkImageInfo m_info WTF_GUARDED_BY_LOCK(m_lock);
    SkBitmap m_bitmap WTF_GUARDED_BY_LOCK(m_lock);
    const bool m_partial;
    // (Cleared for good by a peek at the pixels.)
    std::atomic<bool> m_again;
    // The round in which the pixels were asked for last.
    std::atomic<unsigned> m_used { 0 };

    // The pictures whose pixels may be given back, and what they take.
    // (Taken after m_lock; the other way round m_lock is only tried.)
    static Lock s_keptLock;
    static size_t s_keptBytes WTF_GUARDED_BY_LOCK(s_keptLock);
    // (Rounds of two seconds, counted while there are any.)
    static std::atomic<unsigned> s_round;
    static bool s_roundsRun WTF_GUARDED_BY_LOCK(s_keptLock);
    bool m_isKept WTF_GUARDED_BY_LOCK(s_keptLock) { false };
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
    SkBitmap make(const SkImageInfo&) final;

    const uint32_t m_format;
    const Ref<const SharedBuffer> m_data;
    const IntSize m_size;
    const unsigned m_shift;
    const bool m_isOpaqueFile;
    const bool m_isPartialFile;
};

// An animated WebP or GIF. Its frames are decoded one at a time, when they
// are asked for, one after the other as each is made of those before it.
class MlxAnimation final : public ThreadSafeRefCounted<MlxAnimation> {
public:
    // The animation of a file, all of which is there: the one that was
    // opened for it before, if there is one. WebCore drops its decoder with
    // the pictures it decoded when it needs memory, and has the file's next
    // decoder go on with the frame it was at; decoded from the first again,
    // that one would take as long as all of those before it.
    // None when the file has no frames, or as a GIF only one.
    static RefPtr<MlxAnimation> of(uint32_t format, Ref<const SharedBuffer>&&, const IntSize&);
    ~MlxAnimation();

    size_t frameCount() const { return m_frameCount; }
    // (0: for ever.)
    unsigned loops() const { return m_loops; }
    Seconds duration(size_t index) const;
    const IntSize& size() const { return m_size; }

    // The memory all animations are played in.
    static size_t playedBytes();

private:
    friend class MlxPicture;
    friend class MlxFramePicture;
    MlxAnimation(uint32_t format, uintptr_t handle, Ref<const SharedBuffer>&&, const IntSize&);

    // The pixels of frame INDEX.
    SkBitmap frame(size_t index, const SkImageInfo&);
    SkBitmap decodedFrame(size_t index, const SkImageInfo&) WTF_REQUIRES_LOCK(m_lock);

    // Frame INDEX was given to PICTURE, whose pixels will be asked for when
    // it is painted; and nobody will ask for them any more, or they are
    // there.
    void promise(const MlxPicture&, size_t index);
    void release(const MlxPicture&);

    // Closes those whose file only they have, and gives back what the
    // others are played in where nobody looks at them: the last frames
    // after a while, and soon where all together is more than fits the
    // bound; the picture they are made in where that is still too much, or
    // the memory runs short (ALL_UNUSED), or after a long while.
    static void giveBack(bool allUnused);
    static bool someAreOpen();
    size_t pictureBytes() const { return static_cast<size_t>(m_size.width()) * m_size.height() * 4; }
    size_t bytes() const { return m_pictures.load() * pictureBytes(); }

    const uint32_t m_format;
    const Ref<const SharedBuffer> m_data;
    const IntSize m_size;
    size_t m_frameCount;
    unsigned m_loops;
    Lock m_lock;
    const uintptr_t m_handle;
    // The last two frames, as WebCore has the one that is shown and the
    // next one: both may be asked for once more.
    struct Frame {
        size_t index { 0 };
        SkBitmap bitmap;
    };
    std::array<Frame, 2> m_last WTF_GUARDED_BY_LOCK(m_lock);
    // The round in which a frame was asked for last, and how many pictures
    // of its size it keeps since: that its frames are made in and the last
    // two; the first alone; none.
    std::atomic<unsigned> m_used { 0 };
    std::atomic<unsigned> m_pictures { 0 };
    // The frame that a picture still to be painted shows. WebCore asks for
    // the next one ahead, beside the painting: this one is then decoded
    // before it, or the animation would be played from its start for it.
    Lock m_promiseLock;
    const MlxPicture* m_promisedTo WTF_GUARDED_BY_LOCK(m_promiseLock) { nullptr };
    size_t m_promised WTF_GUARDED_BY_LOCK(m_promiseLock) { 0 };
};

// A frame of an animation.
class MlxFramePicture final : public MlxPicture {
public:
    // AHEAD: its pixels are asked for now, and not when it is painted.
    static Ref<MlxFramePicture> create(Ref<MlxAnimation>&& animation, size_t index, bool ahead) { return adoptRef(*new MlxFramePicture(WTF::move(animation), index, ahead)); }
    ~MlxFramePicture();

private:
    MlxFramePicture(Ref<MlxAnimation>&&, size_t index, bool ahead);
    SkBitmap make(const SkImageInfo&) final;

    const Ref<MlxAnimation> m_animation;
    const size_t m_index;
};

} // namespace WebCore

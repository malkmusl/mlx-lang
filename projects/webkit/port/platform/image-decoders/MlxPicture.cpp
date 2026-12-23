// The pictures of the Mlx port's image decoders (MlxPicture.h).
#include "config.h"
#include "MlxPicture.h"

#include "port/MlxWebPort.h"
#include <wtf/Condition.h>
#include <wtf/FastMalloc.h>
#include <wtf/HashMap.h>
#include <wtf/MonotonicTime.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/NumberOfCores.h>
#include <wtf/StdLibExtras.h>
#include <wtf/Vector.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkColorSpace.h>
#include <skia/core/SkImageGenerator.h>
#include <skia/core/SkPixmap.h>
#include "src/image/SkImage_Lazy.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

// ---------------------------------------------------------------------------
// The images

// What Skia takes the pixels from where it does not ask the image itself
// (its GPU's textures, another colour space).
class MlxPictureGenerator final : public SkImageGenerator {
public:
    MlxPictureGenerator(const SkImageInfo& info, Ref<MlxPicture>&& picture)
        : SkImageGenerator(info)
        , m_picture(WTF::move(picture))
    {
    }

private:
    bool onGetPixels(const SkImageInfo& info, void* pixels, size_t rowBytes, const Options&) final
    {
        auto bitmap = m_picture->bitmap();
        return bitmap.getPixels() && bitmap.readPixels(info, pixels, rowBytes, 0, 0);
    }

    const Ref<MlxPicture> m_picture;
};

// Skia's image of a generator, but its pixels are the picture's own, not a
// copy in Skia's cache, which would throw it away for the next picture.
class MlxPictureImage final : public SkImage_Lazy {
public:
    MlxPictureImage(Validator& validator, Ref<MlxPicture>&& picture, bool partial)
        : SkImage_Lazy(&validator)
        , m_picture(WTF::move(picture))
        , m_partial(partial)
        , m_large(m_picture->canBeReduced())
    {
        if (!m_partial && !m_large)
            return;
        Locker locker { s_lock };
        images().add(uniqueID(), this);
        s_largeImages += m_large;
    }

    ~MlxPictureImage() final
    {
        if (!m_partial && !m_large)
            return;
        Locker locker { s_lock };
        images().remove(uniqueID());
        s_largeImages -= m_large;
    }

    // IMAGE as one of these, if it is one that is partial or large (Skia
    // does not say of an image who made it).
    static const MlxPictureImage* of(const SkImage& image)
    {
        if (!image.isLazyGenerated())
            return nullptr;
        Locker locker { s_lock };
        return images().get(image.uniqueID());
    }

    static bool someAreLarge() { return s_largeImages; }
    bool isPartial() const { return m_partial; }

    sk_sp<SkImage> reduced(unsigned shift) const
    {
        if (!m_large || !shift || shift > m_reduced.size())
            return nullptr;
        Locker locker { m_lock };
        auto& image = m_reduced[shift - 1];
        if (!image) {
            if (RefPtr picture = m_picture->reduced(shift))
                image = picture->image();
        }
        return image;
    }

private:
    bool getROPixels(GrDirectContext*, SkBitmap* bitmap, CachingHint) const final
    {
        *bitmap = m_picture->bitmap();
        return bitmap->getPixels();
    }

    bool onPeekPixels(SkPixmap* pixmap) const final
    {
        return m_picture->bitmap().peekPixels(pixmap);
    }

    static HashMap<uint32_t, const MlxPictureImage*>& images() WTF_REQUIRES_LOCK(s_lock)
    {
        static NeverDestroyed<HashMap<uint32_t, const MlxPictureImage*>> images;
        return images;
    }

    static Lock s_lock;
    static std::atomic<unsigned> s_largeImages;

    const Ref<MlxPicture> m_picture;
    const bool m_partial;
    const bool m_large;
    mutable Lock m_lock;
    mutable std::array<sk_sp<SkImage>, 3> m_reduced WTF_GUARDED_BY_LOCK(m_lock);
};

Lock MlxPictureImage::s_lock;
std::atomic<unsigned> MlxPictureImage::s_largeImages;

// ---------------------------------------------------------------------------
// MlxPicture

MlxPicture::MlxPicture(const IntSize& size, bool opaque, bool partial)
    : m_size(size)
    , m_info(SkImageInfo::Make(size.width(), size.height(), kBGRA_8888_SkColorType, opaque && !partial ? kOpaque_SkAlphaType : kPremul_SkAlphaType, SkColorSpace::MakeSRGB()))
    , m_partial(partial)
{
}

sk_sp<SkImage> MlxPicture::image()
{
    SkImageInfo info;
    {
        Locker locker { m_lock };
        info = m_info;
    }
    SkImage_Lazy::Validator validator(SharedGenerator::Make(std::make_unique<MlxPictureGenerator>(info, Ref { *this })), nullptr, nullptr);
    if (!validator)
        return nullptr;
    return sk_make_sp<MlxPictureImage>(validator, Ref { *this }, m_partial);
}

bool MlxPicture::isPartial(const SkImage& image)
{
    auto* made = MlxPictureImage::of(image);
    return made && made->isPartial();
}

bool MlxPicture::someCanBeReduced()
{
    return MlxPictureImage::someAreLarge();
}

sk_sp<SkImage> MlxPicture::reduced(const SkImage& image, unsigned shift)
{
    auto* made = MlxPictureImage::of(image);
    return made ? made->reduced(shift) : nullptr;
}

unsigned MlxPicture::shiftForDrawing(const IntSize& size, const FloatSize& drawn)
{
    static constexpr unsigned mostShift = 3;
    static constexpr uint64_t largeArea = 128 * 1024;
    if (drawn.isEmpty() || size.isEmpty() || static_cast<uint64_t>(size.width()) * size.height() < largeArea)
        return 0;
    unsigned shift = 0;
    while (shift < mostShift && (size.width() >> (shift + 1)) >= drawn.width() && (size.height() >> (shift + 1)) >= drawn.height())
        ++shift;
    return shift;
}

SkBitmap MlxPicture::bitmap()
{
    Locker locker { m_lock };
    if (m_bitmap.getPixels())
        return m_bitmap;
    size_t stride = m_info.minRowBytes();
    size_t size = m_info.computeByteSize(stride);
    if (SkImageInfo::ByteSizeOverflowed(size))
        return { };
    void* pixels;
    if (!tryFastMalloc(size).getValue(pixels))
        return { };
    size_t height = m_info.height();
    size_t rows = std::min(decode(pixels, stride), height);
    if (rows < height) {
        // (What is not there of a damaged picture, or not yet, shows what
        // is behind it.)
        memset(static_cast<uint8_t*>(pixels) + rows * stride, 0, (height - rows) * stride);
        m_info = m_info.makeAlphaType(kPremul_SkAlphaType);
    } else if (!m_info.isOpaque() && mlxweb_image_is_opaque(pixels, stride, m_info.width(), height))
        m_info = m_info.makeAlphaType(kOpaque_SkAlphaType);
    m_bitmap.installPixels(m_info, pixels, stride, [](void* pixels, void*) { fastFree(pixels); }, nullptr);
    m_bitmap.setImmutable();
    return m_bitmap;
}

namespace {

// A thread that waits to decode a picture: asked for as the ORDER-th, in
// the BURST-th tenth of a second in which any were.
struct DecodingTurn {
    uint64_t burst;
    uint64_t order;
    bool has { false };
    Condition given { };

    bool isBefore(const DecodingTurn& other) const { return burst != other.burst ? burst > other.burst : order < other.order; }
};

} // namespace

// The pictures asked for last go first: those of a page scrolled fast are
// asked for as they come by, and the ones in view at the end would wait for
// all that nobody looks at any more. Of those asked for together, which are
// one screen's, the first goes first.
void MlxPicture::decodeInTurn()
{
    static constexpr auto lengthOfBurst = 100_ms;
    static Lock lock;
    static NeverDestroyed<Vector<DecodingTurn*>> waiting;
    static unsigned decoding;
    static uint64_t bursts;
    static uint64_t asked;
    static MonotonicTime burstBegan;
    static const unsigned most = std::max(1, WTF::numberOfProcessorCores() / 2);
    {
        Locker locker { lock };
        if (auto now = MonotonicTime::now(); now - burstBegan > lengthOfBurst) {
            burstBegan = now;
            ++bursts;
        }
        DecodingTurn turn { bursts, ++asked };
        if (decoding < most)
            ++decoding;
        else {
            waiting->append(&turn);
            while (!turn.has)
                turn.given.wait(lock);
        }
    }
    bitmap();
    Locker locker { lock };
    if (waiting->isEmpty()) {
        --decoding;
        return;
    }
    // (This one's place is the next one's.)
    size_t next = 0;
    for (size_t i = 1; i < waiting->size(); ++i) {
        if (waiting->at(i)->isBefore(*waiting->at(next)))
            next = i;
    }
    auto* turn = waiting->at(next);
    waiting->removeAt(next);
    turn->has = true;
    turn->given.notifyOne();
}

// ---------------------------------------------------------------------------
// MlxFilePicture

static IntSize reducedSize(const IntSize& size, unsigned shift)
{
    int more = (1 << shift) - 1;
    return { static_cast<int>((static_cast<int64_t>(size.width()) + more) >> shift), static_cast<int>((static_cast<int64_t>(size.height()) + more) >> shift) };
}

Ref<MlxFilePicture> MlxFilePicture::create(uint32_t format, Ref<const SharedBuffer>&& data, const IntSize& size, unsigned shift, bool opaque, bool partial)
{
    return adoptRef(*new MlxFilePicture(format, WTF::move(data), size, shift, opaque, partial));
}

MlxFilePicture::MlxFilePicture(uint32_t format, Ref<const SharedBuffer>&& data, const IntSize& size, unsigned shift, bool opaque, bool partial)
    : MlxPicture(reducedSize(size, shift), opaque, partial)
    , m_format(format)
    , m_data(WTF::move(data))
    , m_size(size)
    , m_shift(shift)
    , m_isOpaqueFile(opaque)
    , m_isPartialFile(partial)
{
}

RefPtr<MlxPicture> MlxFilePicture::reduced(unsigned shift)
{
    return create(m_format, m_data.copyRef(), m_size, shift, m_isOpaqueFile, m_isPartialFile);
}

size_t MlxFilePicture::decode(void* pixels, size_t stride)
{
    auto bytes = m_data->span();
    return mlxweb_image_words(m_format, bytes.data(), bytes.size(), m_isPartialFile, pixels, stride, m_size.width(), m_size.height(), m_shift);
}

// ---------------------------------------------------------------------------
// Animations

RefPtr<MlxAnimation> MlxAnimation::open(Ref<const SharedBuffer>&& data, const IntSize& size)
{
    auto bytes = data->span();
    auto handle = mlxweb_animation_open(bytes.data(), bytes.size());
    if (!handle)
        return nullptr;
    return adoptRef(*new MlxAnimation(handle, WTF::move(data), size));
}

MlxAnimation::MlxAnimation(uintptr_t handle, Ref<const SharedBuffer>&& data, const IntSize& size)
    : m_data(WTF::move(data))
    , m_size(size)
    , m_frameCount(mlxweb_animation_frames(handle))
    , m_loops(mlxweb_animation_loops(handle))
    , m_handle(handle)
{
}

MlxAnimation::~MlxAnimation()
{
    mlxweb_animation_close(m_handle);
}

Seconds MlxAnimation::duration(size_t index) const
{
    return Seconds::fromMilliseconds(mlxweb_animation_duration(m_handle, index));
}

bool MlxAnimation::frame(size_t index, void* pixels, size_t stride)
{
    size_t rowBytes = static_cast<size_t>(m_size.width()) * 4;
    size_t rows = m_size.height();
    Locker locker { m_lock };
    if (!index && !m_first.isEmpty()) {
        auto* from = m_first.span().data();
        for (size_t row = 0; row < rows; ++row)
            memcpy(static_cast<uint8_t*>(pixels) + row * stride, from + row * rowBytes, rowBytes);
        m_first.clear();
        return true;
    }
    if (index && !m_begun && m_first.tryReserveCapacity(rowBytes * rows)) {
        m_first.grow(rowBytes * rows);
        if (!mlxweb_animation_frame(m_handle, 0, m_first.mutableSpan().data(), rowBytes))
            m_first.clear();
    }
    m_begun = true;
    return mlxweb_animation_frame(m_handle, index, pixels, stride);
}

MlxFramePicture::MlxFramePicture(Ref<MlxAnimation>&& animation, size_t index)
    : MlxPicture(animation->size(), false, false)
    , m_animation(WTF::move(animation))
    , m_index(index)
{
}

size_t MlxFramePicture::decode(void* pixels, size_t stride)
{
    return m_animation->frame(m_index, pixels, stride) ? m_animation->size().height() : 0;
}

} // namespace WebCore

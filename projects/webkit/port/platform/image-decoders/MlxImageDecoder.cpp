// The Mlx port's image decoders (MlxImageDecoder.h).
#include "config.h"
#include "MlxImageDecoder.h"

#include "ImageFrame.h"
#include "port/MlxWebPort.h"

namespace WebCore {

// The largest animation: a canvas as large as a picture of 8K video. Some
// five of its canvases are there while it plays (the decoder's two, the
// frames that are shown and to come), and a file of a few hundred bytes may
// claim one of 2 GB.
static constexpr uint64_t mostAnimatedPixels = 1 << 25;

MlxImageDecoder::MlxImageDecoder(uint32_t format, ASCIILiteral extension, AlphaOption alphaOption, GammaAndColorProfileOption gammaAndColorProfileOption)
    : ScalableImageDecoder(alphaOption, gammaAndColorProfileOption)
    , m_format(format)
    , m_extension(extension)
{
}

MlxImageDecoder::~MlxImageDecoder() = default;

// What the file's first bytes say (each time more have come, until they
// do).
void MlxImageDecoder::tryDecodeSize(bool allDataReceived)
{
    if (!m_data)
        return;
    auto bytes = m_data->span();
    mlxweb_image_facts facts { };
    auto known = mlxweb_image_header(m_format, bytes.data(), bytes.size(), &facts);
    if (known == 1 && !allDataReceived)
        return;
    // (All there is of a GIF file that ends before its first frame: pages
    // use such files of a few bytes for nothing of one pixel.)
    if (known == 1 && facts.width && facts.height)
        known = 2;
    if (known != 2 || facts.width > static_cast<size_t>(std::numeric_limits<int>::max()) || facts.height > static_cast<size_t>(std::numeric_limits<int>::max())) {
        setFailed();
        return;
    }
    bool isTooLarge = static_cast<uint64_t>(facts.width) * facts.height > mostAnimatedPixels;
    if (facts.animated && isTooLarge && m_format != MLXWEB_IMAGE_GIF) {
        setFailed();
        return;
    }
    m_orientation = ImageOrientation(static_cast<int>(facts.orientation));
    // (A GIF file that large shows its first frame.)
    m_isAnimated = facts.animated && !isTooLarge;
    setSize(IntSize(static_cast<int>(facts.width), static_cast<int>(facts.height)));
}

void MlxImageDecoder::setData(const FragmentedSharedBuffer& data, bool allDataReceived)
{
    ScalableImageDecoder::setData(data, allDataReceived);
    Locker locker { m_lock };
    ++m_arrivals;
    m_picture = nullptr;
    m_dataArrived.notifyAll();
    if (!m_isAnimated || !allDataReceived || m_animation || failed())
        return;
    m_animation = MlxAnimation::of(m_format, Ref { *m_data }, size());
    if (!m_animation) {
        // (Most GIF files are no animations, which shows only now.)
        m_isAnimated = false;
        if (m_format != MLXWEB_IMAGE_GIF)
            setFailed();
        return;
    }
    // (Where frameDurationAtIndex looks.)
    m_frameBufferCache.grow(m_animation->frameCount());
    for (size_t index = 0; index < m_frameBufferCache.size(); ++index) {
        m_frameBufferCache[index].setDuration(m_animation->duration(index));
        m_frameBufferCache[index].setDecodingStatus(DecodingStatus::Complete);
    }
}

size_t MlxImageDecoder::decodeIfNeededAndGetFrameCount() const
{
    return m_animation ? m_animation->frameCount() : 1;
}

RepetitionCount MlxImageDecoder::repetitionCount() const
{
    if (!m_animation)
        return RepetitionCountNone;
    return m_animation->loops() ? static_cast<RepetitionCount>(m_animation->loops()) : RepetitionCountInfinite;
}

// A frame is complete when its data is: nothing is decoded to say so.
bool MlxImageDecoder::frameIsCompleteAtIndex(size_t index) const
{
    if (!m_premultiplyAlpha)
        return ScalableImageDecoder::frameIsCompleteAtIndex(index);
    return !failed() && isAllDataReceived() && index < frameCount();
}

bool MlxImageDecoder::isOpaque() const
{
    if (!m_data)
        return false;
    auto bytes = m_data->span();
    mlxweb_image_facts facts;
    return mlxweb_image_header(m_format, bytes.data(), bytes.size(), &facts) == 2 && facts.opaque;
}

bool MlxImageDecoder::frameHasAlphaAtIndex(size_t index) const
{
    if (!m_premultiplyAlpha)
        return ScalableImageDecoder::frameHasAlphaAtIndex(index);
    Locker locker { m_lock };
    return failed() || !isAllDataReceived() || !isOpaque();
}

bool MlxImageDecoder::fetchFrameMetaDataAtIndex(size_t index, SubsamplingLevel subsamplingLevel, const DecodingOptions& options, ImageFrame& frame) const
{
    // (The frame is as large as the picture also when its pixels were made
    // smaller, for the size it was drawn at.)
    bool fetched = ScalableImageDecoder::fetchFrameMetaDataAtIndex(index, subsamplingLevel, { options.decodingMode(), options.decodingDestination() }, frame);
    // (The rest of the file may have come while a thread decoded what was
    // there: that image is still not all of it.)
    if (RefPtr image = frame.nativeImage(options.decodingDestination()); image && image->platformImage() && MlxPicture::isPartial(*image->platformImage()))
        frame.setDecodingStatus(DecodingStatus::Partial);
    return fetched;
}

Ref<MlxPicture> MlxImageDecoder::filePicture(const DecodingOptions& options)
{
    unsigned shift = options.sizeForDrawing() ? MlxPicture::shiftForDrawing(size(), *options.sizeForDrawing()) : 0;
    if (m_picture) {
        if (m_picture->shift() <= shift)
            return *m_picture;
        // (Once it is drawn larger than it was made for, it is made whole,
        // for all sizes to come.)
        shift = 0;
    }
    bool partial = !isAllDataReceived();
    m_picture = MlxFilePicture::create(m_format, Ref { *m_data }, size(), shift, !partial && isOpaque(), partial);
    return *m_picture;
}

PlatformImagePtr MlxImageDecoder::createFrameImageAtIndex(size_t index, SubsamplingLevel subsamplingLevel, const DecodingOptions& options)
{
    if (!m_premultiplyAlpha)
        return ScalableImageDecoder::createFrameImageAtIndex(index, subsamplingLevel, options);

    RefPtr<MlxPicture> picture;
    {
        Locker locker { m_lock };
        // A decoding thread asked again for what it was given of a file
        // still coming (each picture it gives is painted, and what is
        // painted before its frame is complete is asked for again): it
        // waits for more of the file, though not for ever.
        if (options.isAsynchronous() && !failed() && !isAllDataReceived()) {
            if (m_arrivalsShown == m_arrivals)
                m_dataArrived.waitFor(m_lock, 1_s);
            m_arrivalsShown = m_arrivals;
        }
        if (failed() || !m_data || size().isEmpty() || index >= decodeIfNeededAndGetFrameCount())
            return nullptr;
        if (m_animation)
            picture = MlxFramePicture::create(Ref { *m_animation }, index, options.isAsynchronous());
        else
            picture = filePicture(options);
    }
    if (options.isAsynchronous())
        picture->decodeInTurn();
    return picture->image();
}

void MlxImageDecoder::clearFrameBufferCache(size_t)
{
    Locker locker { m_lock };
    m_picture = nullptr;
}

ScalableImageDecoderFrame* MlxImageDecoder::frameBufferAtIndex(size_t index)
{
    if (index)
        return nullptr;
    if (m_frameBufferCache.isEmpty())
        m_frameBufferCache.grow(1);
    auto& frame = m_frameBufferCache[0];
    if (frame.hasBackingStore() || failed() || !isAllDataReceived())
        return &frame;

    auto bytes = m_data->span();
    if (!frame.initialize(size(), m_premultiplyAlpha)) {
        setFailed();
        return &frame;
    }
    auto* backingStore = frame.backingStore();
    size_t width = size().width();
    size_t height = size().height();
    if (m_premultiplyAlpha) {
        auto pixels = backingStore->pixelsStartingAt(0, 0);
        if (mlxweb_image_words(m_format, bytes.data(), bytes.size(), 0, pixels.data(), width * 4, width, height, 0) != height) {
            setFailed();
            return &frame;
        }
        frame.setHasAlpha(!mlxweb_image_is_opaque(pixels.data(), width * 4, width, height));
    } else {
        auto decoded = mlxweb_image_decode(m_format, bytes.data(), bytes.size());
        if (!decoded || mlxweb_image_width(decoded) != width || mlxweb_image_height(decoded) != height) {
            mlxweb_image_destroy(decoded);
            setFailed();
            return &frame;
        }
        const uint8_t* pixels = mlxweb_image_pixels(decoded);
        bool hasAlpha = false;
        for (size_t y = 0; y < height; ++y) {
            const uint8_t* row = pixels + y * width * 4;
            for (size_t x = 0; x < width; ++x) {
                const uint8_t* pixel = row + x * 4;
                if (pixel[3] != 255)
                    hasAlpha = true;
                backingStore->setPixel(static_cast<int>(x), static_cast<int>(y), pixel[0], pixel[1], pixel[2], pixel[3]);
            }
        }
        frame.setHasAlpha(hasAlpha);
        mlxweb_image_destroy(decoded);
    }
    frame.setOrientation(m_orientation);
    frame.setDecodingStatus(DecodingStatus::Complete);
    return &frame;
}

ScalableImageDecoderFrame* MlxImageDecoder::firstFrameBuffer()
{
    if (!isSizeAvailable())
        return nullptr;
    Locker locker { m_lock };
    return frameBufferAtIndex(0);
}

} // namespace WebCore

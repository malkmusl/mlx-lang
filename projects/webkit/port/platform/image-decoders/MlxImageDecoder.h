// The Mlx port's image decoders' common part (PORT.md, "Images"): a
// ScalableImageDecoder whose pictures std.png, std.jpeg, std.webp and
// std.gif decode through the port's Mlx side (MlxWebPort.h).
// PNGImageDecoder, JPEGImageDecoder, WEBPImageDecoder and GIFImageDecoder,
// the classes ScalableImageDecoder::create names, are this with their
// format.
//
// The size is known from the file's first bytes; the pixels are made when
// they are needed (MlxPicture.h), of the part of the file that has come if
// they are needed before all of it, and smaller than the picture when
// WebCore says that it is drawn so. The frames of an animated WebP or GIF
// are made one at a time.
//
// Not yet: the frames of APNG and the files' colour profiles
// (std.colorprofile).
#pragma once

#include "MlxPicture.h"
#include "ScalableImageDecoder.h"
#include <wtf/Condition.h>

namespace WebCore {

class MlxImageDecoder : public ScalableImageDecoder {
public:
    virtual ~MlxImageDecoder();

    String filenameExtension() const override { return m_extension; }

    void setData(const FragmentedSharedBuffer&, bool allDataReceived) override;

    RepetitionCount repetitionCount() const override;
    bool frameIsCompleteAtIndex(size_t) const override;
    bool frameHasAlphaAtIndex(size_t) const override;
    bool fetchFrameMetaDataAtIndex(size_t, SubsamplingLevel, const DecodingOptions&, ImageFrame&) const override;
    PlatformImagePtr createFrameImageAtIndex(size_t, SubsamplingLevel = SubsamplingLevel::Default, const DecodingOptions& = DecodingOptions(DecodingMode::Synchronous)) override;
    void clearFrameBufferCache(size_t) override;

    // The decoded frame (the ICO decoder takes a PNG entry's so).
    ScalableImageDecoderFrame* firstFrameBuffer();

protected:
    MlxImageDecoder(uint32_t format, ASCIILiteral extension, AlphaOption, GammaAndColorProfileOption);

    // The first frame in a buffer of WebCore's: for the ICO decoder, and
    // for pictures that are not to be premultiplied (WebGL's textures).
    ScalableImageDecoderFrame* frameBufferAtIndex(size_t) override;

private:
    void tryDecodeSize(bool allDataReceived) override;
    size_t decodeIfNeededAndGetFrameCount() const override;
    Ref<MlxPicture> filePicture(const DecodingOptions&) WTF_REQUIRES_LOCK(m_lock);
    bool isOpaque() const;

    const uint32_t m_format;
    const ASCIILiteral m_extension;
    // (Of a GIF file it may be one, until all of it is there.)
    bool m_isAnimated { false };
    RefPtr<MlxAnimation> m_animation;
    // The picture last asked for (dropped when WebCore drops its decoded
    // data; its images keep it as long as they are).
    RefPtr<MlxFilePicture> m_picture WTF_GUARDED_BY_LOCK(m_lock);
    // How often data has come, and which of it a decoding thread was last
    // given a picture of.
    unsigned m_arrivals WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    unsigned m_arrivalsShown WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    Condition m_dataArrived;
};

} // namespace WebCore

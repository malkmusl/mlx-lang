// The Mlx port's GIFImageDecoder (PORT.md, "Images"): the class
// ScalableImageDecoder::create names, seen instead of WebKit's
// (ScalableImageDecoderMlx.cpp; platform/image-decoders/gif is not
// compiled); its pictures and animations decoded by std.gif.
#pragma once

#include "MlxImageDecoder.h"

namespace WebCore {

class GIFImageDecoder final : public MlxImageDecoder {
public:
    static Ref<ScalableImageDecoder> create(AlphaOption alphaOption, GammaAndColorProfileOption gammaAndColorProfileOption)
    {
        return adoptRef(*new GIFImageDecoder(alphaOption, gammaAndColorProfileOption));
    }

private:
    GIFImageDecoder(AlphaOption, GammaAndColorProfileOption);
};

} // namespace WebCore

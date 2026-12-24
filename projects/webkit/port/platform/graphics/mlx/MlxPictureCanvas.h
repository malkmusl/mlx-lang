// A canvas in front of TARGET that draws what is drawn on it there, and
// large pictures that are drawn at half their size or less from pixels
// decoded at 1/2, 1/4 or 1/8 of it (MlxPicture.h; PORT.md, "Images").
// WebCore asks for a picture it draws at once without saying how large it
// will be; here, on the painting thread, before anything of it is decoded,
// that is known. It takes a quarter of the memory or less, for a JPEG and
// a lossy WebP less time too, and looks better: Skia makes a picture
// smaller by its nearest pixels.
//
//     if (MlxPicture::someCanBeReduced()) {
//         MlxPictureCanvas pictures(canvas);
//         recording.playback(&pictures);
//     }
#pragma once

#include "MlxPicture.h"
#include <cmath>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkCanvas.h>
#include <skia/core/SkImage.h>
#include <skia/utils/SkNWayCanvas.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

class MlxPictureCanvas final : public SkNWayCanvas {
public:
    explicit MlxPictureCanvas(SkCanvas& target)
        : SkNWayCanvas(target.getBaseLayerSize().width(), target.getBaseLayerSize().height())
    {
        // (As it is with TARGET now, before what follows goes to both.)
        clipIRect(target.getDeviceClipBounds());
        setMatrix(target.getLocalToDevice());
        addCanvas(&target);
    }

private:
    void onDrawImageRect2(const SkImage* image, const SkRect& source, const SkRect& destination, const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint) final
    {
        if (auto reduced = reducedFor(*image, source, destination, sampling)) {
            float x = static_cast<float>(reduced->width()) / image->width();
            float y = static_cast<float>(reduced->height()) / image->height();
            SkRect part { source.fLeft * x, source.fTop * y, source.fRight * x, source.fBottom * y };
            SkNWayCanvas::onDrawImageRect2(reduced.get(), part, destination, sampling, paint, constraint);
            return;
        }
        SkNWayCanvas::onDrawImageRect2(image, source, destination, sampling, paint, constraint);
    }

    sk_sp<SkImage> reducedFor(const SkImage& image, const SkRect& source, const SkRect& destination, const SkSamplingOptions& sampling) const
    {
        // (Drawn with its own pixels: that is what is asked for.)
        if (!image.isLazyGenerated() || (!sampling.useCubic && sampling.filter == SkFilterMode::kNearest) || source.isEmpty())
            return nullptr;
        auto matrix = getTotalMatrix();
        if (matrix.hasPerspective())
            return nullptr;
        float x = std::hypot(matrix.getScaleX(), matrix.getSkewY()) * destination.width() / source.width();
        float y = std::hypot(matrix.getSkewX(), matrix.getScaleY()) * destination.height() / source.height();
        unsigned shift = MlxPicture::shiftForDrawing({ image.width(), image.height() }, { x * image.width(), y * image.height() });
        return shift ? MlxPicture::reduced(image, shift) : nullptr;
    }
};

} // namespace WebCore

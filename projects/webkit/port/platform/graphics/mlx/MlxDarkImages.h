// The pictures of a page that is painted dark (MlxDarkGround.h): what a
// picture is, told from its pixels, and what becomes of it. Photos stay as
// they are. Line art that would vanish on a ground that turned dark is
// lifted, its hue kept; drawings on white paper (logos, charts, pictures
// of text) lose the paper and their dark ink turns light; a product
// photographed on white is cut out softly; light textures turn dark with
// their pattern; codes for scanners (QR and bar codes) stay black on
// white. When in doubt a picture is left alone. MlxDarkPixels.h does it.
//
// A picture is looked at once, on the thread that records the page, at a
// bounded number of its pixels, and only where its ground turned dark;
// what was found is remembered by its id, for a bounded number of
// pictures. The changed picture is made when it is first played back, on
// the thread that does it (a painting worker): an SkImage of the same size,
// so its draws cost what the original's do. The original stays as it is:
// what the page reads of it (a canvas it draws it into, a canvas' own
// pixels) is never the changed one.
//
//     MlxDarkImagePlace place { .authorGround = white, .ground = dark };
//     auto verdict = mlxDarkImage(*image, source, place);
//     canvas.drawImageRect(verdict.image ? verdict.image.get() : image, source, ...);
#pragma once

#include "MlxDarkGround.h"

#include <atomic>
#include <memory>
#include <skia/core/SkBitmap.h>
#include <skia/core/SkColor.h>
#include <skia/core/SkColorFilter.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkRect.h>
#include <skia/core/SkRefCnt.h>
#include <skia/core/SkShader.h>
#include <skia/core/SkSize.h>
#include <stdint.h>

class SkCanvas;

namespace WebCore {

struct MlxDarkCells;
struct MlxDarkPixels;

// Where a picture is drawn: what the pass over the recording knows.
struct MlxDarkImagePlace {
    // The ground beneath it, opaque: as the author has it, and as it is
    // painted now. The same twice (a dark header that stays, a photo): the
    // picture stays as it is.
    SkColor4f authorGround { SkColors::kWhite };
    SkColor4f ground { 0.1f, 0.11f, 0.14f, 1 };
    // Its whole size as shown, in the target's pixels.
    SkSize shown { 0, 0 };
    // Repeated over an area (a pattern).
    bool tiled { false };
    // The author multiplies it with what is beneath (mix-blend-mode or
    // background-blend-mode: multiply, darken): white is to vanish. The
    // caller then draws the picture given back with kSrcOver.
    bool multiplied { false };
    // The note round it (GraphicsContextMlx.cpp's), if any.
    MlxDarkNote kind { MlxDarkNote::None };
    uint64_t id { 0 };
};

struct MlxDarkImageVerdict {
    enum class Kind : uint8_t {
        Leave, // A photo, or in doubt.
        Calm, // Drawn with `alpha`: a very bright photo.
        Lift, // Line art on transparency: dark parts lightened.
        Turn, // Drawn on white paper: the paper transparent, dark ink light.
        CutOut, // A thing photographed on white: the white round it transparent.
        Darken, // A light texture, dark now.
        Tint, // The author's ground over something (a fading edge): the ground now.
        Plate, // A code for scanners on transparency: white beneath it.
        Flat, // One colour all over (`authorColor`): the caller paints it as it would that colour.
    };

    Kind kind { Kind::Leave };
    // What to draw in the picture's stead, of its size; null: itself.
    sk_sp<SkImage> image;
    // To multiply the paint's with.
    float alpha { 1 };
    // The picture's mean colour, unpremultiplied with its mean alpha, as it
    // was and as it is painted now: what it leaves as a ground.
    SkColor4f authorColor { SkColors::kTransparent };
    SkColor4f color { SkColors::kTransparent };
    // How much its lightness varies (OKLab, the standard deviation): a
    // plain ground's is below 0.03.
    float spread { 0 };
    // The colours at the place X, Y (0 to 1) of the picture, as they were
    // and are now; false: the mean ones are all that is known.
    bool at(float x, float y, SkColor4f& author, SkColor4f& now) const;
    std::shared_ptr<const MlxDarkCells> cells;

    // For the parts of a picture made of shapes (mlxDarkVectorImage()): a
    // colour of it as it is painted now, and the same for its gradients and
    // its bitmaps (null: as they are). SHAPE and PICTURE: where the shape
    // and the whole picture lie, in the same units (a flag's black stripe
    // is not the black letters beside it).
    SkColor4f changed(const SkColor4f&, const SkRect& shape = SkRect::MakeEmpty(), const SkRect& picture = SkRect::MakeEmpty()) const;
    sk_sp<SkColorFilter> filter() const;
    struct Shapes;
    std::shared_ptr<const Shapes> shapes;
};

// What becomes of IMAGE's part SOURCE drawn at PLACE.
MlxDarkImageVerdict mlxDarkImage(const SkImage&, const SkRect& source, const MlxDarkImagePlace&);

// The same for a pattern: SHADER an image's, or a picture's that shows an
// image (WebKit's tiles with a gap or cut from a sheet). RESULT is the
// shader to paint with, null when SHADER is as it should be, or no such.
MlxDarkImageVerdict mlxDarkImageShader(const SkShader&, const MlxDarkImagePlace&, sk_sp<SkShader>& result);

// What becomes of the shapes between the notes of the SVG image ID: null
// when nothing is known of it. (Remembered, and the caller's own share of
// it: the compositor's thread asks for pictures too, and what is remembered
// is let go for them at any time.)
std::shared_ptr<const MlxDarkImageVerdict> mlxDarkVectorImage(uint64_t id, const MlxDarkImagePlace&);

// These three in one, for the pass.
extern const MlxDarkPictures mlxDarkPictures;

// The canvas that records a page that is painted dark at the moment, on
// this thread (null: none): GraphicsContextMlx.cpp leaves its notes only
// there.
const SkCanvas* mlxDarkCanvas();
void mlxSetDarkCanvas(const SkCanvas*);

// For GraphicsContextMlx.cpp: the SVG image with this KEY is known by an id
// (0: not yet, make a small rendering of it).
uint64_t mlxDarkVectorImageKnown(uint64_t key);
uint64_t mlxDarkRememberVectorImage(uint64_t key, const MlxDarkPixels&);

// An <img> with a layer of its own never passes a recording: the
// compositor shows it as it is. While one of these lives (in the call that
// makes such a layer's CoordinatedImageBackingStore), the buffers made show
// the changed image whenever DARK is true, asked each time they are
// composited. DARK lives as long as the one who composites them.
class MlxDarkCompositedImages {
public:
    explicit MlxDarkCompositedImages(const std::atomic<bool>& dark);
    ~MlxDarkCompositedImages();
    static const std::atomic<bool>* current();
    // The image with this SkImage::uniqueID() lies on GROUND now, which was
    // AUTHORGROUND (not said: on the page's own ground).
    static void liesOn(uint32_t image, const SkColor4f& authorGround, const SkColor4f& ground);
    // Another after each call of liesOn() that said something new: time to
    // ask again.
    static unsigned grounds();
    // The changed one, its pixels made; null: IMAGE itself.
    static sk_sp<SkImage> changed(const sk_sp<SkImage>& image);

private:
    const std::atomic<bool>* m_before;
};

// A site's icon in the browser's own bars: PIXELS (premultiplied ARGB
// words, STRIDE words a row) changed in place where it would vanish on
// GROUND; false when it stays as it is.
bool mlxDarkIcon(uint32_t* pixels, int width, int height, int stride, SkColor ground);

// Where the pixels of an image come from that a file's picture is decoded
// for when it is asked (MlxPicture.h, which says so at its first): PIXELS
// gives them, or none for an image that is no such picture.
void mlxDarkSetPicturePixels(SkBitmap (*pixels)(const SkImage&));

// Everything remembered, forgotten (a page is gone, memory is short).
void mlxDarkImagesForget();

// Since the start: pictures looked at, the time it took, pictures changed,
// the time that took (on whatever thread); what is remembered now.
struct MlxDarkImagesCount {
    uint64_t looks;
    double lookMilliseconds;
    uint64_t changes;
    double changeMilliseconds;
    unsigned remembered;
    uint64_t rememberedBytes;
};
MlxDarkImagesCount mlxDarkImagesCount();

} // namespace WebCore

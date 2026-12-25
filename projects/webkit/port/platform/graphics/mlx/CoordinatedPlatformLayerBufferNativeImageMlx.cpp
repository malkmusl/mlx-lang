// The Mlx port's CoordinatedPlatformLayerBufferNativeImage
// (platform/graphics/texmap/coordinated, WebKit's header): an image a
// layer shows as its contents (an <img> composited directly, a canvas'
// image), handed to the compositor. WebKit's file (not compiled:
// lists/webcore-mlx-sources-apart.txt leaves it out) takes Ganesh's
// textures for granted; the port's images are raster: the CPU compositor
// draws the SkImage itself (SkiaCompositingLayer asks for skiaImage()),
// the GPU compositor uploads its pixels into a texture once
// (TextureMapper's path, as WebKit's file does for a raster image). An
// <img>'s follows the page's dark mode (MlxDarkImages.h).
#include "config.h"
#include "CoordinatedPlatformLayerBufferNativeImage.h"

#if USE(COORDINATED_GRAPHICS) && USE(SKIA)
#include "BitmapTexture.h"
#include "BitmapTexturePool.h"
#include "CoordinatedPlatformLayerBufferRGB.h"
#include "GLFence.h"
#include "MlxDarkImages.h"
#include "MlxPicture.h"
#include "NativeImage.h"
#include "TextureMapperFlags.h"
#include <skia/core/SkPixmap.h>

namespace WebCore {

// An <img>'s on a page that may be painted dark, inside the buffer the
// layer has: the image as it is, or what the page would show of it.
class MlxDarkFollowingBuffer final : public CoordinatedPlatformLayerBuffer {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxDarkFollowingBuffer);
public:
    MlxDarkFollowingBuffer(Ref<NativeImage>&& image, OptionSet<TextureMapperFlags> flags, const std::atomic<bool>& dark)
        : CoordinatedPlatformLayerBuffer(Type::NativeImage, image->size(), flags, nullptr)
        , m_dark(dark)
        , m_image(image.copyRef())
        , m_original(makeUnique<CoordinatedPlatformLayerBufferNativeImage>(WTF::move(image), flags, nullptr))
    {
    }

    void paintToTextureMapper(TextureMapper& textureMapper, const FloatRect& targetRect, const TransformationMatrix& modelViewMatrix, float opacity) final
    {
        shown().paintToTextureMapper(textureMapper, targetRect, modelViewMatrix, opacity);
    }
    sk_sp<SkImage> skiaImage() final { return shown().skiaImage(); }

private:
    CoordinatedPlatformLayerBuffer& shown()
    {
        if (!m_dark.load())
            return *m_original;
        // (Again whenever a layer's ground changed: mostly the same answer.)
        if (auto grounds = MlxDarkCompositedImages::grounds(); m_asked != grounds) {
            m_asked = grounds;
            auto changed = MlxDarkCompositedImages::changed(m_image->platformImage());
            if (auto identifier = changed ? changed->uniqueID() : 0; identifier != m_changedIdentifier) {
                m_changedIdentifier = identifier;
                m_changed = nullptr;
                if (RefPtr image = NativeImage::create(WTF::move(changed)))
                    m_changed = makeUnique<CoordinatedPlatformLayerBufferNativeImage>(image.releaseNonNull(), OptionSet<TextureMapperFlags> { TextureMapperFlags::ShouldBlend }, nullptr);
            }
        }
        return m_changed ? *m_changed : *m_original;
    }

    const std::atomic<bool>& m_dark;
    std::optional<unsigned> m_asked;
    uint32_t m_changedIdentifier { 0 };
    const Ref<NativeImage> m_image;
    std::unique_ptr<CoordinatedPlatformLayerBuffer> m_original;
    std::unique_ptr<CoordinatedPlatformLayerBuffer> m_changed;
};

std::unique_ptr<CoordinatedPlatformLayerBufferNativeImage> CoordinatedPlatformLayerBufferNativeImage::create(Ref<NativeImage>&& image, std::unique_ptr<GLFence>&& fence)
{
    OptionSet<TextureMapperFlags> flags;
    if (image->hasAlpha())
        flags.add(TextureMapperFlags::ShouldBlend);
    if (auto* dark = MlxDarkCompositedImages::current()) {
        // (What is cut out of an opaque one is transparent.)
        flags.add(TextureMapperFlags::ShouldBlend);
        auto following = makeUnique<MlxDarkFollowingBuffer>(image.copyRef(), flags, *dark);
        auto result = makeUnique<CoordinatedPlatformLayerBufferNativeImage>(WTF::move(image), flags, WTF::move(fence));
        result->m_buffer = WTF::move(following);
        return result;
    }
    return makeUnique<CoordinatedPlatformLayerBufferNativeImage>(WTF::move(image), flags, WTF::move(fence));
}

CoordinatedPlatformLayerBufferNativeImage::CoordinatedPlatformLayerBufferNativeImage(Ref<NativeImage>&& image, OptionSet<TextureMapperFlags> flags, std::unique_ptr<GLFence>&& fence)
    : CoordinatedPlatformLayerBuffer(Type::NativeImage, image->size(), flags, WTF::move(fence))
    , m_image(WTF::move(image))
{
}

CoordinatedPlatformLayerBufferNativeImage::~CoordinatedPlatformLayerBufferNativeImage() = default;

// The GPU compositor's (TextureMapper's) texture of the image: its pixels
// uploaded once, as WebKit's file does for a raster image.
bool CoordinatedPlatformLayerBufferNativeImage::tryEnsureBuffer(UseSkiaForCompositing)
{
    if (m_buffer)
        return true;
    const auto& image = m_image->platformImage();
    if (!image)
        return false;
    SkPixmap pixmap;
    auto kept = MlxPicture::pixels(*image);
    if (!(kept.isNull() ? image->peekPixels(&pixmap) : kept.peekPixels(&pixmap)))
        return false;
    OptionSet<BitmapTexture::Flags> textureFlags;
    if (m_image->hasAlpha())
        textureFlags.add(BitmapTexture::Flags::SupportsAlpha);
    if (pixmap.colorType() == kBGRA_8888_SkColorType)
        textureFlags.add(BitmapTexture::Flags::UseBGRALayout);
    auto texture = BitmapTexturePool::singleton().acquireTexture(m_size, textureFlags);
    texture->updateContents(pixmap.addr(), IntRect(IntPoint(), m_size), IntPoint(), pixmap.rowBytes(), PixelFormat::BGRA8);
    m_buffer = CoordinatedPlatformLayerBufferRGB::create(WTF::move(texture), m_flags, nullptr);
    return true;
}

void CoordinatedPlatformLayerBufferNativeImage::paintToTextureMapper(TextureMapper& textureMapper, const FloatRect& targetRect, const TransformationMatrix& modelViewMatrix, float opacity)
{
    waitForContentsIfNeeded();
    if (!tryEnsureBuffer(UseSkiaForCompositing::No))
        return;
    m_buffer->paintToTextureMapper(textureMapper, targetRect, modelViewMatrix, opacity);
}

sk_sp<SkImage> CoordinatedPlatformLayerBufferNativeImage::skiaImage()
{
    if (m_buffer && m_buffer->type() == Type::NativeImage)
        return m_buffer->skiaImage();
    return m_image ? m_image->platformImage() : nullptr;
}

} // namespace WebCore

#endif // USE(COORDINATED_GRAPHICS) && USE(SKIA)

// The Mlx port's platform images (ImageAdapter::loadPlatformResource):
// the pictures WebCore draws of its own, the broken image's icon
// (missingImage, @2x and @3x: CachedImage), a text area's resize corner
// (textAreaResizeCorner, @2x: RenderTheme) and the pan scroll icon
// (panIcon: ScrollView). They are WebCore's own files
// (Source/WebCore/Resources), put into the program as they are (#embed),
// as GTK's and WPE's ports put them into their GResources. ImageAdapter.cpp
// defines it for the ports without images (an empty image and
// "WARNING: trying to load platform resource"), so it is compiled here,
// after this definition, with WPE's selection for its one #if, instead of
// in its unified source (lists/webcore-mlx-skipped.txt).
#include "config.h"
#include "ImageAdapter.h"

#include "BitmapImage.h"
#include "SharedBuffer.h"
#include <cstring>
#include <span>
#include <wtf/TZoneMallocInlines.h>

namespace WebCore {

static constexpr uint8_t missingImage[] = {
#embed "Resources/missingImage.png"
};
static constexpr uint8_t missingImage2x[] = {
#embed "Resources/missingImage@2x.png"
};
static constexpr uint8_t missingImage3x[] = {
#embed "Resources/missingImage@3x.png"
};
static constexpr uint8_t textAreaResizeCorner[] = {
#embed "Resources/textAreaResizeCorner.png"
};
static constexpr uint8_t textAreaResizeCorner2x[] = {
#embed "Resources/textAreaResizeCorner@2x.png"
};
static constexpr uint8_t panIcon[] = {
#embed "Resources/panIcon.png"
};

struct PlatformResource {
    const char* name;
    std::span<const uint8_t> bytes;
};

static constexpr PlatformResource platformResources[] = {
    { "missingImage", missingImage },
    { "missingImage@2x", missingImage2x },
    { "missingImage@3x", missingImage3x },
    { "textAreaResizeCorner", textAreaResizeCorner },
    { "textAreaResizeCorner@2x", textAreaResizeCorner2x },
    { "panIcon", panIcon },
};

Ref<Image> ImageAdapter::loadPlatformResource(const char* name)
{
    Ref image = BitmapImage::create();
    for (auto& resource : platformResources) {
        if (!strcmp(resource.name, name)) {
            image->setData(SharedBuffer::create(resource.bytes), true);
            return image;
        }
    }
    WTFLogAlways("WARNING: trying to load platform resource '%s'", name);
    return image;
}

void ImageAdapter::invalidate()
{
}

} // namespace WebCore

// The rest of ImageAdapter.cpp, without its own loadPlatformResource and
// invalidate (those of the ports with images: WPE's here).
#define WTF_PLATFORM_WPE 1
#include "platform/graphics/ImageAdapter.cpp"
#undef WTF_PLATFORM_WPE

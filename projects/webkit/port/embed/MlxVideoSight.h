// What the reader sees of a page's videos: whether each lies in the
// window, is covered by something opaque or transparent itself, how many
// of the display's pixels it is shown on, and whether it fills the window.
// WebKit tells a player only of the page's visibility and of a viewport
// with a whole window's margin; the players decode and convert by this
// (MediaPlayerPrivateMlx::setSight). Looked at after a rendering update,
// ten times a second at most, on the main thread.
#pragma once

#if ENABLE(VIDEO) && USE(COORDINATED_GRAPHICS)

namespace WebCore {

class IntSize;
class Page;

class MlxVideoSight {
public:
    // `window`: the page's size in the display's pixels.
    static void look(Page&, const IntSize& window);
};

} // namespace WebCore

#endif // ENABLE(VIDEO) && USE(COORDINATED_GRAPHICS)

// A page's composited layers, on the GPU or the CPU: MlxLayerTreeHost.h says what.
// Beside the host: MlxDisplayLink, the process's frame clock (a thread
// ticking at the display's rate while anything wants frames: the hosts'
// compositors, the scrolling trees' animated scrolls, the pages' rendering
// updates through MlxDisplayRefreshMonitor), and MlxScrollingCoordinator,
// the pages' asynchronous scrolling (WebCore's ThreadedScrollingCoordinator
// over ScrollingTreeCoordinated, as WebKit2's ScrollingCoordinatorCoordinated
// makes it for WPE).
#include "config.h"
#include "MlxLayerTreeHost.h"

#if USE(COORDINATED_GRAPHICS) && USE(SKIA)
#include "AsyncScrollingCoordinator.h"
#include "BackForwardCache.h"
#include "Chrome.h"
#include "CoordinatedImageBackingStore.h"
#include "Damage.h"
#include "DisplayRefreshMonitor.h"
#include "EventHandler.h"
#include "GLContext.h"
#include "GraphicsLayerCoordinated.h"
// (EventHandler::handleWheelEvent's result, std::pair<HandleUserInputEventResult,
// ...>, is 40 bytes and comes back through a buffer: with the class
// only declared, as EventHandler.h leaves it, the pair would be laid out
// without it and the call would pass no buffer, `this` taken for one.)
#include "HandleUserInputEventResult.h"
#include "LocalFrame.h"
#include "LocalFrameView.h"
#include "LocalFrameViewLayoutContext.h"
#include "MlxPicture.h"
#include "NativeImage.h"
#include "Page.h"
#include "ProgressTracker.h"
#include "PlatformDisplay.h"
#include "RenderLayer.h"
#include "RenderLayerCompositor.h"
#include "RenderView.h"
#include "ScrollableArea.h"
#include "Scrollbar.h"
#include "ScrollbarTheme.h"
#include "ScrollbarsController.h"
#include "ScrollingThread.h"
#include "ScrollingTreeCoordinated.h"
#include "ScrollingTreeFrameScrollingNode.h"
#include "Settings.h"
#include "SkiaBackingStore.h"
#include "SkiaCompositingLayer.h"
#include "SkiaPaintingEngine.h"
#include "TextureMapper.h"
#include "TextureMapperGLHeaders.h"
#include <GLES3/gl3.h>
#include "TextureMapperLayer.h"
#include "ThreadedScrollingCoordinator.h"
#include "ThreadedScrollingTree.h"
#include "port/embed/MlxCardCanvas.h"
#include "port/embed/MlxVideoSight.h"
#include "port/platform/graphics/mlx/MlxDarkImages.h"
#include "port/platform/graphics/mlx/MlxDarkMode.h"
#include "port/platform/graphics/mlx/MlxGPUTrial.h"
#include "port/platform/graphics/mlx/MlxPaintWorkers.h"
#include "port/platform/graphics/mlx/PlatformDisplayMlx.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <skia/core/SkBlender.h>
#include <skia/core/SkCanvas.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkColorSpace.h>
#include <skia/core/SkPixmap.h>
#include <skia/core/SkSurface.h>
#include <skia/gpu/ganesh/GrDirectContext.h>
#include <skia/utils/SkNWayCanvas.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <wtf/Box.h>
#include <wtf/Scope.h>
#include <wtf/Condition.h>
#include <wtf/HexNumber.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RunLoop.h>
#include <wtf/SetForScope.h>
#include <wtf/text/MakeString.h>
#include <wtf/threads/BinarySemaphore.h>
#include <wtf/Threading.h>

// ANGLE's EGL and GL entry points for the direct presentation
// (EGL_ANGLE_device_vulkan, EGL_ANGLE_vulkan_image, GL_ANGLE_vulkan_image)
// and its Vulkan side (port/angle/vulkan_present.cpp).
extern "C" {
EGLBoolean EGLAPIENTRY eglQueryDisplayAttribEXT(EGLDisplay, EGLint, EGLAttrib*);
EGLBoolean EGLAPIENTRY eglQueryDeviceAttribEXT(EGLDeviceEXT, EGLint, EGLAttrib*);
EGLImageKHR EGLAPIENTRY eglCreateImageKHR(EGLDisplay, EGLContext, EGLenum, EGLClientBuffer, const EGLint*);
EGLBoolean EGLAPIENTRY eglDestroyImageKHR(EGLDisplay, EGLImageKHR);
void EGLAPIENTRY eglLockVulkanQueueANGLE(EGLDisplay);
void EGLAPIENTRY eglUnlockVulkanQueueANGLE(EGLDisplay);
void GL_APIENTRY glEGLImageTargetTexture2DOES(GLenum, GLeglImageOES);
void GL_APIENTRY glAcquireTexturesANGLE(GLuint, const GLuint*, const GLenum*);
void GL_APIENTRY glReleaseTexturesANGLE(GLuint, const GLuint*, GLenum*);
void* mlxVulkanPresenterCreate(void* physicalDevice, void* device, void* queue, uint32_t family);
void mlxVulkanPresenterDestroy(void*);
void mlxVulkanPresenterAbandon(void*);
bool mlxVulkanPresenterMakeImage(void*, int width, int height, void** image, const void** info);
int mlxVulkanPresenterCopy(void*, uint32_t glLayout, uint32_t* layoutAfter, uint32_t* pixels, int width, int height, int stride, const int* rectangles, int rectangleCount, bool wait, void (*lock)(void*), void (*unlock)(void*), void*);
int mlxVulkanPresenterFinish(void*);
}

namespace WebCore {

// ---------------------------------------------------------------------------
// The frame chain's time line

// MLX_TRACE_COMPOSITOR=2 (or more): every step of the chain from the
// display's tick to the frame handed to the window on standard error, a
// line each, "chain MS WHO WHAT": the monotonic clock's milliseconds, the
// thread (main, compositor, link: the frame clock's, scroll, paint: a
// worker, window: the embedder's take), and what began or ended there
// (projects/webkit/PORT.md, "The frame chain"). Who waits for whom is read
// from it: tools/voyager_chain.py.
bool mlxTracesChain()
{
    static bool traces = [] {
        const char* variable = getenv("MLX_TRACE_COMPOSITOR");
        return variable && atoi(variable) >= 2;
    }();
    return traces;
}

void mlxSayOfChain(const char* who, const char* format, ...)
{
    char text[200];
    va_list arguments;
    va_start(arguments, format);
    vsnprintf(text, sizeof(text), format, arguments);
    va_end(arguments);
    fprintf(stderr, "chain %.3f %s %s\n", MonotonicTime::now().secondsSinceEpoch().milliseconds(), who, text);
}

#define MLX_CHAIN(who, ...) do { if (mlxTracesChain()) [[unlikely]] mlxSayOfChain(who, __VA_ARGS__); } while (0)

// MLX_FRAME_CHAIN=serial: the chain as it was, one step after the other (an
// update waits for the frame of the one before to be composed, then for
// the next tick), to compare with.
bool mlxChainIsSerial()
{
    static bool serial = [] {
        const char* variable = getenv("MLX_FRAME_CHAIN");
        return variable && !strcmp(variable, "serial");
    }();
    return serial;
}

// (The test's wheel, MLX_TEST_WHEEL, calls a host from a thread of its own:
// not one that is going.)
static Lock s_testWheelLock;

// ---------------------------------------------------------------------------
// The frame clock

// Who ticks with the display: FIRED, on the display link's thread,
// answers whether it still wants ticks.
class MlxDisplayLinkObserver {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxDisplayLinkObserver);
public:
    explicit MlxDisplayLinkObserver(Function<bool(MonotonicTime)>&& fired)
        : m_fired(WTF::move(fired))
    {
    }
    bool fire(MonotonicTime now) { return m_fired(now); }

private:
    Function<bool(MonotonicTime)> m_fired;
};

class MlxDisplayLink {
public:
    static MlxDisplayLink& singleton()
    {
        static NeverDestroyed<MlxDisplayLink> link;
        return link;
    }

    // The display's rate: 60 frames a second (MLX_REFRESH_RATE, 1 to 240,
    // sets it) until std.ui.host reports the output's.
    static unsigned framesPerSecond()
    {
        static unsigned rate = [] {
            if (const char* variable = getenv("MLX_REFRESH_RATE")) {
                int value = atoi(variable);
                if (value >= 1 && value <= 240)
                    return static_cast<unsigned>(value);
            }
            return 60u;
        }();
        return rate;
    }

    void add(MlxDisplayLinkObserver& observer)
    {
        Locker locker { m_lock };
        m_observers.add(&observer, 0);
    }

    // (Waits for a tick that is firing OBSERVER to end.)
    void remove(MlxDisplayLinkObserver& observer)
    {
        Locker firing { m_firingLock };
        Locker locker { m_lock };
        m_observers.remove(&observer);
    }

    // OBSERVER wants ticks again.
    void wake(MlxDisplayLinkObserver& observer)
    {
        Locker locker { m_lock };
        auto found = m_observers.find(&observer);
        if (found == m_observers.end())
            return;
        found->value++;
        if (!m_thread) {
            m_thread = Thread::create("MlxDisplayLink"_s, [this] { run(); });
            return;
        }
        m_condition.notifyAll();
    }

private:
    friend class NeverDestroyed<MlxDisplayLink>;
    MlxDisplayLink() = default;

    bool anyWantsTicks() WTF_REQUIRES_LOCK(m_lock)
    {
        for (auto& entry : m_observers) {
            if (entry.value)
                return true;
        }
        return false;
    }

    void run()
    {
        Seconds interval = 1_s / framesPerSecond();
        MonotonicTime next = MonotonicTime::now();
        while (true) {
            {
                // (Idle until somebody wants ticks; the first one is then
                // at once, when the last was a frame ago.)
                Locker locker { m_lock };
                while (!anyWantsTicks())
                    m_condition.wait(m_lock);
            }
            // The tick: at the display's cadence, again in step after a
            // tick missed by more than a frame.
            auto now = MonotonicTime::now();
            if (now < next) {
                sleep(next - now);
                now = MonotonicTime::now();
            }
            next = next + interval;
            if (next < now)
                next = now + interval;
            // Whoever wants ticks by now has this one. (Taken before the
            // sleep, one that asked during it waited for the tick after:
            // a script's animation, whose update, frame and next update
            // each ask when the one before is done, ran at a third of the
            // display's rate.)
            Vector<std::pair<MlxDisplayLinkObserver*, unsigned>> due;
            {
                Locker locker { m_lock };
                for (auto& entry : m_observers) {
                    if (entry.value)
                        due.append({ entry.key, entry.value });
                }
            }
            Locker firing { m_firingLock };
            for (auto& [observer, generation] : due) {
                {
                    Locker locker { m_lock };
                    if (!m_observers.contains(observer))
                        continue;
                }
                bool wanted = observer->fire(now);
                if (wanted)
                    continue;
                // (Idle, unless woken while it fired.)
                Locker locker { m_lock };
                auto found = m_observers.find(observer);
                if (found != m_observers.end() && found->value == generation)
                    found->value = 0;
            }
        }
    }

    Lock m_firingLock;
    Lock m_lock;
    Condition m_condition;
    // Each observer and its wake count (0: no ticks wanted).
    HashMap<MlxDisplayLinkObserver*, unsigned> m_observers WTF_GUARDED_BY_LOCK(m_lock);
    RefPtr<Thread> m_thread;
};

// requestAnimationFrame and the rendering update on the frame clock:
// WebCore's RenderingUpdateScheduler asks this monitor for the next
// refresh, which comes on the display link's tick and is delivered on
// the main thread.
class MlxDisplayRefreshMonitor final : public DisplayRefreshMonitor {
public:
    static Ref<MlxDisplayRefreshMonitor> create(PlatformDisplayID displayID)
    {
        return adoptRef(*new MlxDisplayRefreshMonitor(displayID));
    }

    ~MlxDisplayRefreshMonitor()
    {
        MlxDisplayLink::singleton().remove(m_observer);
    }

private:
    explicit MlxDisplayRefreshMonitor(PlatformDisplayID displayID)
        : DisplayRefreshMonitor(displayID)
        , m_observer([this](MonotonicTime) { return tick(); })
    {
        // As WebDisplayRefreshMonitor: one tick more after the last asked
        // for. A client that wants fewer frames than the others (30 a
        // second) lets the tick between its own pass, and without another
        // it would wait for ever, scheduled, for its next update.
        {
            Locker locker { lock() };
            setMaxUnscheduledFireCount(1);
        }
        MlxDisplayLink::singleton().add(m_observer);
    }

    bool tick()
    {
        if (!m_running.load())
            return false;
        m_updateIndex = (m_updateIndex + 1) % MlxDisplayLink::framesPerSecond();
        displayLinkFired({ m_updateIndex, MlxDisplayLink::framesPerSecond() });
        return m_running.load();
    }

    // On a display faster than the page's updates (60 a second) only the
    // ticks they come with are passed on, every other one at 120: any other
    // would use up the request, and the monitor's count of ticks nobody
    // asked for, without an update of it; then the clock stops with the
    // page still waiting, and no animation frame ever comes again. A tick
    // that finds the main thread still in the refresh of the one before (an
    // update that takes longer than a frame of the display's) is not lost,
    // as DisplayRefreshMonitor would have it: if the next refresh is asked
    // for when that one ends, it is late, and comes then (refreshLate), not
    // at the tick after. However many ticks passed, one refresh: never more
    // refreshes than ticks. (Asked for before the tick or after: most pages
    // call requestAnimationFrame at the end of a callback that takes its
    // time.)
    void displayLinkFired(const DisplayUpdate& update) final
    {
        if (!update.relevantForUpdateFrequency(m_preferredFramesPerSecond.load()))
            return;
        {
            Locker locker { lock() };
            if (!isPreviousFrameDone() && !mlxChainIsSerial()) {
                m_kept = update;
                MLX_CHAIN("link", "tick: the main thread is in the refresh before, this one is kept");
            } else {
                // (A tick kept until now is this one's past: its refresh
                // would be a second one in the same frame.)
                m_kept = std::nullopt;
                MLX_CHAIN("link", "tick%s", isScheduled() ? ": refresh sent to the main thread" : " (no refresh asked for)");
            }
        }
        DisplayRefreshMonitor::displayLinkFired(update);
    }

    void adjustPreferredFramesPerSecond(FramesPerSecond framesPerSecond) final
    {
        m_preferredFramesPerSecond = framesPerSecond;
    }

    // The refresh of a tick kept, once the main thread is through with the
    // one before. A task of its own for the main thread: the window's turn
    // is between the two, with the frame of the update just made and the
    // input that came during it.
    void refreshLate()
    {
        std::optional<DisplayUpdate> late;
        {
            Locker locker { lock() };
            late = std::exchange(m_kept, std::nullopt);
            if (!late || !isScheduled() || !isPreviousFrameDone())
                return;
            setIsScheduled(false);
            setIsPreviousFrameDone(false);
        }
        MLX_CHAIN("main", "refresh of a tick that passed meanwhile: next");
        dispatchDisplayDidRefresh(*late);
    }

    bool startNotificationMechanism() final
    {
        m_running = true;
        MlxDisplayLink::singleton().wake(m_observer);
        return true;
    }

    void stopNotificationMechanism() final { m_running = false; }

    std::optional<FramesPerSecond> displayNominalFramesPerSecond() final { return MlxDisplayLink::framesPerSecond(); }

    void dispatchDisplayDidRefresh(const DisplayUpdate& update) final
    {
        RunLoop::mainSingleton().dispatch([protectedThis = Ref { *this }, update] {
            MLX_CHAIN("main", "refresh begins");
            protectedThis->displayDidRefresh(update);
            protectedThis->refreshLate();
        });
    }

    MlxDisplayLinkObserver m_observer;
    std::atomic<bool> m_running { false };
    unsigned m_updateIndex { 0 };
    // The most frames a second a client wants (the main thread's to set).
    std::atomic<FramesPerSecond> m_preferredFramesPerSecond { FullSpeedFramesPerSecond };
    // The tick kept for a late refresh. (Under lock().)
    std::optional<DisplayUpdate> m_kept;
};

// ---------------------------------------------------------------------------
// Asynchronous scrolling

// Where SCROLLER is within its end, if it stands beyond that by a pixel and
// more (not by what two roundings of one size differ by).
static std::optional<FloatPoint> withinEnd(const ScrollingTreeScrollingNode& scroller)
{
    auto within = ScrollableArea::scrollPositionFromOffset(scroller.clampedCurrentScrollOffset(), toFloatSize(scroller.scrollOrigin()));
    auto beyond = scroller.currentScrollPosition() - within;
    if (std::abs(beyond.width()) < 1 && std::abs(beyond.height()) < 1)
        return std::nullopt;
    return within;
}

// Whether a scroller of NODE's part of the tree stands beyond its end; and
// each that does brought back to it, on the main thread, which hears of it
// (after the scrolls that were still on their way to it: applyScrollUpdate).
// The tree's lock is held.
static bool standsBeyondEnd(const ScrollingTreeNode& node)
{
    if (auto* scroller = dynamicDowncast<ScrollingTreeScrollingNode>(node); scroller && withinEnd(*scroller))
        return true;
    return std::ranges::any_of(node.children(), [](auto& child) { return standsBeyondEnd(child.get()); });
}

static void bringWithinEnd(ScrollingTreeNode& node)
{
    if (auto* scroller = dynamicDowncast<ScrollingTreeScrollingNode>(node)) {
        if (auto within = withinEnd(*scroller)) {
            MLX_CHAIN("main", "scrolled beyond the new end meanwhile: from %.0f back to %.0f", scroller->currentScrollPosition().y(), within->y());
            scroller->scrollTo(*within);
        }
    }
    for (auto& child : node.children())
        bringWithinEnd(child.get());
}

class MlxScrollingCoordinator final : public ThreadedScrollingCoordinator {
public:
    static Ref<MlxScrollingCoordinator> create(Page& page)
    {
        return adoptRef(*new MlxScrollingCoordinator(page));
    }

private:
    explicit MlxScrollingCoordinator(Page& page)
        : ThreadedScrollingCoordinator(&page)
    {
        setScrollingTree(ScrollingTreeCoordinated::create(*this));
    }

    void didCompletePlatformRenderingUpdate() final
    {
        if (auto* tree = scrollingTree())
            downcast<ScrollingTreeCoordinated>(*tree).didCompletePlatformRenderingUpdate();
    }

    // The page, a frame or a box became shorter (or its window higher), and
    // the scrolling thread went on scrolling meanwhile, by the size that it
    // knew, over what is now the end. The main thread kept its own position
    // within the new size, before it heard of that, and the tree takes a
    // new size without a look at where it stands: nobody would bring the
    // page back. It stood beyond its end, bare, and what is fixed in it out
    // of the window (that is placed within the page), until the wheel was
    // turned back: a list that takes away the mark of its loading under the
    // wheel did it. (requestComposition hands no position over in the
    // moment between.)
    void commitTreeStateIfNeeded() final
    {
        ThreadedScrollingCoordinator::commitTreeStateIfNeeded();
        RefPtr tree = scrollingTree();
        if (!tree)
            return;
        Locker locker { tree->treeLock() };
        if (RefPtr root = tree->rootNode())
            bringWithinEnd(*root);
    }

    // A scroll that the scrolling thread animates has begun (a script's
    // smooth scrollTo, a key's): a step of it at every tick of the frame
    // clock, which rests while nothing asks it for a frame. (WebKit2 has its
    // display link started here. The rendering updates that the coordinator
    // asks for change nothing before the first step, so they asked for no
    // frame: such a scroll stood still for as long as it was to take and
    // then jumped to its end.)
    void hasNodeWithAnimatedScrollChanged(bool hasNodeWithAnimatedScroll) final
    {
        ThreadedScrollingCoordinator::hasNodeWithAnimatedScrollChanged(hasNodeWithAnimatedScroll);
        if (RefPtr page = this->page(); page && hasNodeWithAnimatedScroll)
            MlxLayerTreeHost::scrollAnimationBegins(*page);
    }
};

// The scrollbars of an asynchronously scrolled area (WebKit2's
// ScrollbarsControllerCoordinated, for the port's single process): drawn
// by the scrolling thread (ScrollerCoordinated, the port's
// ScrollerCoordinatedMlx.cpp) instead of into their layers on the main
// thread, so that a scroll paints nothing there; their state (enabled,
// hovered and pressed parts, opacity, colour, direction, width) handed to
// the scrolling tree. Custom and mock scrollbars are still painted. (On
// WebCore's own ScrollbarsController, as the port's other scrollable
// areas: ScrollbarsControllerGeneric, GTK's and WPE's, defines
// ScrollbarsController::create where ScrollbarsController.cpp does for a
// port without PLATFORM().)
class MlxScrollbarsController final : public ScrollbarsController {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxScrollbarsController);
public:
    MlxScrollbarsController(ScrollableArea& area, ScrollingCoordinator* coordinator)
        : ScrollbarsController(area)
        , m_coordinator(ThreadSafeWeakPtr<ScrollingCoordinator>(coordinator))
    {
        if (RefPtr scrollingCoordinator = m_coordinator.get())
            scrollingCoordinator->setScrollbarWidth(area, area.scrollbarWidthStyle());
    }

private:
    bool isScrollbarsControllerCoordinated() const final { return true; }
    bool shouldDrawIntoScrollbarLayer(Scrollbar& scrollbar) const final { return scrollbar.isCustomScrollbar() || scrollbar.isMockScrollbar(); }

    void updateScrollbarEnabledState(Scrollbar& scrollbar) final
    {
        if (RefPtr coordinator = m_coordinator.get())
            coordinator->setScrollbarEnabled(scrollbar);
    }
    void scrollbarLayoutDirectionChanged(UserInterfaceLayoutDirection direction) final
    {
        if (RefPtr coordinator = m_coordinator.get())
            coordinator->setScrollbarLayoutDirection(protect(scrollableArea()), direction);
    }
    void updateScrollbarStyle() final
    {
        auto& theme = ScrollbarTheme::theme();
        if (theme.isMockTheme())
            return;
        // (The styles' thicknesses differ: the frames set again, laid out
        // again.)
        updateScrollbarsThickness();
        protect(scrollableArea())->scrollbarStyleChanged(theme.usesOverlayScrollbars() ? ScrollbarStyle::Overlay : ScrollbarStyle::AlwaysVisible, true);
    }
    void scrollbarOpacityChanged() final
    {
        if (RefPtr coordinator = m_coordinator.get())
            coordinator->setScrollbarOpacity(protect(scrollableArea()));
    }
    void hoveredPartChanged(Scrollbar&) final
    {
        if (RefPtr coordinator = m_coordinator.get())
            coordinator->setHoveredAndPressedScrollbarParts(protect(scrollableArea()));
    }
    void pressedPartChanged(Scrollbar&) final
    {
        if (RefPtr coordinator = m_coordinator.get())
            coordinator->setHoveredAndPressedScrollbarParts(protect(scrollableArea()));
    }
    void scrollbarColorChanged(std::optional<ScrollbarColor> color) final
    {
        if (RefPtr coordinator = m_coordinator.get())
            coordinator->setScrollbarColor(protect(scrollableArea()), color);
    }

    ThreadSafeWeakPtr<ScrollingCoordinator> m_coordinator;
};

void MlxLayerTreeHost::ensureScrollbarsController(Page& page, ScrollableArea& area)
{
    auto* current = area.existingScrollbarsController();
    if (area.usesCompositedScrolling()) {
        if (!current || !current->isScrollbarsControllerCoordinated())
            area.setScrollbarsController(makeUnique<MlxScrollbarsController>(area, page.scrollingCoordinator()));
    } else if (!current || current->isScrollbarsControllerCoordinated())
        area.setScrollbarsController(ScrollbarsController::create(area));
}

// ---------------------------------------------------------------------------
// The GPU's compositor (ThreadedCompositor's TextureMapper path, WPE's)

static std::atomic<bool> s_gpuCompositingAllowed { true };

void MlxLayerTreeHost::setGPUCompositingAllowed(bool allowed)
{
    s_gpuCompositingAllowed = allowed;
}

// Whether a host is to compose on the GPU, and why (compositingReason):
// MLX_COMPOSITING=cpu, or the embedder's setGPUCompositingAllowed(false),
// the CPU; MLX_COMPOSITING=card, the card's compute kernels (MlxCardCanvas.h,
// which are tried wherever this says no but for the two before); a GPU given
// up (its trial wrong, its device lost), the CPU until it is back; without a
// Vulkan device (no ANGLE display), the CPU; otherwise the GPU, on any Vulkan
// device, software ones (lavapipe, llvmpipe, SwiftShader) included: the
// reason names the device and its type.
static bool gpuCompositingWanted(String& reason)
{
    const char* mode = getenv("MLX_COMPOSITING");
    if (mode && !strcmp(mode, "cpu")) {
        reason = "MLX_COMPOSITING=cpu"_s;
        return false;
    }
    if (!s_gpuCompositingAllowed.load()) {
        reason = "the embedder's choice"_s;
        return false;
    }
    if (mode && !strcmp(mode, "card")) {
        reason = "MLX_COMPOSITING=card"_s;
        return false;
    }
    if (const char* givenUp = mlxGPUGivenUp()) {
        reason = makeString("the GPU is given up: "_s, String::fromUTF8(givenUp));
        return false;
    }
    if (!mlxANGLEDisplay()) {
        reason = "no Vulkan device"_s;
        return false;
    }
    const char* device = "";
    bool software = mlxANGLEDeviceIsCPU(&device);
    reason = makeString("Vulkan device "_s, String::fromLatin1(device), software ? " (a CPU's)"_s : ""_s);
    return true;
}

// The device's trial (MlxGPUTrial.h), once for each display, in the current
// context: whether it draws the trial's picture. On every device but a
// CPU's, whose drivers draw every page of the tests (MLX_COMPOSITOR_TRIAL=1:
// there too, =0: nowhere). A context that came up with an error is refused
// on any: nothing can be asked of it. (DREWWRONG: MlxGPUTrial::run's.)
static bool gpuPassesTrial(char* why, size_t size, bool& drewWrong)
{
    static Lock lock;
    static void* passed WTF_GUARDED_BY_LOCK(lock) { nullptr };
    Locker locker { lock };
    drewWrong = false;
    const char* mode = getenv("MLX_COMPOSITOR_TRIAL");
    if (passed == mlxANGLEDisplay() || (mode ? !strcmp(mode, "0") : mlxANGLEDeviceIsCPU())) {
        GLenum error = glGetError();
        if (error == GL_NO_ERROR)
            return true;
        snprintf(why, size, error == GL_CONTEXT_LOST_KHR ? "its device was lost" : "the compositor's context did not come up (GL error 0x%04x)", error);
        return false;
    }
    char found[96];
    if (!MlxGPUTrial::run(found, sizeof(found), true, &drewWrong)) {
        snprintf(why, size, "its trial picture failed: %s", found);
        return false;
    }
    passed = mlxANGLEDisplay();
    if (getenv("MLX_TRACE_COMPOSITOR"))
        fprintf(stderr, "compositor: the GPU's trial picture is right\n");
    return true;
}

// A GL error in words for a person.
static ASCIILiteral errorInWords(GLenum error)
{
    switch (error) {
    case GL_OUT_OF_MEMORY:
        return "out of memory"_s;
    case GL_INVALID_ENUM:
    case GL_INVALID_VALUE:
    case GL_INVALID_OPERATION:
    case GL_INVALID_FRAMEBUFFER_OPERATION:
        return "a call the driver refused"_s;
    default:
        return "an error"_s;
    }
}

// A frame on its way into one of the window's buffers (fetchFrame). The state
// leaves OnItsWay once, under the lock, so that whoever waits for that waits
// for what is told of it too. The rest is the main thread's before and after,
// the compositor thread's meanwhile.
struct MlxLayerTreeHost::Fetch : ThreadSafeRefCounted<MlxLayerTreeHost::Fetch> {
    enum class State : uint8_t { OnItsWay, There, Refused };
    std::atomic<State> state { State::OnItsWay };
    Lock lock;
    Condition settled;
    uint32_t* pixels { nullptr };
    int stride { 0 };
    IntSize size;
    MonotonicTime asked;
    // From the asking until it was there, and how much of that the main
    // thread waited.
    Seconds took;
    Seconds held;
    // What the frame changed since the one the window drew before.
    Vector<IntRect> damage;

    // There, or refused; TOLD is called before anybody who waits goes on.
    void settle(State now, NOESCAPE const Function<void()>& told)
    {
        Locker locker { lock };
        took = MonotonicTime::now() - asked;
        state = now;
        if (told)
            told();
        settled.notifyAll();
    }

    void wait()
    {
        Locker locker { lock };
        while (state.load() == State::OnItsWay)
            settled.wait(lock);
    }

    // Whether it is settled before UNTIL.
    bool waitUntil(MonotonicTime until)
    {
        Locker locker { lock };
        while (state.load() == State::OnItsWay) {
            if (!settled.waitUntil(lock, until))
                break;
        }
        return state.load() != State::OnItsWay;
    }
};

// The compositor thread's GL context (ANGLE's, surfaceless, sharing its
// textures with the display's sharing context as every compositor's
// does: BitmapTexturePool's are the process's), WebKit's TextureMapper on
// it, and the framebuffer the frames are composed in: a colour texture of
// the view's size, with depth and stencil (TextureMapper's clips and 3D).
// Frames are composed with their Y axis flipped, so the framebuffer's rows
// read back top down, as the raster frame's.
struct MlxLayerTreeHost::GPUCompositor {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(GPUCompositor);
public:
    std::unique_ptr<GLContext> context;
    std::unique_ptr<TextureMapper> textureMapper;
    GLuint framebuffer { 0 };
    GLuint color { 0 };
    GLuint depthStencil { 0 };
    IntSize size;
    Vector<uint32_t> rows;
    // The direct presentation (port/angle/vulkan_present.cpp): the frame a
    // VkImage of the port's on ANGLE's device, copied on ANGLE's queue into
    // the window's buffer imported as host memory. Null when the device
    // cannot (or MLX_COMPOSITOR_PRESENT=read).
    void* presenter { nullptr };
    EGLDisplay eglDisplay { EGL_NO_DISPLAY };
    EGLImageKHR presentImage { EGL_NO_IMAGE_KHR };
    // The copy into the window's buffer that nobody waited for yet but the
    // thread that says when it is there (startFetch): until then nothing is
    // asked of the presenter, nor is what it copies from let go.
    RefPtr<Fetch> fetch;
    // GL's error of the frame that is not to be shown (holds); none when
    // that is because the GPU is given up.
    GLenum error { GL_NO_ERROR };
    // How many there are.
    static inline std::atomic<unsigned> s_count { 0 };

    GPUCompositor() { ++s_count; }

    static std::unique_ptr<GPUCompositor> create(bool present)
    {
        auto& display = PlatformDisplay::sharedDisplay();
        auto context = GLContext::create(display.glDisplay(), GLContext::Target::Surfaceless, display.sharingGLContext());
        if (!context || !context->makeContextCurrent()) {
            // (While other pages are composed there, it is this one alone
            // that has no room.)
            if (!s_count.load())
                mlxGiveUpGPU("no GL context on ANGLE's display");
            return nullptr;
        }
        char why[128];
        bool drewWrong = false;
        if (!gpuPassesTrial(why, sizeof(why), drewWrong)) {
            mlxGiveUpGPU(why, drewWrong ? MlxGPUReturn::Never : MlxGPUReturn::Later);
            return nullptr;
        }
        auto compositor = makeUnique<GPUCompositor>();
        compositor->context = WTF::move(context);
        compositor->textureMapper = TextureMapper::create();
        // (Reads asynchronous on GLES 3, as ANGLE's contexts are, unless
        // MLX_COMPOSITOR_READ=sync.)
        auto* version = reinterpret_cast<const char*>(glGetString(GL_VERSION));
        const char* readMode = getenv("MLX_COMPOSITOR_READ");
        compositor->asynchronous = version && strstr(version, "OpenGL ES 3") && !(readMode && !strcmp(readMode, "sync"));
        // (Presented directly on a GPU, unless MLX_COMPOSITOR_PRESENT=read;
        // on a CPU's device only with MLX_COMPOSITOR_PRESENT=gpu: there
        // the copy is the processor's too, and the take waits for the
        // frame's drawing, which the asynchronous read leaves to the
        // device's threads: on lavapipe a frame of the animation page took
        // 5.6 ms of the main thread presented, 2.4 ms read back.)
        const char* presentMode = getenv("MLX_COMPOSITOR_PRESENT");
        bool presentWanted = presentMode && !presentWaits() ? !strcmp(presentMode, "gpu") : !mlxANGLEDeviceIsCPU();
        if (present && presentWanted)
            compositor->startPresenter(display.eglDisplay());
        else if (present && getenv("MLX_TRACE_COMPOSITOR"))
            fprintf(stderr, "compositor: frames read back (%s)\n", presentMode ? "MLX_COMPOSITOR_PRESENT" : "a CPU's Vulkan device: MLX_COMPOSITOR_PRESENT=gpu presents directly");
        if (getenv("MLX_TRACE_COMPOSITOR"))
            fprintf(stderr, "compositor on the GPU: %s (%s, %s)\n", reinterpret_cast<const char*>(glGetString(GL_RENDERER)), version ? version : "", compositor->presenter ? "frames copied into the window's buffer on the GPU" : compositor->asynchronous ? "asynchronous reads" : "synchronous reads");
        return compositor;
    }

    // MLX_COMPOSITOR_PRESENT=wait: a frame presented is waited for by the
    // window's draw (presentFrame), none fetched ahead of it (fetchFrame).
    static bool presentWaits()
    {
        const char* mode = getenv("MLX_COMPOSITOR_PRESENT");
        return mode && !strcmp(mode, "wait");
    }

    // The presenter on ANGLE's VkDevice (its handles from EGL's device),
    // when ANGLE has EGL_ANGLE_vulkan_image and GL_ANGLE_vulkan_image and
    // the device imports host memory.
    void startPresenter(EGLDisplay display)
    {
        const char* reason = startPresenterOn(display);
        if (getenv("MLX_TRACE_COMPOSITOR") && reason)
            fprintf(stderr, "compositor: frames read back (%s)\n", reason);
    }

    // Why there is no presenter, or null.
    const char* startPresenterOn(EGLDisplay display)
    {
        const char* eglExtensions = eglQueryString(display, EGL_EXTENSIONS);
        const char* glExtensions = reinterpret_cast<const char*>(glGetString(GL_EXTENSIONS));
        if (!eglExtensions || !strstr(eglExtensions, "EGL_ANGLE_vulkan_image"))
            return "no EGL_ANGLE_vulkan_image";
        if (!glExtensions || !strstr(glExtensions, "GL_ANGLE_vulkan_image"))
            return "no GL_ANGLE_vulkan_image";
        EGLAttrib device = 0;
        EGLAttrib physicalDevice = 0;
        EGLAttrib vulkanDevice = 0;
        EGLAttrib queue = 0;
        EGLAttrib family = 0;
        if (!eglQueryDisplayAttribEXT(display, EGL_DEVICE_EXT, &device) || !device)
            return "no EGL device";
        auto eglDevice = reinterpret_cast<EGLDeviceEXT>(device);
        if (!eglQueryDeviceAttribEXT(eglDevice, EGL_VULKAN_PHYSICAL_DEVICE_ANGLE, &physicalDevice) || !eglQueryDeviceAttribEXT(eglDevice, EGL_VULKAN_DEVICE_ANGLE, &vulkanDevice)
            || !eglQueryDeviceAttribEXT(eglDevice, EGL_VULKAN_QUEUE_ANGLE, &queue) || !eglQueryDeviceAttribEXT(eglDevice, EGL_VULKAN_QUEUE_FAMILIY_INDEX_ANGLE, &family))
            return "no Vulkan handles of ANGLE's EGL device";
        presenter = mlxVulkanPresenterCreate(reinterpret_cast<void*>(physicalDevice), reinterpret_cast<void*>(vulkanDevice), reinterpret_cast<void*>(queue), static_cast<uint32_t>(family));
        if (!presenter)
            return "the Vulkan device imports no host memory";
        eglDisplay = display;
        return nullptr;
    }

    void stopPresenter()
    {
        if (presentImage != EGL_NO_IMAGE_KHR)
            eglDestroyImageKHR(eglDisplay, presentImage);
        presentImage = EGL_NO_IMAGE_KHR;
        mlxVulkanPresenterDestroy(presenter);
        presenter = nullptr;
    }

    // Whether what was drawn and read up to here is to be shown: its
    // context is not lost, and on our own driver no call failed either. (A
    // command that driver refuses leaves something out of the picture, and
    // an error of GL's is all that says so; other drivers' errors stay
    // what they were here, unseen.) A lost context is the GPU given up; an
    // error is this page's alone (ERROR; goOnAfterGPU), and what it left out
    // stays out of every frame after it: from then on nothing holds.
    bool holds()
    {
        if (error != GL_NO_ERROR)
            return false;
        GLenum found = mlxTakeGLError(false);
        if (found == GL_NO_ERROR || (found != GL_CONTEXT_LOST_KHR && !mlxGPUDriverIsOurs()))
            return true;
        if (found == GL_CONTEXT_LOST_KHR)
            mlxGiveUpGPU("its device was lost");
        else
            error = found;
        return false;
    }

    // REGION as the rectangles the card copies, no pixel in two of them (a
    // scrolled page's frames each damage all of it: copied as it came, their
    // damage was up to twice the window). The card copies a row at a time,
    // so a row more costs a packet: the bounds are copied where that is
    // less in all, a row counted as 2 KB (an estimate, not measured on the
    // card), and where the pieces are more than a copy takes.
    static Vector<IntRect> piecesToCopy(const SkRegion& region)
    {
        constexpr uint64_t rowBytes = 2048;
        constexpr size_t mostPieces = 32;
        Vector<IntRect> pieces;
        uint64_t cost = 0;
        for (SkRegion::Iterator piece(region); !piece.done(); piece.next()) {
            const auto& rect = piece.rect();
            pieces.append(IntRect(rect.x(), rect.y(), rect.width(), rect.height()));
            cost += rect.height() * (rect.width() * 4ull + rowBytes);
        }
        auto bounds = region.getBounds();
        if (pieces.size() > mostPieces || (pieces.size() > 1 && cost >= bounds.height() * (bounds.width() * 4ull + rowBytes)))
            pieces = { IntRect(bounds.x(), bounds.y(), bounds.width(), bounds.height()) };
        return pieces;
    }

    // Whether a frame is on its way into the window's buffer still.
    bool fetches() const { return fetch && fetch->state.load() == Fetch::State::OnItsWay; }

    // It is there from here on, or refused. (Not with a lock held that the
    // thread waiting for it takes: m_stateLock.)
    void landFetch()
    {
        if (auto one = std::exchange(fetch, nullptr))
            one->wait();
    }

    // The frame's WIDTH x HEIGHT top left into PIXELS (STRIDE words a row:
    // the window's buffer) by the GPU, of it only RECTS when there are any
    // (within the frame; PIXELS holds the rest); false when it cannot (the
    // caller reads it instead, if the frame holds). Without WAIT it is on its
    // way when this returns (mlxVulkanPresenterFinish). No other is.
    bool present(uint32_t* pixels, int width, int height, int stride, const Vector<IntRect>& rects, bool wait = true)
    {
        if (!presenter || presentImage == EGL_NO_IMAGE_KHR || !color)
            return false;
        static bool trace = getenv("MLX_TRACE_COMPOSITOR");
        auto t0 = MonotonicTime::now();
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        GLenum layout = GL_NONE;
        // (The frame's last work is submitted here, and so is refused here.)
        glReleaseTexturesANGLE(1, &color, &layout);
        if (!holds())
            return false;
        auto t1 = MonotonicTime::now();
        uint32_t after = layout;
        auto lock = [](void* display) { eglLockVulkanQueueANGLE(static_cast<EGLDisplay>(display)); };
        auto unlock = [](void* display) { eglUnlockVulkanQueueANGLE(static_cast<EGLDisplay>(display)); };
        width = std::min(width, size.width());
        height = std::min(height, size.height());
        Vector<int, 128> rectangles;
        for (auto& rect : rects)
            rectangles.appendList({ rect.x(), rect.y(), rect.width(), rect.height() });
        int copied = mlxVulkanPresenterCopy(presenter, layout, &after, pixels, width, height, stride, rectangles.span().data(), static_cast<int>(rectangles.size() / 4), wait, lock, unlock, eglDisplay);
        auto t2 = MonotonicTime::now();
        GLenum acquired = after;
        glAcquireTexturesANGLE(1, &color, &acquired);
        if (copied == -2 && mlxGPUDriverIsOurs())
            error = GL_OUT_OF_MEMORY;
        else if (copied == -1)
            mlxGiveUpGPU("its device was lost, or did not end the copy of a frame");
        if (trace)
            fprintf(stderr, "compositor present: release %.1f copy %.1f acquire %.1f ms\n", (t1 - t0).milliseconds(), (t2 - t1).milliseconds(), (MonotonicTime::now() - t2).milliseconds());
        if (copied > 0) {
            uint64_t bytes = 0;
            for (size_t k = 0; k + 3 < rectangles.size(); k += 4)
                bytes += static_cast<uint64_t>(rectangles[k + 2]) * rectangles[k + 3] * 4;
            MlxLayerTreeHost::notePresented(t1 - t0, wait ? t2 - t1 : 0_s, rectangles.isEmpty() ? static_cast<uint64_t>(width) * height * 4 : bytes);
        }
        return copied > 0;
    }

    ~GPUCompositor()
    {
        --s_count;
        landFetch();
        // (A lost context lets go of nothing: its objects went with the
        // device.)
        if (!context->makeContextCurrent() || mlxTakeGLError() == GL_CONTEXT_LOST_KHR) {
            mlxVulkanPresenterAbandon(presenter);
            return;
        }
        textureMapper = nullptr;
        deleteTarget();
        if (presenter)
            stopPresenter();
        for (auto& read : reads) {
            if (read.fence)
                glDeleteSync(read.fence);
            if (read.buffer)
                glDeleteBuffers(1, &read.buffer);
        }
    }

    void deleteTarget()
    {
        landFetch();
        if (framebuffer)
            glDeleteFramebuffers(1, &framebuffer);
        if (color)
            glDeleteTextures(1, &color);
        if (depthStencil)
            glDeleteRenderbuffers(1, &depthStencil);
        if (presentImage != EGL_NO_IMAGE_KHR) {
            eglDestroyImageKHR(eglDisplay, presentImage);
            // (ANGLE's work on the image done before the presenter frees
            // it: a tab closed freed it under lavapipe's draws of it.)
            glFinish();
        }
        presentImage = EGL_NO_IMAGE_KHR;
        framebuffer = color = depthStencil = 0;
        size = { };
    }

    // The framebuffer of WANTED's size, bound; true when made anew (what
    // it holds is not the last frame).
    bool ensureTarget(const IntSize& wanted)
    {
        if (framebuffer && wanted == size) {
            glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
            return false;
        }
        deleteTarget();
        size = wanted;
        glGenTextures(1, &color);
        glBindTexture(GL_TEXTURE_2D, color);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        if (!makePresentImage())
            glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, size.width(), size.height(), 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        glBindTexture(GL_TEXTURE_2D, 0);
        glGenRenderbuffers(1, &depthStencil);
        glBindRenderbuffer(GL_RENDERBUFFER, depthStencil);
        glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8_OES, size.width(), size.height());
        glBindRenderbuffer(GL_RENDERBUFFER, 0);
        glGenFramebuffers(1, &framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, color, 0);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, depthStencil);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, depthStencil);
        return true;
    }

    // The bound texture's storage the presenter's image (BGRA, the window's
    // words), when there is a presenter; without one, or when ANGLE does
    // not take the image, false (and no presenter from then on).
    bool makePresentImage()
    {
        if (!presenter)
            return false;
        void* image = nullptr;
        const void* info = nullptr;
        // (An error of before is not this image's.)
        holds();
        if (mlxVulkanPresenterMakeImage(presenter, size.width(), size.height(), &image, &info)) {
            auto address = reinterpret_cast<uint64_t>(info);
            const EGLint attributes[] = {
                EGL_VULKAN_IMAGE_CREATE_INFO_HI_ANGLE, static_cast<EGLint>(address >> 32),
                EGL_VULKAN_IMAGE_CREATE_INFO_LO_ANGLE, static_cast<EGLint>(address & 0xFFFFFFFF),
                EGL_NONE
            };
            presentImage = eglCreateImageKHR(eglDisplay, EGL_NO_CONTEXT, EGL_VULKAN_IMAGE_ANGLE, reinterpret_cast<EGLClientBuffer>(&image), attributes);
            if (presentImage != EGL_NO_IMAGE_KHR) {
                glEGLImageTargetTexture2DOES(GL_TEXTURE_2D, presentImage);
                if (glGetError() == GL_NO_ERROR)
                    return true;
                eglDestroyImageKHR(eglDisplay, presentImage);
                presentImage = EGL_NO_IMAGE_KHR;
            }
        }
        if (getenv("MLX_TRACE_COMPOSITOR"))
            fprintf(stderr, "compositor: ANGLE takes no image of the presenter's: frames read back\n");
        stopPresenter();
        return false;
    }

    // Asynchronous reads (GLES 3's pixel pack buffers and fences: ANGLE's
    // contexts are 3.x, its Vulkan backend copying the framebuffer into a
    // buffer on the GPU's queue): a frame's changed rectangle read into a
    // buffer, a fence after it, and the pixels taken once the fence has
    // signalled, while the compositor thread goes on (the next frame, or
    // nothing); in the order they were made, at most three at once.
    struct Read {
        GLuint buffer { 0 };
        size_t capacity { 0 };
        GLsync fence { nullptr };
        IntRect rect;
        IntSize frameSize;
        bool full { false };
        Vector<IntRect> damage;
    };
    static constexpr unsigned maximumReads = 3;
    std::array<Read, maximumReads> reads;
    unsigned firstRead { 0 };
    unsigned readCount { 0 };
    bool asynchronous { false };

    bool readsPending() const { return readCount; }

    // Starts reading RECT of the frame (FRAME_SIZE) composed last;
    // false when a read is still to be taken first (all buffers busy).
    bool startRead(const IntRect& wanted, const IntSize& frameSize, bool full, Vector<IntRect>&& damage)
    {
        if (readCount == maximumReads)
            return false;
        auto& read = reads[(firstRead + readCount) % maximumReads];
        read.rect = intersection(wanted, IntRect({ }, size));
        read.frameSize = frameSize;
        read.full = full;
        read.damage = WTF::move(damage);
        size_t bytes = static_cast<size_t>(read.rect.width()) * read.rect.height() * 4;
        if (!read.buffer)
            glGenBuffers(1, &read.buffer);
        glBindBuffer(GL_PIXEL_PACK_BUFFER, read.buffer);
        if (bytes > read.capacity) {
            read.capacity = bytes;
            glBufferData(GL_PIXEL_PACK_BUFFER, bytes, nullptr, GL_STREAM_READ);
        }
        if (bytes) {
            glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
            glPixelStorei(GL_PACK_ALIGNMENT, 4);
            glReadPixels(read.rect.x(), read.rect.y(), read.rect.width(), read.rect.height(), GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        }
        glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
        read.fence = glFenceSync(GL_SYNC_GPU_COMMANDS_COMPLETE, 0);
        glFlush();
        ++readCount;
        return true;
    }

    // The oldest read, when its fence has signalled (WAIT: waiting for it),
    // handed to TAKE (the read, its pixels: RGBA rows of its width) and
    // its buffer free again; false when there is none or it is not done.
    template<typename Take>
    bool finishRead(bool wait, const Take& take)
    {
        if (!readCount)
            return false;
        auto& read = reads[firstRead];
        GLenum status = glClientWaitSync(read.fence, wait ? GL_SYNC_FLUSH_COMMANDS_BIT : 0, wait ? 1000000000 : 0);
        // (A wait that fails, on a lost context, is never followed by one
        // that does not: the read is taken, with no pixels.)
        if (status != GL_ALREADY_SIGNALED && status != GL_CONDITION_SATISFIED && status != GL_WAIT_FAILED)
            return false;
        glDeleteSync(read.fence);
        read.fence = nullptr;
        size_t bytes = static_cast<size_t>(read.rect.width()) * read.rect.height() * 4;
        const uint32_t* pixels = nullptr;
        if (bytes) {
            glBindBuffer(GL_PIXEL_PACK_BUFFER, read.buffer);
            pixels = static_cast<const uint32_t*>(glMapBufferRange(GL_PIXEL_PACK_BUFFER, 0, bytes, GL_MAP_READ_BIT));
        }
        take(read, pixels);
        if (bytes) {
            if (pixels)
                glUnmapBuffer(GL_PIXEL_PACK_BUFFER);
            glBindBuffer(GL_PIXEL_PACK_BUFFER, 0);
        }
        firstRead = (firstRead + 1) % maximumReads;
        --readCount;
        return true;
    }

    // RGBA rows (SOURCE, WIDTH words a row) into PIXELS (STRIDE words a
    // row, BGRA as Skia's N32) at RECT.
    static void copySwapped(const uint32_t* source, const IntRect& rect, uint32_t* pixels, int stride)
    {
        size_t width = rect.width();
        for (int y = 0; y < rect.height(); ++y) {
            uint32_t* row = pixels + static_cast<size_t>(rect.y() + y) * stride + rect.x();
            const uint32_t* from = source + y * width;
            for (size_t x = 0; x < width; ++x) {
                uint32_t pixel = from[x];
                row[x] = (pixel & 0xFF00FF00) | ((pixel & 0xFF) << 16) | ((pixel >> 16) & 0xFF);
            }
        }
    }

    // RECT of the framebuffer into PIXELS (STRIDE words a row, BGRA as
    // Skia's N32), one read for the rectangle. (Read as RGBA, the
    // framebuffer's own order, and swapped here: ANGLE's Vulkan backend
    // converts a BGRA read on the GPU, which on lavapipe took 10 ms of a
    // 300x300 read, the swap a fraction of one.)
    // The rows read stay in `rows` (readRows) until they are put where
    // they go; false when they are not to be shown (holds).
    bool readRows(const IntRect& wanted)
    {
        IntRect rect = intersection(wanted, IntRect({ }, size));
        rows.shrink(0);
        if (rect.isEmpty() || !framebuffer)
            return holds();
        glBindFramebuffer(GL_FRAMEBUFFER, framebuffer);
        size_t width = rect.width();
        rows.resize(width * rect.height());
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        glReadPixels(rect.x(), rect.y(), rect.width(), rect.height(), GL_RGBA, GL_UNSIGNED_BYTE, rows.mutableSpan().data());
        return holds();
    }

    void putRows(const IntRect& wanted, uint32_t* pixels, int stride) const
    {
        if (!rows.isEmpty())
            copySwapped(rows.span().data(), intersection(wanted, IntRect({ }, size)), pixels, stride);
    }

    bool read(const IntRect& wanted, uint32_t* pixels, int stride)
    {
        if (!readRows(wanted))
            return false;
        putRows(wanted, pixels, stride);
        return true;
    }
};

// ---------------------------------------------------------------------------
// The host

// The layer above the page's: the view's.
static Ref<CoordinatedPlatformLayer> makeRootLayer()
{
    Ref layer = CoordinatedPlatformLayer::create();
    // (Damage propagated: each frame composes only what changed.)
    layer->setDamagePropagationEnabled(true);
    Locker locker { layer->lock() };
    layer->setAnchorPoint(FloatPoint3D(0, 0, 0));
    return layer;
}

MlxLayerTreeHost::MlxLayerTreeHost(Page& page, Mode mode)
    : m_page(page)
    , m_mode(mode)
    , m_rootLayer(makeRootLayer())
    , m_darkPage(std::make_unique<MlxDarkPage>())
    , m_alive(std::make_shared<std::atomic<bool>>(true))
{
    allHosts().add(this);
    mlxWhenGPUReturns([] { forEachHost(&MlxLayerTreeHost::letGoOfGPU); }, [] { forEachHost(&MlxLayerTreeHost::comeBackToGPU); });
    startCompositor();
    // (A page that is new is waited for.)
    mlxPaintSoon(3_s);
    if (m_mode == Mode::Threaded) {
        m_displayLinkObserver = makeUnique<MlxDisplayLinkObserver>([this](MonotonicTime now) { return displayLinkFired(now); });
        MlxDisplayLink::singleton().add(*m_displayLinkObserver);
    }
    startTestWheel();
}

MlxLayerTreeHost::~MlxLayerTreeHost()
{
    invalidate();
}

// The process's hosts (main thread), and a call of each: one that goes away
// meanwhile, its page closed by what another's did, is not called.
HashSet<MlxLayerTreeHost*>& MlxLayerTreeHost::allHosts()
{
    static NeverDestroyed<HashSet<MlxLayerTreeHost*>> hosts;
    return hosts;
}

void MlxLayerTreeHost::forEachHost(void (MlxLayerTreeHost::*function)())
{
    Vector<std::pair<MlxLayerTreeHost*, std::shared_ptr<std::atomic<bool>>>> hosts;
    for (auto* host : allHosts())
        hosts.append({ host, host->m_alive });
    for (auto& [host, alive] : hosts) {
        if (alive->load())
            (host->*function)();
    }
}

// The way pages are composed, said when it is another than the last one
// said: in the system's log always (what is read of a machine that has no
// terminal beside it), on standard error with our own driver or with
// MLX_TRACE_COMPOSITOR. (While the GPU is given up, that was said with the
// reason: mlxGiveUpGPU.)
static void sayWay(const String& way)
{
    static NeverDestroyed<String> last;
    if (mlxGPUGivenUp()) {
        last.get() = String();
        return;
    }
    if (last.get() == way)
        return;
    last.get() = way;
    // (Whose driver it is, only one that is open can say: with
    // MLX_COMPOSITING=cpu none is, and to open one takes a tenth of a second
    // of the main thread's.)
    const char* mode = getenv("MLX_COMPOSITING");
    bool mayBeOurs = s_gpuCompositingAllowed.load() && !(mode && !strcmp(mode, "cpu"));
    if (getenv("MLX_TRACE_COMPOSITOR") || (mayBeOurs && mlxGPUDriverIsOurs()))
        fprintf(stderr, "%s\n", way.utf8().data());
    mlxNoteOfGPU(way.utf8().data());
}

// The compositor begun, on the GPU when it may be and comes up
// (m_compositingReason: why there, or why not), and the painting of tiles
// that goes with it. No frame is being made, and the main thread waits for
// what the compositor's thread does here.
void MlxLayerTreeHost::startCompositor()
{
    // On the GPU: the compositor's thread (in both modes) owns its GL
    // context; without one, the CPU's compositor.
    bool gpu = false;
    if (MonotonicTime::now() < m_gpuAgainAt)
        m_compositingReason = m_whyNotGPU;
    else
        gpu = gpuCompositingWanted(m_compositingReason);
    if (gpu && !mlxEnsureSharedDisplay()) {
        gpu = false;
        m_compositingReason = "no GL context on ANGLE's display"_s;
    }
    if ((m_mode == Mode::Threaded || gpu) && !m_compositorQueue)
        m_compositorQueue = WorkQueue::create("MlxCompositor"_s);
    if (gpu) {
        m_compositorQueue->dispatchSync([this] {
            m_gpu = GPUCompositor::create(m_mode == Mode::Threaded);
        });
        m_onGPU = !!m_gpu;
        m_presentsDirectly = m_onGPU && m_mode == Mode::Threaded && m_gpu->presenter;
        m_fetches = m_presentsDirectly && !GPUCompositor::presentWaits();
        m_asynchronousReads = m_onGPU && m_mode == Mode::Threaded && m_gpu->asynchronous && !m_presentsDirectly;
        // (Given up, that is why; else this page alone has no room there.)
        if (!m_onGPU && gpuCompositingWanted(m_compositingReason)) {
            m_compositingReason = "no GL context for this page"_s;
            m_errorsInARow = std::max(m_errorsInARow, 1u) + 1;
            waitForGPU();
        }
    }
    if (!m_onGPU && m_mode == Mode::Synchronous)
        m_compositorQueue = nullptr;
    // Else the card without its graphics, when there is one: the first
    // frame opens it.
    m_card = !m_onGPU && s_gpuCompositingAllowed.load() ? MlxCardCompositor::create(m_mode == Mode::Threaded) : nullptr;
    m_mayComposeOnCard = !!m_card;
    // (On the GPU the tiles are painted there too, by Ganesh over ANGLE's
    // GLES, unless MLX_PAINTING=cpu: the painting engine has the main
    // thread's Skia context's proxy.)
    m_tilesOnGPU = false;
    m_globalDamage = nullptr;
    if (m_onGPU) {
        auto& display = PlatformDisplay::sharedDisplay();
        m_tilesOnGPU = mlxGPUPaintingWanted() && display.skiaGLContext() && display.skiaGrContext();
        m_globalDamage = std::make_shared<Damage>(IntSize(1, 1));
        m_rootLayer->setDamageInGlobalCoordinateSpace(m_globalDamage);
        m_gpuSince = MonotonicTime::now();
    }
    m_paintingEngine = SkiaPaintingEngine::create(m_tilesOnGPU ? PlatformDisplay::sharedDisplay().skiaGrContext()->threadSafeProxy() : nullptr);
    if (getenv("MLX_TRACE_COMPOSITOR"))
        fprintf(stderr, "compositor on the %s: %s\ncompositor's tiles painted on the %s\n", m_onGPU ? "GPU" : m_mayComposeOnCard ? "CPU, or the card without graphics if that opens" : "CPU", m_compositingReason.utf8().data(), m_tilesOnGPU ? "GPU" : "CPU");
    // (Where the card without its graphics is tried first, that says what
    // came of it, MlxCardCanvas.cpp; and what is this page's alone was said
    // with it, waitForGPU.)
    if (m_mode == Mode::Threaded && !m_mayComposeOnCard && MonotonicTime::now() >= m_gpuAgainAt)
        sayWay(makeString("compositor: pages are composed "_s, wayInWords(), "; their tiles are painted "_s, tilesInWords()));
}

String MlxLayerTreeHost::wayInWords() const
{
    if (m_onGPU)
        return makeString("by the graphics card ("_s, m_compositingReason, mlxGPUDriverIsOurs() ? ", our own driver"_s : ""_s, ')');
    if (m_cardComposed.load())
        return makeString("by the graphics card's compute kernels ("_s, m_compositingReason, ')');
    return makeString("by the processor ("_s, m_compositingReason, ')');
}

String MlxLayerTreeHost::tilesInWords() const
{
    return m_tilesOnGPU ? "by the graphics card"_s : m_onGPU ? "by the processor and uploaded"_s : "by the processor"_s;
}

std::optional<Seconds> MlxLayerTreeHost::gpuTriedAgainIn() const
{
    if (m_onGPU)
        return std::nullopt;
    if (auto again = mlxGPUTriedAgainIn())
        return again;
    auto now = MonotonicTime::now();
    if (now < m_gpuAgainAt)
        return m_gpuAgainAt - now;
    return std::nullopt;
}

void MlxLayerTreeHost::configure(Settings& settings)
{
    settings.setAcceleratedCompositingEnabled(true);
    settings.setForceCompositingMode(true);
    settings.setAcceleratedCompositingForFixedPositionEnabled(true);
    // (The page's scrolling coordinator, MlxScrollingCoordinator, is made
    // only with this setting, as WebKit2's WebPage sets it: the page has a
    // scrolling tree and the scrolling thread moves its layers, whatever
    // the main thread does meanwhile. MLX_SCROLLING=main: without, as it
    // was: no scrolling tree, and every step of a wheel is a scroll, its
    // events and a rendering update on the main thread. A scrolled box has
    // no layers of its own to move then: with them and without the tree
    // nobody moved them, and its content stood still on the screen.)
    const char* scrolling = getenv("MLX_SCROLLING");
    bool onThread = !scrolling || strcmp(scrolling, "main");
    settings.setScrollingCoordinatorEnabled(onThread);
    settings.setAsyncFrameScrollingEnabled(true);
    settings.setAsyncOverflowScrollingEnabled(onThread);
    settings.setPropagateDamagingInformation(true);
    settings.setUseDamagingInformationForCompositing(true);
}

MlxLayerTreeHost& MlxLayerTreeHost::of(const GraphicsLayerCoordinated& layer)
{
    return static_cast<MlxLayerTreeHost&>(layer.coordinatedPlatformLayer().client());
}

void MlxLayerTreeHost::invalidate()
{
    if (m_invalidated)
        return;
    m_invalidated = true;
    {
        Locker locker { s_testWheelLock };
        *m_alive = false;
    }
    allHosts().remove(this);
    m_paceTimer = nullptr;
    if (m_displayLinkObserver)
        MlxDisplayLink::singleton().remove(*m_displayLinkObserver);
    bool scrolled;
    {
        Locker locker { m_stateLock };
        m_reasons = { };
        scrolled = !!m_scrollingTree;
        m_scrollingTree = nullptr;
        m_wheelsUnderway -= m_wheelHeld.size();
        m_wheelHeld = { };
        m_wheelAsked = std::nullopt;
        m_wheelForPage = nullptr;
    }
    // (What the scrolling thread does for this page ends before the page
    // does: it waits for the main thread only for a time, never for good.)
    if (scrolled) {
        BinarySemaphore done;
        ScrollingThread::dispatch([&done] { done.signal(); });
        done.wait();
    }
    auto letGo = [this] {
        // (A target's textures go with its GL context current.)
        if (m_gpu && m_gpu->context->makeContextCurrent()) {
            // (What this context submitted has to be done before it goes,
            // and ANGLE gives up waiting at the first submit that is
            // refused: port/angle/lost_work.cpp.)
            for (unsigned tries = 0; tries < 3; ++tries) {
                glFinish();
                if (glGetError() == GL_NO_ERROR)
                    break;
            }
        }
        commitScene();
        m_rootLayer->invalidateTarget();
        for (auto& layer : std::exchange(m_committedLayers, { }))
            layer->invalidateTarget();
        mlxForgetFilterResults();
        m_gpu = nullptr;
        m_card = nullptr;
    };
    if (m_compositorQueue)
        m_compositorQueue->dispatchSync(WTF::move(letGo));
    else
        letGo();
    HashSet<Ref<CoordinatedPlatformLayer>> layers;
    {
        Locker locker { m_layersLock };
        layers = WTF::move(m_layers);
    }
    for (auto& layer : layers)
        layer->invalidateClient();
    m_backdrops.clear();
    {
        Locker locker { m_pendingLayersLock };
        m_pendingLayers = { };
        m_pendingLayersToRemove = { };
    }
    m_imageBackingStores.clear();
}

Ref<GraphicsLayer> MlxLayerTreeHost::createGraphicsLayer(GraphicsLayer::Type type, GraphicsLayerClient& client)
{
    return adoptRef(*new GraphicsLayerCoordinated(type, client, CoordinatedPlatformLayer::create(*this)));
}

void MlxLayerTreeHost::attachLayer(CoordinatedPlatformLayer& layer)
{
    layer.setDamagePropagationEnabled(true);
    if (m_globalDamage)
        layer.setDamageInGlobalCoordinateSpace(m_globalDamage);
    {
        Locker locker { m_layersLock };
        m_layers.add(layer);
    }
    m_didChangeLayers = true;
    // (A layer that is not its owner's own is the one behind it.)
    if (auto& front = layer.owner()->coordinatedPlatformLayer(); &front != &layer)
        m_backdrops.set(front.id(), Ref { layer });
}

void MlxLayerTreeHost::detachLayer(CoordinatedPlatformLayer& layer)
{
    {
        Locker locker { m_layersLock };
        m_layers.remove(layer);
    }
    m_layersToRemove.add(layer);
    m_didChangeLayers = true;
    m_darkPage->forget(layer.id());
    // What was behind it goes too: it would stay among the layers for good,
    // its owner freed. (One let go by itself is not its owner's any more.)
    if (auto backdrop = m_backdrops.take(layer.id()))
        backdrop->setOwner(nullptr);
}

Ref<CoordinatedImageBackingStore> MlxLayerTreeHost::imageBackingStore(Ref<NativeImage>&& image)
{
    auto identifier = image->uniqueID();
    return m_imageBackingStores.ensure(identifier, [&] {
        MlxDarkCompositedImages following(m_forcedDark);
        return CoordinatedImageBackingStore::create(WTF::move(image));
    }).iterator->value;
}

void MlxLayerTreeHost::notifyCompositionRequired()
{
    if (ScrollingThread::isCurrentThread()) {
        m_compositionRequiredInScrollingThread = true;
        return;
    }
    m_compositionRequired = true;
}

bool MlxLayerTreeHost::isCompositionRequiredOrOngoing() const
{
    if (m_compositionRequired)
        return true;
    Locker locker { m_stateLock };
    return !m_reasons.isEmpty() || m_frameScheduled || m_frameInProgress;
}

void MlxLayerTreeHost::requestComposition(CompositionReason reason)
{
    if (ScrollingThread::isCurrentThread()) {
        // (The scrolling thread moved layers: their positions handed over
        // now, without the main thread; and a scroll is waited for.)
        mlxPaintSoon(500_ms);
        // (The page has just become shorter than where it stands, and the
        // main thread is about to bring it back, with an update:
        // MlxScrollingCoordinator::commitTreeStateIfNeeded. The tree's lock
        // is held here: ScrollingTreeCoordinated's
        // applyLayerPositionsInternal, the one that asks on this thread.)
        RefPtr<ScrollingTree> tree;
        {
            Locker locker { m_stateLock };
            tree = m_scrollingTree;
        }
        if (RefPtr root = tree ? tree->rootNode() : nullptr; root && standsBeyondEnd(*root))
            return;
        MLX_CHAIN("scroll", "layers' positions set");
        flushPendingState();
        if (!std::exchange(m_compositionRequiredInScrollingThread, false))
            return;
        // (Its frame begun at once, as an update's is
        // (requestCompositionForRenderingUpdate), not at the clock's next
        // tick, which is up to a frame's time away; one a tick, a wheel's
        // steps that come faster share the tick's. Not while an update's
        // tiles are painted: its frame comes when they are. And only for
        // a scroll of the scrolling thread's own (a wheel's step): where
        // the main thread scrolled (a script's scrollTo, committed to the
        // tree) the update that did it brings its frame, and one more
        // before it would be composed for nothing: a site scrolled by
        // script showed 38 instead of 46 pictures a second with it.)
        Locker locker { m_stateLock };
        auto now = MonotonicTime::now();
        addReasonLocked(reason, now);
        bool atOnce = m_ownScroll.load() && m_mode == Mode::Threaded && m_alive->load() && m_visible.load() && !m_frameScheduled && !m_frameInProgress && !m_waitingForTiles
            && now - m_scrollFrameBegan >= 0.75_s / MlxDisplayLink::framesPerSecond();
        MLX_CHAIN("scroll", "layers moved: a frame asked for%s", atOnce ? ", begun at once" : "");
        if (atOnce) {
            m_scrollFrameBegan = now;
            m_frameScheduled = true;
            m_compositorQueue->dispatch([this, alive = m_alive] {
                if (alive->load())
                    renderFrame();
            });
        }
        scheduleFrameLocked();
        return;
    }
    Locker locker { m_stateLock };
    addReasonLocked(reason, MonotonicTime::now());
    scheduleFrameLocked();
}

// A frame wanted for REASON since ASKED.
void MlxLayerTreeHost::addReasonLocked(CompositionReason reason, MonotonicTime asked)
{
    if (m_reasons.isEmpty())
        m_asked = asked;
    m_reasons.add(reason);
}

// The rendering update's frame waits for its tiles, from now on.
void MlxLayerTreeHost::waitForTilesLocked()
{
    if (!std::exchange(m_waitingForTiles, true))
        m_waitingForTilesSince = MonotonicTime::now();
}

RunLoop* MlxLayerTreeHost::compositingRunLoop() const
{
    return m_compositorQueue ? &m_compositorQueue->runLoop() : &RunLoop::mainSingleton();
}

void MlxLayerTreeHost::didPaintTile()
{
    if (--m_pendingTiles)
        return;
    Locker locker { m_stateLock };
    if (!std::exchange(m_waitingForTiles, false))
        return;
    m_waitedForTiles += MonotonicTime::now() - m_waitingForTilesSince;
    MLX_CHAIN("paint", "the update's tiles are painted (%.1f ms waited for)", m_waitedForTiles.milliseconds());
    // (The update's frame composed at once, as one that waits for no tile
    // is: requestCompositionForRenderingUpdate. Not after the host is let
    // go: its reasons are gone by then.)
    if (m_mode == Mode::Threaded && m_alive->load() && !m_reasons.isEmpty() && m_visible.load() && !m_frameScheduled && !m_frameInProgress) {
        m_frameScheduled = true;
        m_compositorQueue->dispatch([this, alive = m_alive] {
            if (alive->load())
                renderFrame();
        });
    }
    scheduleFrameLocked();
}

RefPtr<DisplayRefreshMonitor> MlxLayerTreeHost::createDisplayRefreshMonitor(PlatformDisplayID displayID)
{
    return MlxDisplayRefreshMonitor::create(displayID);
}

RefPtr<ScrollingCoordinator> MlxLayerTreeHost::createScrollingCoordinator(Page& page)
{
    return MlxScrollingCoordinator::create(page);
}

// The scrolling thread animates a scroll of PAGE: the frame clock ticks its
// tree (displayLinkFired) until that is over.
void MlxLayerTreeHost::scrollAnimationBegins(Page& page)
{
    for (auto* host : allHosts()) {
        if (host->m_page.get() != &page)
            continue;
        Locker locker { host->m_stateLock };
        host->m_treeMoved = true;
        host->scheduleFrameLocked();
    }
}

// The page's scrolling tree, kept for the frame clock's thread.
RefPtr<ScrollingTree> MlxLayerTreeHost::mainThreadScrollingTree()
{
    Locker locker { m_stateLock };
    if (!m_scrollingTree && !m_invalidated) {
        RefPtr page = m_page.get();
        RefPtr coordinator = page ? dynamicDowncast<AsyncScrollingCoordinator>(page->scrollingCoordinator()) : nullptr;
        if (coordinator)
            m_scrollingTree = coordinator->scrollingTree();
    }
    return m_scrollingTree;
}

void MlxLayerTreeHost::attachRootGraphicsLayer(GraphicsLayer* layer)
{
    if (m_rootCompositingLayer == layer)
        return;
    m_rootCompositingLayer = layer;
    updateRootChildren();
}

void MlxLayerTreeHost::attachViewOverlayGraphicsLayer(GraphicsLayer* layer)
{
    if (m_overlayCompositingLayer == layer)
        return;
    m_overlayCompositingLayer = layer;
    updateRootChildren();
}

void MlxLayerTreeHost::updateRootChildren()
{
    Vector<Ref<CoordinatedPlatformLayer>> children;
    if (m_rootCompositingLayer) {
        children.append(downcast<GraphicsLayerCoordinated>(*m_rootCompositingLayer).coordinatedPlatformLayer());
        if (m_overlayCompositingLayer)
            children.append(downcast<GraphicsLayerCoordinated>(*m_overlayCompositingLayer).coordinatedPlatformLayer());
    }
    {
        Locker locker { m_rootLayer->lock() };
        m_rootLayer->setChildren(WTF::move(children));
    }
    m_didChangeLayers = true;
    if (RefPtr page = m_page.get())
        page->scheduleRenderingUpdate({ });
}

void MlxLayerTreeHost::setSize(const IntSize& size)
{
    if (size == m_size)
        return;
    {
        Locker locker { m_frameLock };
        m_size = size;
    }
    m_pendingResize = true;
    mlxPaintSoon(1_s);
    if (RefPtr page = m_page.get())
        page->scheduleRenderingUpdate({ });
}

void MlxLayerTreeHost::setVisible(bool visible)
{
    if (m_visible.load() == visible)
        return;
    // (Its tiles first, or the first frame would have none.)
    if (visible && !m_holdsTiles) {
        holdTiles(true);
        updateRendering();
    }
    m_visible = visible;
    if (!visible) {
        // (No frame is made until it is shown again: the target and the
        // filters' results let go, between two frames; and the tiles, when
        // it is not looked at again soon.)
        if (m_compositorQueue) {
            m_compositorQueue->dispatch([this, alive = m_alive] {
                if (alive->load())
                    forgetBetweenFrames();
            });
            RunLoop::mainSingleton().dispatchAfter(tilesHeldUnseen, [this, alive = m_alive, time = ++m_timesHidden] {
                if (alive->load() && !m_visible.load() && time == m_timesHidden)
                    holdTiles(false);
            });
        }
        return;
    }
    // (Shown again: the whole frame composed afresh, by the compositor the
    // page would have now if it lost its own while nobody looked.)
    if (m_compositorGone.load() && !m_onGPU)
        changeCompositor();
    else if (std::exchange(m_comesBackWhenShown, false))
        comeBackToGPU();
    // (And waited for.)
    mlxPaintSoon(1_s);
    wantWholeFrame();
    Locker locker { m_stateLock };
    addReasonLocked(CompositionReason::RenderingUpdate, MonotonicTime::now());
    // (What was wanted while nothing was shown waited for that.)
    m_asked = MonotonicTime::now();
    scheduleFrameLocked();
}

// The layers' tiles, and the last frame, of a page that nobody sees: let go
// (a wide window's are some 50 MB), or, HOLDS, wanted again, painted by the
// next rendering update. A layer has no tiles while what is in it is not to
// be seen: that is said of every one of them, and taken back to what its
// owner says.
void MlxLayerTreeHost::holdTiles(bool holds)
{
    if (m_invalidated || m_holdsTiles == holds || !m_compositorQueue)
        return;
    m_holdsTiles = holds;
    {
        Locker locker { m_layersLock };
        for (auto& each : m_layers) {
            Ref layer = each;
            auto* owner = layer->owner();
            Locker layerLocker { layer->lock() };
            layer->setContentsVisible(holds && (!owner || owner->contentsAreVisible()));
            layer->updateContents(false);
        }
    }
    if (holds)
        return;
    m_didChangeLayers = true;
    flushScene();
    m_compositionRequired = false;
    m_compositorQueue->dispatch([this, alive = m_alive] {
        if (!alive->load() || m_visible.load() || m_compositorGone.load())
            return;
        flushCompositingState({ CompositionReason::RenderingUpdate });
        Locker locker { m_frameLock };
        m_frame = { };
        m_frameValid = false;
        m_frameReadable = false;
    });
}

// What the next frame can make again, let go (the compositor's thread,
// between two frames).
void MlxLayerTreeHost::forgetBetweenFrames()
{
    m_target = { };
    mlxForgetFilterResults();
}

// A page that has come to rest keeps its last frame alone: the target, a
// window's pixels too, is made again for the next one from that. (The
// compositor's thread, after a frame.)
void MlxLayerTreeHost::restLater()
{
    if (!m_compositorQueue || std::exchange(m_restIsDue, true))
        return;
    m_compositorQueue->dispatchAfter(restBegins, [this, alive = m_alive, frames = m_frames.load()] {
        if (!alive->load())
            return;
        m_restIsDue = false;
        if (m_frames.load() == frames)
            forgetBetweenFrames();
        else
            restLater();
    });
}

void MlxLayerTreeHost::setForcedDark(bool dark)
{
    if (m_forcedDark.exchange(dark) == dark)
        return;
    {
        Locker locker { m_layersLock };
        m_darkPage->clear(m_layers);
    }
    // (Every layer's contents painted again, in the new colours.)
    if (RefPtr page = m_page.get()) {
        MlxDarkPage::dressScrollbars(*page, dark);
        page->forceRepaintAllFrames();
        page->scheduleRenderingUpdate({ });
    }
    wantWholeFrame();
}

void MlxLayerTreeHost::setGround(uint32_t ground)
{
    if (m_ground.exchange(ground) != ground)
        wantWholeFrame();
}

// The next frame painted whole, whatever one is painted now, and no frame
// taken before it (read back asynchronously: the last one still is).
void MlxLayerTreeHost::wantWholeFrame()
{
    Locker locker { m_frameLock };
    m_frameValid = false;
    if (!m_asynchronousReads)
        m_frameReadable = false;
}

// ---------------------------------------------------------------------------
// The rendering update (main thread)

void MlxLayerTreeHost::triggerRenderingUpdate()
{
    // (Of a page that nobody sees and whose tiles are gone: made when it is
    // shown again, as WebKit2 has it for every page behind the others.)
    if (!m_holdsTiles)
        return;
    if (m_isWaitingForRenderer) {
        if (!std::exchange(m_scheduledWhileWaitingForRenderer, true))
            m_updateWanted = MonotonicTime::now();
        MLX_CHAIN("main", "update due: waits for the compositor to take the one before");
        return;
    }
    if (updateWaitsForPace()) {
        MLX_CHAIN("main", "update due: waits for its pace");
        return;
    }
    updateRendering();
}

void MlxLayerTreeHost::somebodyWaits()
{
    mlxPaintSoon(1_s);
}

// Whether the update that is due waits (MlxPace: frames nobody waits for
// take no more than their share of the processors; and those of a page
// whose frames have changed no pixel for a second and a half, an animation
// out of sight, come ten times a second). Then it is asked for again when
// the wait is over, and runs before that once somebody waits for the page.
bool MlxLayerTreeHost::updateWaitsForPace()
{
    if (m_mode != Mode::Threaded)
        return false;
    Seconds wait = MlxPace::wait();
    if (!mlxPaintsSoon()) {
        auto now = MonotonicTime::now();
        Locker locker { m_stateLock };
        if (now > m_lastFrameSeen + updatesRestAfter)
            wait = std::max(wait, m_lastUpdate + 100_ms - now);
    }
    // (Less than half a tick: the tick it has.)
    if (wait < 500_ms / MlxDisplayLink::framesPerSecond()) {
        if (m_paceTimer)
            m_paceTimer->stop();
        return false;
    }
    if (!m_paceTimer) {
        m_paceTimer = makeUnique<RunLoop::Timer>(RunLoop::mainSingleton(), "MlxLayerTreeHost::PaceTimer"_s, [this] {
            if (RefPtr page = m_page.get(); page && !m_invalidated)
                page->scheduleRenderingUpdate({ });
        });
    }
    if (!m_paceTimer->isActive()) {
        static bool trace = getenv("MLX_TRACE_COMPOSITOR");
        if (trace)
            fprintf(stderr, "compositor: the update waits %.1f ms for its pace\n", wait.milliseconds());
        m_paceTimer->startOneShot(wait);
    }
    return true;
}

// Whether the compositor's next frame waits, one that only an animation of
// its own wants: for the pace, or because the animation's last frames
// changed no pixel (out of the view, or covered): then it is looked at four
// times a second.
bool MlxLayerTreeHost::animationWaitsLocked(MonotonicTime now)
{
    if (!m_reasons.containsOnly({ CompositionReason::Animation }) || mlxPaintsSoon())
        return false;
    if (m_framesUnseen >= framesUnseenBeforeRest && now < m_lastFrameEnded + 250_ms)
        return true;
    return MlxPace::wait() >= 500_ms / MlxDisplayLink::framesPerSecond();
}

void MlxLayerTreeHost::updateRendering()
{
    RefPtr page = m_page.get();
    if (!page || m_invalidated || m_isUpdatingRendering)
        return;
    SetForScope updating(m_isUpdatingRendering, true);
    m_mainUpdatesSince = MonotonicTime::now().secondsSinceEpoch().seconds();
    auto updatesNoLonger = makeScopeExit([this] { m_mainUpdatesSince = 0; });
    auto updateFigure = makeScopeExit([began = MonotonicTime::now()] { noteUpdated(MonotonicTime::now() - began); });
    MlxPaintingTime time;
    if (m_paceTimer)
        m_paceTimer->stop();
    m_lastUpdate = MonotonicTime::now();
    if (!m_updateWanted)
        m_updateWanted = m_lastUpdate;
    // (A page that loads is waited for.)
    if (page->progress().isMainLoadProgressing())
        mlxPaintSoon(2_s);
    mainThreadScrollingTree();
    if (m_forcedDark.load())
        MlxDarkPage::dressScrollbars(*page, true);
    MLX_CHAIN("main", "update begins (wanted %.1f ms ago)", (m_lastUpdate - m_updateWanted).milliseconds());
    page->updateRendering();
    MLX_CHAIN("main", "update: scripts, style and layout done");
    if (m_overlayCompositingLayer) {
        FloatRect visible { { }, FloatSize(m_size) };
        m_overlayCompositingLayer->flushCompositingState(visible);
    }
    if (m_forcedDark.load()) {
        // (Scrollbars that this update made: dark with the next.)
        if (MlxDarkPage::dressScrollbars(*page, true))
            page->scheduleRenderingUpdate({ });
        m_darkPage->willRecord(*page);
    }
    page->finalizeRenderingUpdate({ FinalizeRenderingUpdateFlags::ApplyScrollingTreeLayerPositions });
    // (The tree's positions once more, after everything this update recorded.
    // The scroll the update knows is the one it began with, and it records the
    // layers there; ApplyScrollingTreeLayerPositions sets that right only
    // where the tree still has a scroll to apply, and one that the scrolling
    // thread made meanwhile it has applied itself (didScrollOnThread): the
    // page then stood where the update began, a wheel's step or two back, for
    // the one picture until the next step.)
    if (RefPtr tree = mainThreadScrollingTree()) {
        tree->setNeedsApplyLayerPositions();
        tree->applyLayerPositions();
    }
    if (m_forcedDark.load()) {
        bool again;
        {
            Locker locker { m_layersLock };
            again = m_darkPage->didFlush(*page, m_layers);
        }
        if (again)
            page->scheduleRenderingUpdate({ });
    }
    if (m_pendingResize) {
        Locker locker { m_rootLayer->lock() };
        m_rootLayer->setSize(FloatSize(m_size));
    }
    bool changed = flushScene();
    bool asks = m_compositionRequired || m_pendingResize || changed;
    MLX_CHAIN("main", "update ends: layers recorded and flushed, %u tiles being painted, %s", m_pendingTiles.load(), asks ? "a frame asked for" : "no frame needed");
    if (asks)
        requestCompositionForRenderingUpdate();
    m_compositionRequired = false;
    m_pendingResize = false;
    m_updateWanted = { };
    MlxVideoSight::look(*page, m_size);
    page->didUpdateRendering();
    // (Images no layer shows any more let go.)
    m_imageBackingStores.removeIf([](auto& entry) {
        return entry.value->hasOneRef();
    });
}

// The scene handed to the compositor (CoordinatedSceneState::flush): the
// layers made and gone since, every layer's state.
bool MlxLayerTreeHost::flushScene()
{
    bool changed = m_didChangeLayers.exchange(false);
    if (changed) {
        Locker pending { m_pendingLayersLock };
        {
            Locker locker { m_layersLock };
            m_pendingLayers = m_layers;
        }
        m_pendingLayersToRemove.addAll(std::exchange(m_layersToRemove, { }));
    }
    flushPendingState();
    return changed;
}

void MlxLayerTreeHost::flushPendingState()
{
    Locker scene { m_sceneStateLock };
    Locker locker { m_layersLock };
    for (auto& layer : m_layers)
        Ref { layer }->flushPendingState();
}

void MlxLayerTreeHost::requestCompositionForRenderingUpdate()
{
    if (m_mode == Mode::Synchronous) {
        Locker locker { m_stateLock };
        addReasonLocked(CompositionReason::RenderingUpdate, m_updateWanted);
        return;
    }
    m_isWaitingForRenderer = true;
    Locker locker { m_stateLock };
    m_updateAskedBefore = std::exchange(m_updateAsked, MonotonicTime::now());
    addReasonLocked(CompositionReason::RenderingUpdate, m_updateWanted);
    m_notifyRenderingUpdate = true;
    if (m_pendingTiles.load())
        waitForTilesLocked();
    // (Composed at once, as WebKit2's ThreadedCompositor composes a
    // rendering update when it is committed: left to the clock's next tick,
    // an update and its frame took two ticks at least, and a page changing
    // each frame, a WebGL canvas drawn from requestAnimationFrame, ran at
    // a quarter of the display's rate.)
    if (!m_waitingForTiles && m_visible.load() && !m_frameScheduled && !m_frameInProgress) {
        m_frameScheduled = true;
        m_compositorQueue->dispatch([this, alive = m_alive] {
            if (alive->load())
                renderFrame();
        });
    }
    scheduleFrameLocked();
}

// The compositor has taken a rendering update (its layers' state and its
// tiles are the compositor's now, flushCompositingState) and begins to
// paint its frame: the page may make its next update meanwhile, one ahead
// of what is shown and no more, since that one is taken only when this
// frame is done. What an update leaves for the compositor is whole at
// every moment: the layers' pending state is handed over in one piece
// (flushPendingState, m_sceneStateLock) and its tiles are waited for
// (m_waitingForTiles) before the frame that shows it begins; so the frame
// being painted is the update before, all of it, and the next frame the
// next update, all of it.
// An update that became due while this one waited (a tick that came) runs
// now, not at the next tick: it is late already. (WebKit2's LayerTreeHost
// lets the next update run when the frame is composed, at the next turn of
// the main loop.)
void MlxLayerTreeHost::didTakeRenderingUpdate()
{
    RefPtr page = m_page.get();
    if (!page || m_invalidated)
        return;
    m_isWaitingForRenderer = false;
    if (!std::exchange(m_scheduledWhileWaitingForRenderer, false))
        return;
    MLX_CHAIN("main", "the compositor took the update: the one that waited runs");
    // (As the frame clock's refresh has it done: the page's client, which
    // leaves out a page nobody sees.)
    page->chrome().client().triggerRenderingUpdate();
}

// The frame of a rendering update is composed and handed to the window:
// what waits for an update to be displayed is told (the scrolling
// coordinator's and the inspector's didComposite; scripts do not see it).
// MLX_FRAME_CHAIN=serial: only now may the next update run, at the tick
// after.
void MlxLayerTreeHost::didCompositeRenderingUpdate()
{
    RefPtr page = m_page.get();
    if (!page || m_invalidated)
        return;
    MLX_CHAIN("main", "told of the update's frame");
    page->didCompleteRenderingUpdateDisplay();
    if (!mlxChainIsSerial())
        return;
    m_isWaitingForRenderer = false;
    if (std::exchange(m_scheduledWhileWaitingForRenderer, false))
        page->scheduleRenderingUpdate({ });
}

// ---------------------------------------------------------------------------
// The compositor

// A frame has ended and the next update was made meanwhile (it is one
// ahead: didTakeRenderingUpdate): its frame begins now when its tiles are
// painted, as an update's frame does when nothing is being composed
// (requestCompositionForRenderingUpdate), not at the next tick. (Tiles
// still being painted: when the last is, didPaintTile.)
void MlxLayerTreeHost::beginNextUpdatesFrameLocked()
{
    if (mlxChainIsSerial() || m_mode != Mode::Threaded || !m_reasons.contains(CompositionReason::RenderingUpdate))
        return;
    if (m_waitingForTiles || m_pendingTiles.load() || !m_visible.load() || !m_alive->load() || m_frameScheduled || m_frameInProgress)
        return;
    m_frameScheduled = true;
    MLX_CHAIN("compositor", "the next update is made already: its frame at once");
    m_compositorQueue->dispatch([this, alive = m_alive] {
        if (alive->load())
            renderFrame();
    });
}

void MlxLayerTreeHost::scheduleFrameLocked()
{
    if (m_displayLinkObserver)
        MlxDisplayLink::singleton().wake(*m_displayLinkObserver);
}

bool MlxLayerTreeHost::displayLinkFired(MonotonicTime now)
{
    RefPtr<ScrollingTree> tree;
    bool wanted = false;
    bool moved = false;
    {
        Locker locker { m_stateLock };
        tree = m_scrollingTree;
        bool onlyWaitingForTiles = m_waitingForTiles && m_reasons.containsOnly({ CompositionReason::RenderingUpdate });
        // (An update's frame is composed the moment the update is made and
        // its tiles are done, and that frame moves the compositor's own
        // animations too: a frame for them at the tick as well would be a
        // second one for the same picture on the display, every tick, on a
        // page that has such an animation and paints. So no frame now
        // while an update's tiles are being painted, unless they take
        // longer than a tick, and none for an animation alone while the
        // page has made an update in each of the last two ticks: this
        // tick's is on its way. A page that stops is found out a tick
        // later.)
        auto tick = 1_s / MlxDisplayLink::framesPerSecond();
        bool tilesComeSoon = m_waitingForTiles && now < m_waitingForTilesSince + tick;
        bool updateComesSoon = m_reasons.containsOnly({ CompositionReason::Animation }) && now < m_updateAsked + tick * 1.5 && m_updateAsked < m_updateAskedBefore + tick * 1.5;
        if (!m_reasons.isEmpty() && m_visible.load() && !m_frameScheduled && !m_frameInProgress && !onlyWaitingForTiles && !tilesComeSoon && !updateComesSoon && !animationWaitsLocked(now)) {
            m_frameScheduled = true;
            MLX_CHAIN("link", "tick: a frame begun for what waited (reasons %x)", static_cast<unsigned>(m_reasons.toRaw()));
            m_compositorQueue->dispatch([this, alive = m_alive] {
                if (alive->load())
                    renderFrame();
            });
        }
        // (What waits while nobody sees the page waits for it to be shown,
        // which asks for a frame itself, setVisible: an animation in a tab
        // behind kept the clock at sixty ticks a second for nothing.)
        wanted = (!m_reasons.isEmpty() && m_visible.load()) || m_frameScheduled || m_frameInProgress;
        moved = std::exchange(m_treeMoved, false);
    }
    // (The scrolling thread's animated scrolls and its keeping in step
    // with the main thread, on the same clock: where the main thread is
    // late with an update, or in none, the tree applies its positions
    // itself, didScrollOnThread. The tree's display is the page's, which
    // nobody numbers here: a tick for another number is not heard at all,
    // ThreadedScrollingTree::displayDidRefresh.)
    if (tree && (wanted || moved || tree->hasNodeWithActiveScrollAnimations())) {
        if (tree->hasNodeWithActiveScrollAnimations()) {
            if (auto* threaded = dynamicDowncast<ThreadedScrollingTree>(*tree))
                threaded->didScheduleRenderingUpdate();
        }
        tree->displayDidRefresh(tree->displayID());
        wanted = wanted || tree->hasNodeWithActiveScrollAnimations();
    }
    return wanted;
}

void MlxLayerTreeHost::commitScene()
{
    Locker pending { m_pendingLayersLock };
    while (!m_pendingLayersToRemove.isEmpty())
        m_pendingLayersToRemove.takeAny()->invalidateTarget();
    if (!m_pendingLayers.isEmpty())
        m_committedLayers = WTF::move(m_pendingLayers);
}

void MlxLayerTreeHost::flushCompositingState(const OptionSet<CompositionReason>& reasons)
{
    if (reasons.hasExactlyOneBitSet() && reasons.contains(CompositionReason::Animation))
        return;
    // (The layers' targets: SkiaCompositingLayers on the CPU,
    // TextureMapperLayers on the GPU, whose tiles' updates are uploads
    // into textures: the context current.)
    bool skia = !m_onGPU;
    if (m_gpu)
        m_gpu->context->makeContextCurrent();
    commitScene();
    {
        Locker scene { m_sceneStateLock };
        m_rootLayer->flushPositionChanges(reasons, skia);
        for (auto& layer : m_committedLayers)
            Ref { layer }->flushPositionChanges(reasons, skia);
    }
    Vector<Ref<CoordinatedPlatformLayer>, 16> withTiles;
    m_rootLayer->flushCompositingState(reasons, skia);
    for (auto& layer : m_committedLayers) {
        Ref platformLayer = layer;
        platformLayer->flushCompositingState(reasons, skia);
        if (platformLayer->hasPendingBackingStoreTileUpdates())
            withTiles.append(WTF::move(platformLayer));
    }
    if (skia) {
        if (reasons.contains(CompositionReason::RenderingUpdate))
            payDamageOwed();
        else
            oweDamage();
    }
    for (auto& layer : withTiles)
        layer->processPendingBackingStoreTileUpdates();
}

// What WebKit's compositing layers keep to themselves, read through a
// pointer to the member taken where C++ lets a private member be named: an
// explicit instantiation's arguments.
template<typename Tag, typename Tag::Type member>
struct MlxPrivateMember {
    friend typename Tag::Type mlxPrivateMember(Tag) { return member; }
};

// A mask layer's image on the CPU. SkiaCompositingLayer::maskImage()
// paints the mask into a Ganesh surface of the shared display's
// GrDirectContext, which the CPU's compositor has none of (no shared
// display: PlatformDisplay::sharedDisplay() aborts; a page with a
// mask-image or a masked layer, Wikipedia's, crashed). So before the
// CPU's compositor paints a frame, each mask without its image has one
// made here as maskImage() makes it, on a raster surface: maskImage()
// then returns it as it is (it keeps it until the mask's tiles change).
#define MLX_SKIA_LAYER_MEMBER(Tag, MemberType, member) \
    struct Tag { \
        using Type = MemberType SkiaCompositingLayer::*; \
        friend Type mlxPrivateMember(Tag); \
    }; \
    template struct MlxPrivateMember<Tag, &SkiaCompositingLayer::member>;
MLX_SKIA_LAYER_MEMBER(MlxLayerChildren, Vector<Ref<SkiaCompositingLayer>>, m_children)
MLX_SKIA_LAYER_MEMBER(MlxLayerRect, FloatRect, m_rect)
MLX_SKIA_LAYER_MEMBER(MlxLayerClipPath, std::optional<SkPath>, m_clipPath)
MLX_SKIA_LAYER_MEMBER(MlxLayerMaskImage, sk_sp<SkImage>, m_maskImage)
MLX_SKIA_LAYER_MEMBER(MlxLayerMask, RefPtr<SkiaCompositingLayer>, m_mask)
MLX_SKIA_LAYER_MEMBER(MlxLayerReplica, RefPtr<SkiaCompositingLayer>, m_replica)
MLX_SKIA_LAYER_MEMBER(MlxLayerBackingStore, std::unique_ptr<SkiaBackingStore>, m_backingStore)
MLX_SKIA_LAYER_MEMBER(MlxLayerDamage, std::optional<Damage>, m_layerDamage)
#undef MLX_SKIA_LAYER_MEMBER

// A frame for a video's picture (or a scroll of the scrolling thread's)
// alone takes the layers' damage with it, of the update the main thread is
// making too, or of the one whose tiles are still painted; what changed
// there, the tiles, the filters and the images, comes with the update's own
// frame (CoordinatedPlatformLayer::flushCompositingStateOnSkiaTarget). That
// frame would have no damage of it any more: beside a video that plays, the
// page kept its old pixels until something else painted over them. So the
// damage taken early is kept, and is the update's frame's again.
void MlxLayerTreeHost::oweDamage()
{
    auto owe = [&](CoordinatedPlatformLayer& layer) {
        auto& target = layer.ensureSkiaTarget();
        auto& damage = target.*mlxPrivateMember(MlxLayerDamage { });
        // (A layer that shows nothing but such a picture has it by now.)
        if (!damage || (target.contentsBuffer() && !(target.*mlxPrivateMember(MlxLayerBackingStore { }))))
            return;
        auto& owed = m_damageOwed.add(&layer, std::nullopt).iterator->value;
        if (owed)
            owed->add(*damage);
        else
            owed = *damage;
    };
    owe(m_rootLayer.get());
    for (auto& layer : m_committedLayers)
        owe(layer.get());
}

void MlxLayerTreeHost::payDamageOwed()
{
    if (m_damageOwed.isEmpty())
        return;
    auto pay = [&](CoordinatedPlatformLayer& layer) {
        auto owed = m_damageOwed.take(&layer);
        if (owed)
            layer.ensureSkiaTarget().addDamage(WTF::move(*owed));
    };
    pay(m_rootLayer.get());
    for (auto& layer : m_committedLayers)
        pay(layer.get());
    // (A layer gone meanwhile: the frame's walk finds its place itself.)
    m_damageOwed.clear();
}

static void mlxPrepareRasterMask(SkiaCompositingLayer& mask)
{
    auto& image = mask.*mlxPrivateMember(MlxLayerMaskImage { });
    if (image || (mask.*mlxPrivateMember(MlxLayerClipPath { })).has_value())
        return;
    auto& store = mask.*mlxPrivateMember(MlxLayerBackingStore { });
    if (!store)
        return;
    auto scale = store->scale();
    auto rect = mask.*mlxPrivateMember(MlxLayerRect { });
    rect.scale(scale);
    // (An empty mask shows nothing: a pixel with nothing in it.)
    auto info = SkImageInfo::Make(std::max(1, static_cast<int>(rect.width())), std::max(1, static_cast<int>(rect.height())), kRGBA_8888_SkColorType, kPremul_SkAlphaType, SkColorSpace::MakeSRGB());
    auto surface = SkSurfaces::Raster(info);
    if (!surface)
        return;
    auto* canvas = surface->getCanvas();
    canvas->clear(SK_ColorTRANSPARENT);
    SkPaint paint;
    canvas->scale(scale, scale);
    store->paintToCanvas(*canvas, paint);
    image = surface->makeImageSnapshot();
}

static void mlxPrepareRasterMasks(SkiaCompositingLayer& layer)
{
    if (auto& mask = layer.*mlxPrivateMember(MlxLayerMask { }))
        mlxPrepareRasterMask(*mask);
    if (auto& replica = layer.*mlxPrivateMember(MlxLayerReplica { }))
        mlxPrepareRasterMasks(*replica);
    for (auto& child : layer.*mlxPrivateMember(MlxLayerChildren { }))
        mlxPrepareRasterMasks(child.get());
}

// A frame on the GPU (ThreadedCompositor::paintToTextureMapper): the
// animations applied, the damage collected, and only what it covers
// cleared (the page's white) and composed when the framebuffer holds the
// last frame.
bool MlxLayerTreeHost::paintFrameOnGPU(const IntSize& size, std::optional<Damage>& frameDamage, bool targetValid, bool& running)
{
    auto& gpu = *m_gpu;
    if (!gpu.context->makeContextCurrent())
        return false;
    if (gpu.ensureTarget(size))
        targetValid = false;
    glViewport(0, 0, size.width(), size.height());
    auto& root = m_rootLayer->ensureTarget();
    if (!root.transform().isIdentity())
        root.setTransform({ });
    running = root.applyAnimationsRecursively(MonotonicTime::now());

    auto& textureMapper = *gpu.textureMapper;
    FloatRect whole({ }, size);
    textureMapper.beginPainting(TextureMapper::FlipY::Yes);
    textureMapper.beginClip(TransformationMatrix(), FloatRoundedRect(whole));
    root.prepareForPainting(textureMapper);
    Damage damage(size);
    root.collectDamage(textureMapper, damage);
    std::optional<FloatRoundedRect> changed;
    IntRect cleared({ }, size);
    if (targetValid) {
        textureMapper.setDamage(damage);
        cleared = damage.bounds();
        if (!FloatRect(cleared).contains(whole))
            changed = FloatRoundedRect(FloatRect(cleared));
    } else
        textureMapper.setDamage(std::nullopt);
    if (changed)
        textureMapper.beginClip(TransformationMatrix(), *changed);
    if (!cleared.isEmpty()) {
        auto background = m_forcedDark.load() ? mlxForcedDarkColor(SkColors::kWhite) : SkColor4f::FromColor(m_ground.load());
        glScissor(cleared.x(), cleared.y(), cleared.width(), cleared.height());
        glClearColor(background.fR, background.fG, background.fB, 1);
        glClearStencil(0);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
        root.paint(textureMapper);
    }
    if (changed)
        textureMapper.endClip();
    textureMapper.endClip();
    textureMapper.endPainting();
    frameDamage = WTF::move(damage);
    return true;
}

// The compositor's canvas in front of the frame's: a tile or an image
// drawn a part of it (SkiaCompositingLayer splits what it draws by the
// frame's damage: the damaged pieces of each tile) at whole pixels and its
// own size is drawn whole under a clip of that part. Skia draws a part of
// an image (SkBitmapDevice::drawImageRect, a source rectangle not at the
// image's origin) through an image shader and its raster pipeline, each
// pixel through its portable stages (projects/webkit/skia.mlx: no vector
// registers): a whole image at whole pixels is a sprite, rows copied or
// blended (SkSpriteBlitter, the port's row blends: SkiaRoutinesMlx.cpp).
// What shows is the same.
//
// A frame's first drawing is the fill of all that it paints (paint(): the
// damage is complete by then; nothing is drawn when there is none):
// WILLPAINT is told of it before, the region in the target's pixels, null
// for the whole.
//
// On the CPU that fill waits: the page's tiles, opaque sprites, mostly
// follow and cover all of it, so what they cover is not filled first. The
// rest of it (M_REST) is filled before anything else is drawn, whatever it
// is (each onDraw… here, and a layer's begin), and at the end: what is
// drawn over the fill finds it.
class MlxCompositingCanvas final : public SkCanvasVirtualEnforcer<SkNWayCanvas> {
    using Base = SkCanvasVirtualEnforcer<SkNWayCanvas>;
public:
    MlxCompositingCanvas(SkCanvas& target, NOESCAPE const Function<void(const SkRegion*)>& willPaint)
        : Base(target.imageInfo().width(), target.imageInfo().height())
        , m_willPaint(willPaint)
    {
        addCanvas(&target);
        setMatrix(target.getLocalToDevice());
    }

    ~MlxCompositingCanvas() override { fillRest(); }

private:
    // The frame's first drawing, REGION (null: all of it) filled with
    // PAINT; whether the fill waits.
    bool begin(const SkRegion* region, const SkPaint& paint)
    {
        if (std::exchange(m_begun, true))
            return false;
        if (m_willPaint)
            m_willPaint(region);
        // (Pixels set to one colour, by a canvas of their own later, when
        // this one's clip and matrix are others.)
        auto& target = *fList[0];
        auto frame = SkIRect::MakeSize(target.getBaseLayerSize());
        SkPixmap pixels;
        if (paint.asBlendMode() != SkBlendMode::kSrc || paint.getStyle() != SkPaint::kFill_Style || paint.getShader() || paint.getMaskFilter() || paint.getPathEffect() || paint.getImageFilter())
            return false;
        if ((region && !getTotalMatrix().isIdentity()) || !target.isClipRect() || target.getDeviceClipBounds() != frame || !target.peekPixels(&pixels))
            return false;
        m_ground = SkCanvas::MakeRasterDirect(pixels.info(), pixels.writable_addr(), pixels.rowBytes());
        if (!m_ground)
            return false;
        m_fill = paint;
        m_rest.setRect(frame);
        if (region)
            m_rest.op(*region, SkRegion::kIntersect_Op);
        return true;
    }

    void fillRest()
    {
        if (m_rest.isEmpty())
            return;
        m_ground->drawRegion(m_rest, m_fill);
        m_rest.setEmpty();
    }

    // Before IMAGE's part SOURCE is drawn on TARGET with PAINT, a sprite
    // that its clip leaves whole pixels of: they need no fill when each is
    // set whatever was there.
    void willDrawSprite(SkCanvas& target, const SkImage& image, const SkRect& source, const SkPaint& paint)
    {
        if (m_rest.isEmpty() || target.isClipEmpty())
            return;
        if (setsPixels(image, source, paint) && target.isClipRect())
            m_rest.op(target.getDeviceClipBounds(), SkRegion::kDifference_Op);
        else
            fillRest();
    }

    // Whether IMAGE's part SOURCE drawn with PAINT, a sprite, sets each
    // pixel whatever was there.
    static bool setsPixels(const SkImage& image, const SkRect& source, const SkPaint& paint)
    {
        auto mode = paint.asBlendMode();
        return image.isOpaque() && (!image.isLazyGenerated() || MlxPicture::isOne(image)) && SkRect::Make(image.bounds()).contains(source)
            && paint.getAlphaf() == 1 && !paint.getColorFilter() && !paint.getImageFilter() && (mode == SkBlendMode::kSrcOver || mode == SkBlendMode::kSrc);
    }

    void onDrawPaint(const SkPaint& paint) override
    {
        if (begin(nullptr, paint))
            return;
        fillRest();
        SkNWayCanvas::onDrawPaint(paint);
    }

    void onDrawRegion(const SkRegion& region, const SkPaint& paint) override
    {
        if (begin(&region, paint))
            return;
        fillRest();
        SkNWayCanvas::onDrawRegion(region, paint);
    }

    // (A region of one rectangle is drawn as that.)
    void onDrawRect(const SkRect& rect, const SkPaint& paint) override
    {
        if (!m_begun) {
            SkRegion region(rect.roundOut());
            if (begin(&region, paint))
                return;
        }
        fillRest();
        SkNWayCanvas::onDrawRect(rect, paint);
    }

    SaveLayerStrategy getSaveLayerStrategy(const SaveLayerRec& layer) override { fillRest(); return SkNWayCanvas::getSaveLayerStrategy(layer); }
    bool onDoSaveBehind(const SkRect* bounds) override { fillRest(); return SkNWayCanvas::onDoSaveBehind(bounds); }
    void onDrawBehind(const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawBehind(paint); }
    void onDrawPoints(PointMode mode, size_t count, const SkPoint points[], const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawPoints(mode, count, points, paint); }
    void onDrawOval(const SkRect& rect, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawOval(rect, paint); }
    void onDrawArc(const SkRect& rect, SkScalar start, SkScalar sweep, bool center, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawArc(rect, start, sweep, center, paint); }
    void onDrawRRect(const SkRRect& rect, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawRRect(rect, paint); }
    void onDrawDRRect(const SkRRect& outer, const SkRRect& inner, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawDRRect(outer, inner, paint); }
    void onDrawPath(const SkPath& path, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawPath(path, paint); }
    void onDrawGlyphRunList(const sktext::GlyphRunList& list, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawGlyphRunList(list, paint); }
    void onDrawTextBlob(const SkTextBlob* blob, SkScalar x, SkScalar y, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawTextBlob(blob, x, y, paint); }
    void onDrawSlug(const sktext::gpu::Slug* slug, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawSlug(slug, paint); }
    void onDrawPatch(const SkPoint cubics[12], const SkColor colors[4], const SkPoint texCoords[4], SkBlendMode mode, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawPatch(cubics, colors, texCoords, mode, paint); }
    void onDrawVerticesObject(const SkVertices* vertices, SkBlendMode mode, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawVerticesObject(vertices, mode, paint); }
    void onDrawMesh(const SkMesh& mesh, sk_sp<SkBlender> blender, const SkPaint& paint) override { fillRest(); SkNWayCanvas::onDrawMesh(mesh, WTF::move(blender), paint); }
    void onDrawShadowRec(const SkPath& path, const SkDrawShadowRec& shadow) override { fillRest(); SkNWayCanvas::onDrawShadowRec(path, shadow); }
    void onDrawEdgeAAQuad(const SkRect& rect, const SkPoint clip[4], QuadAAFlags edges, const SkColor4f& color, SkBlendMode mode) override { fillRest(); SkNWayCanvas::onDrawEdgeAAQuad(rect, clip, edges, color, mode); }
    void onDrawImage2(const SkImage* image, SkScalar x, SkScalar y, const SkSamplingOptions& sampling, const SkPaint* paint) override { fillRest(); SkNWayCanvas::onDrawImage2(image, x, y, sampling, paint); }
    void onDrawImageLattice2(const SkImage* image, const Lattice& lattice, const SkRect& destination, SkFilterMode filter, const SkPaint* paint) override { fillRest(); SkNWayCanvas::onDrawImageLattice2(image, lattice, destination, filter, paint); }
    void onDrawAtlas2(const SkImage* image, const SkRSXform transforms[], const SkRect sources[], const SkColor colors[], int count, SkBlendMode mode, const SkSamplingOptions& sampling, const SkRect* cull, const SkPaint* paint) override { fillRest(); SkNWayCanvas::onDrawAtlas2(image, transforms, sources, colors, count, mode, sampling, cull, paint); }
    void onDrawPicture(const SkPicture* picture, const SkMatrix* matrix, const SkPaint* paint) override { fillRest(); SkNWayCanvas::onDrawPicture(picture, matrix, paint); }
    void onDrawDrawable(SkDrawable* drawable, const SkMatrix* matrix) override { fillRest(); SkNWayCanvas::onDrawDrawable(drawable, matrix); }
    // (Nothing painted.)
    void onDrawAnnotation(const SkRect& rect, const char key[], SkData* value) override { SkNWayCanvas::onDrawAnnotation(rect, key, value); }

    static bool whole(const SkRect& rect)
    {
        return rect.fLeft == std::floor(rect.fLeft) && rect.fTop == std::floor(rect.fTop) && rect.fRight == std::floor(rect.fRight) && rect.fBottom == std::floor(rect.fBottom);
    }

    // Whether SOURCE's pixels go to DESTINATION one for one, at whole
    // pixels, under MATRIX (this canvas's and the entry's own).
    bool asSprite(const SkMatrix& matrix, const SkRect& source, const SkRect& destination) const
    {
        if (!matrix.isTranslate() || matrix.getTranslateX() != std::floor(matrix.getTranslateX()) || matrix.getTranslateY() != std::floor(matrix.getTranslateY()))
            return false;
        return source.width() == destination.width() && source.height() == destination.height() && whole(source) && whole(destination);
    }

    void drawPart(const SkImage* image, const SkMatrix* preView, const SkRect& source, const SkRect& destination, const SkPaint& paint)
    {
        for (int i = 0; i < fList.size(); ++i) {
            SkCanvas* target = fList[i];
            SkAutoCanvasRestore restore(target, true);
            if (preView)
                target->concat(*preView);
            target->clipRect(destination);
            willDrawSprite(*target, *image, source, paint);
            target->drawImage(image, destination.fLeft - source.fLeft, destination.fTop - source.fTop, SkSamplingOptions(), &paint);
        }
    }

    void onDrawImageRect2(const SkImage* image, const SkRect& source, const SkRect& destination, const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint) override
    {
        if (!image || !asSprite(getTotalMatrix(), source, destination) || (paint && (paint->getMaskFilter() || paint->getShader()))) {
            fillRest();
            SkNWayCanvas::onDrawImageRect2(image, source, destination, sampling, paint, constraint);
            return;
        }
        SkPaint plain = paint ? *paint : SkPaint();
        plain.setAntiAlias(false);
        drawPart(image, nullptr, source, destination, plain);
    }

    // A set of images drawn by the painting's threads, an entry each, when
    // that can be: a large layer that moves is a millisecond of drawing for
    // each of its tiles, one after the other on the compositor's thread
    // (one tile shared out is done sooner than another processor wakes up).
    // It can be when the entries draw apart from each other, each its own
    // pixels of the frame, so that their order does not show: they are
    // moved and scaled only, under a clip of one rectangle, and the places
    // their pixels go to (an entry without antialiasing fills the pixels
    // whose centres it covers) do not meet. Each is drawn by a canvas of its
    // own on the frame's pixels. False: nothing was done.
    bool drawShared(const ImageSetEntry set[], int count, const SkMatrix preViewMatrices[], const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint)
    {
        // (So many pixels are about a millisecond's.)
        static constexpr int mostEntries = 256;
        static constexpr int64_t fewestPixels = 512 * 1024;
        if (count < 2 || count > mostEntries || fList.size() != 1 || MlxPaintWorkers::singleton().forSharing() < 2)
            return false;
        SkCanvas& target = *fList[0];
        if (!target.isClipRect())
            return false;
        const SkIRect clip = target.getDeviceClipBounds();
        struct Entry {
            SkIRect place;
            bool sprite;
        };
        Vector<Entry, 64> entries;
        int64_t pixels = 0;
        for (int i = 0; i < count; ++i) {
            const auto& entry = set[i];
            SkMatrix matrix = getTotalMatrix();
            if (entry.fMatrixIndex >= 0)
                matrix.preConcat(preViewMatrices[entry.fMatrixIndex]);
            // (Its pixels are there whoever draws it: an image of pixels, or
            // a picture, which makes them for the thread that asks first.
            // Not asked where they are: a picture's would stay for good.)
            if (!entry.fImage || (entry.fImage->isLazyGenerated() && !MlxPicture::isOne(*entry.fImage)) || !matrix.isScaleTranslate() || matrix.getScaleX() <= 0 || matrix.getScaleY() <= 0)
                return false;
            bool sprite = asSprite(matrix, entry.fSrcRect, entry.fDstRect);
            SkRect drawn = matrix.mapRect(entry.fDstRect);
            SkIRect place = sprite || entry.fAAFlags == kNone_QuadAAFlags ? drawn.round() : drawn.roundOut().makeOutset(1, 1);
            if (!place.intersect(clip))
                place.setEmpty();
            for (const auto& other : entries) {
                if (SkIRect::Intersects(place, other.place))
                    return false;
            }
            pixels += static_cast<int64_t>(place.width()) * place.height();
            entries.append({ place, sprite });
        }
        if (pixels < fewestPixels)
            return false;
        SkImageInfo info;
        size_t rowBytes = 0;
        SkIPoint origin { };
        void* frame = target.accessTopLayerPixels(&info, &rowBytes, &origin);
        if (!frame || origin.fX || origin.fY)
            return false;

        SkPaint plain = paint ? *paint : SkPaint();
        plain.setAntiAlias(false);
        // (The fill that waits: sprites that set their pixels leave less of
        // it, anything else is drawn over it.)
        for (int i = 0; i < count && !m_rest.isEmpty(); ++i) {
            SkPaint entryPaint = plain;
            entryPaint.setAlphaf(plain.getAlphaf() * set[i].fAlpha);
            if (entries[i].sprite && setsPixels(*set[i].fImage, set[i].fSrcRect, entryPaint))
                m_rest.op(entries[i].place, SkRegion::kDifference_Op);
            else
                fillRest();
        }

        const SkMatrix total = getTotalMatrix();
        auto draw = [&](size_t i) {
            const auto& entry = set[i];
            if (entries[i].place.isEmpty())
                return;
            auto canvas = SkCanvas::MakeRasterDirect(info, frame, rowBytes);
            if (!canvas)
                return;
            canvas->clipIRect(clip);
            canvas->setMatrix(total);
            if (!entries[i].sprite) {
                canvas->experimental_DrawEdgeAAImageSet(&entry, 1, nullptr, preViewMatrices, sampling, paint, constraint);
                return;
            }
            if (entry.fMatrixIndex >= 0)
                canvas->concat(preViewMatrices[entry.fMatrixIndex]);
            canvas->clipRect(entry.fDstRect);
            SkPaint entryPaint = plain;
            entryPaint.setAlphaf(plain.getAlphaf() * entry.fAlpha);
            canvas->drawImage(entry.fImage.get(), entry.fDstRect.fLeft - entry.fSrcRect.fLeft, entry.fDstRect.fTop - entry.fSrcRect.fTop, SkSamplingOptions(), &entryPaint);
        };
        MlxPaintWorkers::singleton().share(count, draw);
        return true;
    }

    void onDrawEdgeAAImageSet2(const ImageSetEntry set[], int count, const SkPoint clips[], const SkMatrix preViewMatrices[], const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint) override
    {
        bool clipped = false;
        for (int i = 0; i < count; ++i)
            clipped |= set[i].fHasClip;
        if (clipped || (paint && (paint->getMaskFilter() || paint->getShader()))) {
            fillRest();
            SkNWayCanvas::onDrawEdgeAAImageSet2(set, count, clips, preViewMatrices, sampling, paint, constraint);
            return;
        }
        if (drawShared(set, count, preViewMatrices, sampling, paint, constraint))
            return;
        for (int i = 0; i < count; ++i) {
            const auto& entry = set[i];
            const SkMatrix* preView = entry.fMatrixIndex >= 0 ? &preViewMatrices[entry.fMatrixIndex] : nullptr;
            SkMatrix matrix = getTotalMatrix();
            if (preView)
                matrix.preConcat(*preView);
            if (!entry.fImage || !asSprite(matrix, entry.fSrcRect, entry.fDstRect)) {
                fillRest();
                SkNWayCanvas::onDrawEdgeAAImageSet2(&entry, 1, nullptr, preViewMatrices, sampling, paint, constraint);
                continue;
            }
            SkPaint plain = paint ? *paint : SkPaint();
            plain.setAntiAlias(false);
            plain.setAlphaf(plain.getAlphaf() * entry.fAlpha);
            drawPart(entry.fImage.get(), preView, entry.fSrcRect, entry.fDstRect, plain);
        }
    }

    const Function<void(const SkRegion*)>& m_willPaint;
    bool m_begun { false };
    // The frame's fill that waits: where, how, and the canvas for it.
    SkRegion m_rest;
    SkPaint m_fill;
    std::unique_ptr<SkCanvas> m_ground;
};

bool MlxLayerTreeHost::paintFrame(SkCanvas& frameCanvas, std::optional<Damage>& frameDamage, bool targetValid, NOESCAPE const Function<void(const SkRegion*)>& willPaint)
{
    mlxBeginFilterFrame();
    MlxCompositingCanvas canvas(frameCanvas, willPaint);
    return paintLayers(canvas, frameDamage, targetValid);
}

bool MlxLayerTreeHost::paintFrameOnCard(SkCanvas& frameCanvas, uint32_t* pixels, bool pages, const uint32_t* last, std::optional<Damage>& frameDamage, NOESCAPE const Function<void(const SkRegion*)>& willPaint)
{
    mlxBeginFilterFrame();
    auto size = frameCanvas.getBaseLayerSize();
    bool running = paintLayers(m_card->begin(IntSize(size.width(), size.height())), frameDamage, last);
    m_card->finish(pixels, pages, last, willPaint, [&](const SkPicture& picture) {
        MlxCompositingCanvas canvas(frameCanvas, willPaint);
        picture.playback(&canvas);
    });
    return running;
}

bool MlxLayerTreeHost::paintLayers(SkCanvas& canvas, std::optional<Damage>& frameDamage, bool targetValid)
{
    auto& root = m_rootLayer->ensureSkiaTarget();
    root.setTransform({ });
    mlxPrepareRasterMasks(root);
    std::optional<Damage> prior;
    if (targetValid)
        prior = Damage(IntSize(canvas.getBaseLayerSize().width(), canvas.getBaseLayerSize().height()));
    // (Forced dark: the layers' contents were painted dark as they were
    // recorded (SkiaPaintingEngineMlx.cpp), and a layer of one colour got it
    // dark (MlxDarkPage::didFlush): what is left is the canvas under them.)
    SkColor ground = m_forcedDark.load() ? mlxForcedDarkColor(SkColors::kWhite).toSkColor() : m_ground.load();
    canvas.save();
    bool running = root.paint(canvas, frameDamage, prior, ground);
    canvas.restore();
    return running;
}

MlxLayerTreeHost::Frame MlxLayerTreeHost::Frame::ofSize(const IntSize& size)
{
    return { MlxFramePixels(static_cast<size_t>(size.width()) * size.height()), size };
}

// The frame to be painted: its SIZE, and whether it may paint only what
// changed since the last one. (A whole frame wanted from here on is the
// next one.)
bool MlxLayerTreeHost::beginFrame(IntSize& size)
{
    bool valid;
    {
        Locker locker { m_frameLock };
        size = m_size;
        valid = std::exchange(m_frameValid, true);
    }
    if (size.isEmpty()) {
        Locker root { m_rootLayer->lock() };
        size = IntSize(m_rootLayer->size());
    }
    if (size.isEmpty()) {
        Locker locker { m_frameLock };
        m_frame = { };
        m_target = { };
        m_frameValid = false;
        m_frameReadable = false;
    }
    return valid && m_frame.size == size;
}

// A frame of SIZE painted into the target, only its damage when the last
// one is VALID; false when it painted nothing (the last frame is this one
// too).
bool MlxLayerTreeHost::paintTarget(const IntSize& size, bool valid, std::optional<Damage>& damage, bool& running)
{
    if (m_target.size != size) {
        m_target = Frame::ofSize(size);
        m_targetStale.setRect(SkIRect::MakeWH(size.width(), size.height()));
    }
    auto info = SkImageInfo::MakeN32Premul(size.width(), size.height());
    auto surface = SkSurfaces::WrapPixels(info, m_target.pixels.mutableSpan().data(), static_cast<size_t>(size.width()) * 4);
    if (!surface) {
        Locker locker { m_frameLock };
        m_frameValid = false;
        return false;
    }
    bool painted = false;
    Function<void(const SkRegion*)> willPaint = [&](const SkRegion* region) {
        painted = true;
        completeTarget(region);
    };
    if (m_card && m_card->ready())
        running = paintFrameOnCard(*surface->getCanvas(), m_target.pixels.mutableSpan().data(), true, valid ? m_frame.pixels.span().data() : nullptr, damage, willPaint);
    else
        running = paintFrame(*surface->getCanvas(), damage, valid, willPaint);
    return painted;
}

// PAINTED (null: all of it) is painted next into the target: what else in
// it is not the last frame's is copied from there, and once this frame is
// handed over the pixels that were the last one's lack what was painted.
void MlxLayerTreeHost::completeTarget(const SkRegion* painted)
{
    SkRegion whole(SkIRect::MakeWH(m_target.size.width(), m_target.size.height()));
    if (painted) {
        m_targetStale.op(*painted, SkRegion::kDifference_Op);
        size_t width = m_target.size.width();
        for (SkRegion::Iterator each(m_targetStale); !each.done(); each.next()) {
            const auto& rect = each.rect();
            for (int y = rect.fTop; y < rect.fBottom; ++y)
                memcpy(m_target.pixels.mutableSpan().data() + y * width + rect.fLeft, m_frame.pixels.span().data() + y * width + rect.fLeft, static_cast<size_t>(rect.width()) * 4);
        }
        whole.op(*painted, SkRegion::kIntersect_Op);
    }
    m_targetStale = whole;
}

template<typename Rects>
void MlxLayerTreeHost::addDamageLocked(const Rects& rects)
{
    for (const auto& rect : rects) {
        if (m_frameDamage.size() >= 32) {
            m_frameDamageFull = true;
            break;
        }
        if (!rect.isEmpty())
            m_frameDamage.append(rect);
    }
}

// The window has a frame to take. (Under the frame's lock, as its take is:
// the time line has the two in the order they happened.)
void MlxLayerTreeHost::sayNewFrameLocked()
{
    m_newFrame = true;
    MLX_CHAIN("compositor", "frame: handed to the window");
}

// The frame painted made the last one by FINISH, under the lock, its
// DAMAGE (none: all of it) added to what the embedder has not taken yet.
// (Not to be taken when a whole one was wanted meanwhile: that one
// follows.) How long the lock was waited for.
Seconds MlxLayerTreeHost::handOver(const std::optional<Damage>& damage, NOESCAPE const Function<void()>& finish)
{
    auto asked = MonotonicTime::now();
    Locker locker { m_frameLock };
    Seconds waited = MonotonicTime::now() - asked;
    finish();
    if (damage)
        addDamageLocked(*damage);
    else
        m_frameDamageFull = true;
    if (m_frameValid) {
        m_frameReadable = true;
        sayNewFrameLocked();
    }
    m_hasFrame = true;
    return waited;
}

// (Queued only with a look at m_alive, on the compositor's queue: a scroll or
// a fetch that ends while the page goes may still ask for a frame, behind the
// job that lets the compositor go, and the host is deleted after that one.)
void MlxLayerTreeHost::renderFrame()
{
    OptionSet<CompositionReason> reasons;
    bool notify = false;
    FrameRecord record;
    {
        Locker locker { m_stateLock };
        m_frameScheduled = false;
        if (!m_visible.load() || m_invalidated || m_compositorGone.load())
            return;
        if (frameWaitsForCardLocked())
            return;
        reasons = std::exchange(m_reasons, { });
        record.asked = m_asked;
        if (reasons.contains(CompositionReason::AsyncScrolling))
            ++m_framesForScrolls;
        if (reasons.contains(CompositionReason::RenderingUpdate)) {
            if (m_pendingTiles.load()) {
                // (Its tiles still painting: the update's frame waits.)
                waitForTilesLocked();
                reasons.remove(CompositionReason::RenderingUpdate);
                addReasonLocked(CompositionReason::RenderingUpdate, record.asked);
            } else {
                notify = std::exchange(m_notifyRenderingUpdate, false);
                record.tiles = std::exchange(m_waitedForTiles, 0_s);
            }
        }
        m_frameInProgress = true;
    }
    MlxPaintingTime time;
    MLX_CHAIN("compositor", "frame begins (reasons %x%s, asked %.1f ms ago)", static_cast<unsigned>(reasons.toRaw()), notify ? ", an update's" : "", (MonotonicTime::now() - record.asked).milliseconds());
    if (notify) {
        RunLoop::mainSingleton().dispatch([this, alive = m_alive] {
            if (!alive->load())
                return;
            if (RefPtr page = m_page.get())
                page->willStartRenderingUpdateDisplay();
        });
    }
    auto started = MonotonicTime::now();
    // (Given up since the last frame, by another page's compositor.)
    if (m_onGPU && (mlxGPUGivenUp() || !m_gpu->context->makeContextCurrent()))
        stopComposingOnGPU();
    else
        flushCompositingState(reasons);
    auto flushed = MonotonicTime::now();
    MLX_CHAIN("compositor", "frame: the layers' state and tiles taken");
    if (notify && !mlxChainIsSerial()) {
        RunLoop::mainSingleton().dispatch([this, alive = m_alive] {
            if (alive->load())
                didTakeRenderingUpdate();
        });
    }

    bool running = false;
    bool handedOver = true;
    // (Whether the frame changed a pixel, where that is known.)
    bool seen = true;
    MonotonicTime locked;
    MonotonicTime composed;
    if (m_compositorGone.load()) {
        handedOver = false;
        locked = flushed;
        composed = flushed;
    } else if (m_asynchronousReads) {
        renderFrameOnGPU(running, locked, composed, record);
        seen = record.pixels;
    } else {
        IntSize size;
        bool valid = beginFrame(size);
        locked = MonotonicTime::now();
        std::optional<Damage> damage = Damage(size);
        Function<void()> finish;
        if (size.isEmpty())
            handedOver = false;
        else if (m_onGPU) {
            // (What changed read back into the frame, all of it when it
            // was not valid: in one read, the damage's bounds, since
            // each read waits for the GPU. Presented directly: the
            // embedder's take of the frame copies it on the GPU into
            // the window's buffer.)
            handedOver = paintFrameOnGPU(size, damage, valid, running);
            IntRect changed = valid && damage ? damage->bounds() : IntRect({ }, size);
            if (handedOver)
                handedOver = m_presentsDirectly ? m_gpu->holds() : m_gpu->readRows(changed);
            composed = MonotonicTime::now();
            if (!handedOver)
                stopComposingOnGPU();
            finish = [this, size, changed] {
                if (m_frame.size != size)
                    m_frame = Frame::ofSize(size);
                if (!m_presentsDirectly)
                    m_gpu->putRows(changed, m_frame.pixels.mutableSpan().data(), size.width());
            };
        } else {
            handedOver = paintTarget(size, valid, damage, running);
            seen = handedOver;
            finish = [&] {
                std::swap(m_frame, m_target);
            };
        }
        if (!valid)
            damage = std::nullopt;
        if (damage && damage->isEmpty())
            seen = false;
        if (handedOver) {
            record.painted(size, damage);
            record.wait = handOver(damage, finish);
        }
    }
    auto painted = MonotonicTime::now();
    m_animationsRunning = running;
    if (m_onGPU && !m_compositorGone.load() && m_countsTextures.load() && MonotonicTime::now() - m_texturesCounted >= 500_ms) {
        // (Texture names are handed out lowest first and reused: the
        // count ends after a run of names that are none.)
        m_texturesCounted = MonotonicTime::now();
        unsigned count = 0;
        for (GLuint name = 1, misses = 0; misses < 1024; ++name) {
            if (glIsTexture(name)) {
                ++count;
                misses = 0;
            } else
                ++misses;
        }
        m_textures = count;
    }
    if (!m_onGPU)
        m_cardComposed = m_card && m_card->composed();
    static bool traceFrames = getenv("MLX_TRACE_COMPOSITOR");
    record.flush = flushed - started;
    record.paint = painted - locked - record.wait;
    record.wait += locked - flushed;
    if (traceFrames) {
        if (m_onGPU)
            fprintf(stderr, "compositor frame (gpu) flush %.1f wait %.1f paint %.1f ms (read back %.1f), tiles %.1f ms, damage %dx%d\n", record.flush.milliseconds(), record.wait.milliseconds(), record.paint.milliseconds(), (painted - composed).milliseconds(), record.tiles.milliseconds(), record.damage.width(), record.damage.height());
        else
            fprintf(stderr, "compositor frame (%s) flush %.1f wait %.1f paint %.1f ms, tiles %.1f ms, damage %dx%d\n", m_card && m_card->composed() ? "card" : "cpu", record.flush.milliseconds(), record.wait.milliseconds(), record.paint.milliseconds(), record.tiles.milliseconds(), record.damage.width(), record.damage.height());
    }
    MLX_CHAIN("compositor", "frame ends: %s (flush %.1f, paint %.1f ms, damage %dx%d)", !handedOver ? "nothing to hand over" : m_asynchronousReads ? "its pixels are read back" : "handed over", record.flush.milliseconds(), record.paint.milliseconds(), record.damage.width(), record.damage.height());
    countFrame(WTF::move(record));
    if (!m_onGPU)
        restLater();
    if (!m_asynchronousReads && handedOver)
        sayFrameReady();
    {
        Locker locker { m_stateLock };
        m_frameInProgress = false;
        m_lastFrameEnded = MonotonicTime::now();
        if (seen)
            m_lastFrameSeen = m_lastFrameEnded;
        if (seen || !reasons.containsOnly({ CompositionReason::Animation }))
            m_framesUnseen = 0;
        else if (m_framesUnseen < framesUnseenBeforeRest)
            ++m_framesUnseen;
        if (running)
            addReasonLocked(CompositionReason::Animation, m_lastFrameEnded);
        if (!m_reasons.isEmpty()) {
            beginNextUpdatesFrameLocked();
            scheduleFrameLocked();
        }
    }
    if (notify) {
        RunLoop::mainSingleton().dispatch([this, alive = m_alive] {
            if (alive->load())
                didCompositeRenderingUpdate();
        });
    }
}

// A frame on the GPU with asynchronous reads: composed without the
// frame's lock (the embedder's take of the last frame does not wait for
// it), what changed read into a buffer (the whole when the framebuffer did
// not hold the last frame), and the reads the GPU is done with taken into
// the frame, each a frame ready; those still going taken the next frame,
// or by a poll of the compositor thread every millisecond until they are.
void MlxLayerTreeHost::renderFrameOnGPU(bool& running, MonotonicTime& locked, MonotonicTime& composed, FrameRecord& record)
{
    takeReads(false);
    if (m_compositorGone.load()) {
        locked = composed = MonotonicTime::now();
        return;
    }
    IntSize size;
    bool valid = beginFrame(size);
    if (size != m_frame.size) {
        auto frame = Frame::ofSize(size);
        Locker locker { m_frameLock };
        m_frame = WTF::move(frame);
        m_frameReadable = false;
    }
    locked = MonotonicTime::now();
    composed = locked;
    if (size.isEmpty() || !m_gpu)
        return;
    std::optional<Damage> damage = Damage(size);
    if (!paintFrameOnGPU(size, damage, valid, running)) {
        stopComposingOnGPU();
        return;
    }
    composed = MonotonicTime::now();
    bool full = !valid || !damage;
    Vector<IntRect> rects;
    if (!full) {
        for (const auto& rect : *damage) {
            if (rects.size() >= 32) {
                full = true;
                break;
            }
            if (!rect.isEmpty())
                rects.append(rect);
        }
    }
    IntRect changed = full ? IntRect({ }, size) : damage->bounds();
    record.painted(size, full ? std::nullopt : damage);
    // (Every buffer busy: the oldest read waited for.)
    if (m_gpu->readCount == GPUCompositor::maximumReads)
        takeReads(true);
    if (m_compositorGone.load())
        return;
    if (!m_gpu->startRead(changed, size, full, WTF::move(rects))) {
        // (Not one of them done in all that time: what this frame changed
        // is read with a later one, whole.)
        Locker locker { m_frameLock };
        m_frameValid = false;
    } else if (!m_gpu->holds()) {
        stopComposingOnGPU();
        return;
    }
    takeReads(false);
    if (!m_compositorGone.load() && m_gpu->readsPending())
        scheduleReadPoll();
}

// The reads done taken into the frame, oldest first (WAIT: the oldest
// waited for).
void MlxLayerTreeHost::takeReads(bool wait)
{
    if (!m_gpu || m_compositorGone.load())
        return;
    bool holds = true;
    auto take = [&](const GPUCompositor::Read& read, const uint32_t* pixels) {
        bool nothing = !pixels && !read.rect.isEmpty();
        if (nothing)
            holds = m_gpu->holds();
        Locker locker { m_frameLock };
        if (nothing || read.frameSize != m_frame.size) {
            // (No pixels came of it: the frame stays the last one, and
            // the next is a whole one. Or it is of a size the window had
            // before: the next, of this size, follows.)
            if (read.frameSize == m_frame.size)
                m_frameValid = false;
            MLX_CHAIN("compositor", "frame: read back for nothing");
            return;
        }
        if (pixels)
            GPUCompositor::copySwapped(pixels, read.rect, m_frame.pixels.mutableSpan().data(), m_frame.size.width());
        if (read.full)
            m_frameDamageFull = true;
        else
            addDamageLocked(read.damage);
        m_frameReadable = true;
        sayNewFrameLocked();
        m_hasFrame = true;
    };
    while (m_gpu->finishRead(std::exchange(wait, false), take)) {
        if (!holds) {
            stopComposingOnGPU();
            return;
        }
        sayFrameReady();
    }
}

void MlxLayerTreeHost::scheduleReadPoll()
{
    if (std::exchange(m_readPollScheduled, true))
        return;
    m_compositorQueue->dispatchAfter(1_ms, [this, alive = m_alive] {
        if (!alive->load())
            return;
        m_readPollScheduled = false;
        if (!m_gpu || m_compositorGone.load())
            return;
        if (!m_gpu->context->makeContextCurrent()) {
            stopComposingOnGPU();
            return;
        }
        takeReads(false);
        if (!m_compositorGone.load() && m_gpu->readsPending())
            scheduleReadPoll();
    });
}

// On the compositor's thread: no frame of the GPU's is shown from here on.
// The last one stays, read back, until the next compositor's first
// (presented directly it is the window's alone: presentFrame).
void MlxLayerTreeHost::stopComposingOnGPU()
{
    GLenum error = m_gpu ? m_gpu->error : GL_NO_ERROR;
    if (m_compositorGone.exchange(true))
        return;
    if (error == GL_NO_ERROR)
        mlxGiveUpGPU("its context was lost");
    {
        Locker locker { m_frameLock };
        m_frameValid = false;
        if (m_presentsDirectly)
            m_frameReadable = false;
    }
    RunLoop::mainSingleton().dispatch([this, alive = m_alive, error] {
        if (alive->load())
            goOnAfterGPU(error);
    });
}

// The page after a frame of the GPU's that is not shown. ERROR, GL's: the
// driver refused something of this page's, or had no room for it, and the
// card is there for the others and for its next frame. What the frame should
// have left in the card's memory is not there, so the page's compositor and
// its layers begin anew: on the GPU at once, and when it happens again within
// a minute on the CPU, for half a minute and then twice as long each time.
// None: the GPU is given up, and the page goes to the CPU until it is back.
void MlxLayerTreeHost::goOnAfterGPU(unsigned error)
{
    if (!m_page || m_invalidated || !m_onGPU || !m_compositorGone.load())
        return;
    if (error) {
        if (MonotonicTime::now() - m_gpuSince > 1_min)
            m_errorsInARow = 0;
        auto why = makeString(errorInWords(error), " (GL error 0x"_s, hex(error, 4, Lowercase), ") in a frame of this page"_s);
        if (!m_errorsInARow++)
            sayOfPage(makeString("compositor: "_s, why, ": it is begun anew on the graphics card"_s));
        else {
            m_compositingReason = WTF::move(why);
            waitForGPU();
        }
    }
    changeCompositor();
}

// What happened to one page's compositor: on standard error always, in the
// system's log the first few times (it takes a few lines of a process, and
// what happens to the GPU as a whole is to be read there too).
void MlxLayerTreeHost::sayOfPage(const String& line)
{
    static unsigned said = 0;
    fprintf(stderr, "%s\n", line.utf8().data());
    if (++said <= 3)
        mlxNoteOfGPU(line.utf8().data());
}

// This page alone on the CPU, for m_compositingReason, and back after a
// pause.
void MlxLayerTreeHost::waitForGPU()
{
    unsigned times = std::min(m_errorsInARow > 1 ? m_errorsInARow - 2 : 0, 10u);
    Seconds pause = std::min<Seconds>(10_min, 30_s * (1 << times));
    m_whyNotGPU = m_compositingReason;
    m_gpuAgainAt = MonotonicTime::now() + pause;
    sayOfPage(makeString("compositor: "_s, m_whyNotGPU, ": it goes on on the processor, and is tried on the graphics card again in "_s, static_cast<int>(pause.seconds()), " s"_s));
    // (A page that is composed when it is asked for, Synchronous, stays.)
    if (m_mode == Mode::Threaded) {
        RunLoop::mainSingleton().dispatchAfter(pause + 10_ms, [this, alive = m_alive] {
            if (alive->load())
                comeBackToGPU();
        });
    }
}

// The GPU is given up and its pause over: what this page still has of it
// goes. One that is shown goes on on the CPU now (nothing in it changed since
// the loss, or it would have); one that is not has no compositor until it is.
void MlxLayerTreeHost::letGoOfGPU()
{
    if (!m_onGPU || m_invalidated)
        return;
    if (m_visible.load())
        changeCompositor();
    else {
        Locker take { m_takeLock };
        leaveCompositor();
    }
}

// The GPU may compose this page again, as far as is known.
void MlxLayerTreeHost::comeBackToGPU()
{
    String reason;
    if (m_onGPU || m_invalidated || m_mode != Mode::Threaded || MonotonicTime::now() < m_gpuAgainAt || mlxGPUGivenUp() || !gpuCompositingWanted(reason))
        return;
    if (m_visible.load())
        changeCompositor();
    else
        m_comesBackWhenShown = true;
}

// The compositor's thread lets go of all that is its compositor's, and
// composes nothing until there is another.
void MlxLayerTreeHost::leaveCompositor()
{
    ASSERT(m_takeLock.isLocked());
    m_compositorGone = true;
    auto leave = [this] {
        if (m_gpu && m_gpu->context->makeContextCurrent()) {
            // (What this context submitted has to be done before it goes,
            // and ANGLE gives up waiting at the first submit that is
            // refused: port/angle/lost_work.cpp.)
            for (unsigned tries = 0; tries < 3; ++tries) {
                glFinish();
                if (glGetError() == GL_NO_ERROR)
                    break;
            }
        }
        commitScene();
        m_rootLayer->invalidateTarget();
        for (auto& layer : m_committedLayers)
            layer->invalidateTarget();
        mlxForgetFilterResults();
        m_damageOwed.clear();
        m_target = { };
        m_gpu = nullptr;
        m_card = nullptr;
        m_onGPU = false;
        m_presentsDirectly = false;
        m_asynchronousReads = false;
        m_animationsRunning = false;
        m_cardComposed = false;
    };
    if (m_compositorQueue)
        m_compositorQueue->dispatchSync(WTF::move(leave));
    else
        leave();
    // (What it copied into a window's buffer is not taken any more; who
    // waits for it on another thread has its own reference and hears of it
    // when the copy ends, or has heard.)
    m_fetch = nullptr;
    m_imageBackingStores.clear();
    if (!mlxGPUGivenUp())
        mlxFreeUnusedTextures();
}

// Where the page is scrolled, for the layers of it: private to upstream's
// coordinator, which calls it for every scroll it hears of.
struct MlxReconcileScroll {
    using Type = void (AsyncScrollingCoordinator::*)(LocalFrameView&, const FloatPoint&, const std::optional<LayoutViewportOriginOrOverrideRect>&, ScrollType, ViewportRectStability, ScrollingLayerPositionAction);
    friend Type mlxPrivateMember(MlxReconcileScroll);
};
template struct MlxPrivateMember<MlxReconcileScroll, &AsyncScrollingCoordinator::reconcileScrollingState>;

// The page taken from its compositor to the one it is to have now
// (startCompositor), and its layers made anew, since a layer hands what it
// holds (its tiles, its images, its size) to a compositor once.
//
// The scrolling tree's nodes go with the layers, and new ones come. What the
// scrolling thread scrolled and the page has not heard of is taken over
// before (a wheel's last steps were lost with the graphics card), and what
// the wheel does meanwhile waits for the main thread (scrollOnThread).
void MlxLayerTreeHost::changeCompositor()
{
    RefPtr page = m_page.get();
    if (!page || m_invalidated)
        return;
    m_treeChanges = true;
    auto treeChangesNoLonger = makeScopeExit([this] { m_treeChanges = false; });
    bool scrolls;
    {
        Locker locker { m_stateLock };
        scrolls = !!m_scrollingTree;
    }
    if (scrolls) {
        // (The step it is at: it waits for the main thread only for a time.)
        BinarySemaphore done;
        ScrollingThread::dispatch([&done] { done.signal(); });
        done.wait();
        takeOverScrolls();
    }
    {
        // (Nobody takes a frame between the two compositors: m_takeLock.)
        Locker take { m_takeLock };
        leaveCompositor();
        Ref rootLayer = makeRootLayer();
        {
            Locker scene { m_sceneStateLock };
            m_rootLayer = WTF::move(rootLayer);
        }
        startCompositor();
        // (The frame there is stays the last one until the next compositor's
        // first, when it is here to be taken.)
        Locker locker { m_frameLock };
        m_frameDamageFull = true;
        m_taken.clear();
        if (m_presentsDirectly)
            m_frameReadable = false;
    }
    m_pendingResize = true;
    // (The update that waited for a frame of the last one's waits no longer.)
    {
        Locker locker { m_stateLock };
        m_reasons = { };
        m_notifyRenderingUpdate = false;
        m_waitingForTiles = false;
    }
    m_isWaitingForRenderer = false;
    m_scheduledWhileWaitingForRenderer = false;
    m_compositorGone = false;
    wantWholeFrame();
    // (Those of the pages kept to go back to too: they are loaded again.)
    BackForwardCache::singleton().removeAllItemsForPage(*page);
    auto eachView = [&](auto&& function) {
        Vector<Ref<LocalFrame>> frames;
        for (RefPtr<WebCore::Frame> frame = &page->mainFrame(); frame; frame = frame->tree().traverseNext()) {
            if (RefPtr local = dynamicDowncast<LocalFrame>(frame))
                frames.append(local.releaseNonNull());
        }
        // (A frame before the one it is in, which shows its layers.)
        for (size_t k = frames.size(); k--;) {
            CheckedPtr view = frames[k]->contentRenderer();
            if (view && view->layer())
                function(*view);
        }
    };
    eachView([](RenderView& view) {
        view.compositor().enableCompositingMode(false);
        view.compositor().clearBackingForAllLayers();
    });
    // (A layer that is not a page's element's, an overlay's, stays as it is
    // and gives this compositor nothing: it is not shown any more.)
    {
        Locker locker { m_layersLock };
        m_layers.clear();
    }
    m_didChangeLayers = true;
    page->layoutIfNeeded();
    RefPtr coordinator = dynamicDowncast<AsyncScrollingCoordinator>(page->scrollingCoordinator());
    eachView([&](RenderView& view) {
        view.layer()->setDescendantsNeedUpdateBackingAndHierarchyTraversal();
        view.layer()->setDescendantsNeedCompositingRequirementsTraversal();
        view.compositor().updateCompositingLayers(CompositingUpdateType::AfterLayout);
        // (Where a frame is scrolled its new layers hear from the scrolling
        // tree alone, the compositor's; the main thread's own, by which it
        // says what is in sight and has tiles, with the next scroll. Before
        // that the page was white where it was looked at.)
        Ref frameView = view.frameView();
        if (coordinator && coordinator->coordinatesScrollingForFrameView(frameView))
            (coordinator.get()->*mlxPrivateMember(MlxReconcileScroll { }))(frameView, frameView->scrollPosition(), std::nullopt, ScrollType::Programmatic, ViewportRectStability::Stable, ScrollingLayerPositionAction::Set);
    });
    updateRendering();
}

void MlxLayerTreeHost::setFrameReadyCallback(Function<void()>&& callback)
{
    Function<void()> before;
    {
        Locker locker { m_frameReadyLock };
        before = std::exchange(m_frameReady, WTF::move(callback));
    }
}

void MlxLayerTreeHost::sayFrameReady()
{
    Locker locker { m_frameReadyLock };
    if (m_frameReady)
        m_frameReady();
}

bool MlxLayerTreeHost::presentsDirectly() const
{
    Locker locker { m_takeLock };
    return m_presentsDirectly;
}

// What PIXELS, one of the window's buffers (STRIDE words a row), lacks of
// the last frame, of SIZE: what changed since the embedder took one, which
// every buffer lacks, and what this one was behind by already: a window's
// frames go out in its buffers in turn while the desktop's compositor keeps
// the one it shows. The caller writes it there: from then on PIXELS lacks
// nothing.
SkRegion MlxLayerTreeHost::takenLacks(uint32_t* pixels, int stride, const IntSize& size)
{
    auto whole = SkIRect::MakeWH(size.width(), size.height());
    SkRegion changed;
    if (m_frameDamageFull)
        changed.setRect(whole);
    else {
        for (const auto& rect : m_frameDamage)
            changed.op(SkIRect::MakeXYWH(rect.x(), rect.y(), rect.width(), rect.height()), SkRegion::kUnion_Op);
        changed.op(whole, SkRegion::kIntersect_Op);
    }
    for (auto& each : m_taken)
        each.lacks.op(changed, SkRegion::kUnion_Op);
    size_t index = m_taken.findIf([&](auto& each) { return each.pixels == pixels && each.stride == stride; });
    SkRegion lacks(whole);
    if (index != notFound) {
        lacks = m_taken[index].lacks;
        m_taken.removeAt(index);
    }
    m_taken.insert(0, Taken { pixels, stride, SkRegion() });
    if (m_taken.size() > 3)
        m_taken.shrink(3);
    return lacks;
}

// Whether PIXELS, a buffer frames were taken into, holds the last frame.
bool MlxLayerTreeHost::holdsLastFrame(const uint32_t* pixels, int stride) const
{
    if (m_newFrame.load() || m_frameDamageFull || !m_frameDamage.isEmpty())
        return false;
    size_t index = m_taken.findIf([&](auto& each) { return each.pixels == pixels && each.stride == stride; });
    return index != notFound && m_taken[index].lacks.isEmpty();
}

bool MlxLayerTreeHost::takeFrame(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact)
{
    Locker take { m_takeLock };
    return takeFrameLocked(pixels, width, height, stride, damage, intact);
}

bool MlxLayerTreeHost::takeFrameFromAnyThread(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact)
{
    // (The card's copy waited for on a reference of this thread's own, with
    // no lock held: the main thread may change the page's compositor
    // meanwhile, which settles the fetch as refused. Not for ever: a page
    // that goes settles none.)
    RefPtr<Fetch> fetch;
    {
        Locker take { m_takeLock };
        // (One on its way is waited for whatever is drawn: it is the card's
        // that writes there until then.)
        if (fetchingLocked() || (m_presentsDirectly && intact && fetchFrameLocked(pixels, width, height, stride, false)))
            fetch = m_fetch;
    }
    if (fetch) {
        auto until = MonotonicTime::now() + 1_s;
        while (m_alive->load() && !fetch->waitUntil(std::min(until, MonotonicTime::now() + 20_ms)) && MonotonicTime::now() < until) { }
        fetch->held = MonotonicTime::now() - fetch->asked;
    }
    Locker take { m_takeLock };
    if (fetchingLocked())
        return false;
    return takeFrameLocked(pixels, width, height, stride, damage, intact);
}

bool MlxLayerTreeHost::takeFrameLocked(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact)
{
    if (m_presentsDirectly)
        return presentFrame(pixels, width, height, stride, damage, intact);
    static bool trace = getenv("MLX_TRACE_COMPOSITOR");
    auto started = MonotonicTime::now();
    Locker locker { m_frameLock };
    MLX_CHAIN("window", "takes the frame%s", m_newFrame.load() ? "" : " (none new)");
    m_newFrame = false;
    if (!m_frameReadable || m_frame.size.isEmpty())
        return false;
    if (!intact || m_frame.size != IntSize(width, height))
        m_taken.shrink(0);
    else {
        auto lacks = takenLacks(pixels, stride, IntSize(width, height));
        size_t copied = 0;
        for (SkRegion::Iterator each(lacks); !each.done(); each.next()) {
            const auto& rect = each.rect();
            for (int y = rect.fTop; y < rect.fBottom; ++y)
                memcpy(pixels + static_cast<size_t>(y) * stride + rect.fLeft, m_frame.pixels.span().data() + static_cast<size_t>(y) * width + rect.fLeft, static_cast<size_t>(rect.width()) * 4);
            copied += static_cast<size_t>(rect.width()) * rect.height();
        }
        if (m_frameDamageFull)
            damage = { IntRect(0, 0, width, height) };
        else
            damage = WTF::move(m_frameDamage);
        m_frameDamage = { };
        m_frameDamageFull = false;
        if (copied)
            noteTaken(MonotonicTime::now() - started);
        if (trace) {
            IntRect bounds;
            for (auto& rect : damage)
                bounds.unite(rect);
            fprintf(stderr, "compositor take %.1f ms (%zu pixels copied, %zu rectangles changed, within %d,%d %dx%d)\n", (MonotonicTime::now() - started).milliseconds(), copied, damage.size(), bounds.x(), bounds.y(), bounds.width(), bounds.height());
        }
        return true;
    }
    int copyWidth = std::min(width, m_frame.size.width());
    int copyHeight = std::min(height, m_frame.size.height());
    for (int y = 0; y < height; ++y) {
        uint32_t* row = pixels + static_cast<size_t>(y) * stride;
        if (y < copyHeight) {
            memcpy(row, m_frame.pixels.span().data() + static_cast<size_t>(y) * m_frame.size.width(), static_cast<size_t>(copyWidth) * 4);
            for (int x = copyWidth; x < width; ++x)
                row[x] = m_ground.load();
        } else {
            for (int x = 0; x < width; ++x)
                row[x] = m_ground.load();
        }
    }
    if (m_frameDamageFull || m_frame.size != IntSize(width, height))
        damage = { IntRect(0, 0, width, height) };
    else
        damage = WTF::move(m_frameDamage);
    m_frameDamage = { };
    m_frameDamageFull = false;
    noteTaken(MonotonicTime::now() - started);
    if (trace)
        fprintf(stderr, "compositor take %.1f ms (copied)\n", (MonotonicTime::now() - started).milliseconds());
    return true;
}

// ---------------------------------------------------------------------
// A frame fetched: copied by the card into the window's buffer while
// neither the main thread nor the compositor's waits for the card
//
// The window asks for the frame it is about to draw (fetchFrame, main
// thread), the compositor's thread gives the card the copy between two
// frames (startFetch), a thread of its own waits for the card and tells the
// window, and the window's draw finds the frame where it is to be
// (takeFetched). Until then the window leaves its buffers alone, the page's
// next update runs, and one more frame may be composed behind the copy: the
// one after that waits until the copy is there (frameWaitsForCardLocked), so
// that no more than two are at the card.
//
// A window that turned its loop meanwhile would show the frame an update of
// the page's later, and a busy page's fewer of them: where the card is quick,
// as the last ones say, the window's thread waits for it (quickCard at
// most).
//
// What cannot be fetched, a frame of another size than the window's, the
// first in new buffers, one the card refuses, is presented as it was, waited
// for (presentFrame).

// The longest a window's draw waits for a frame that it fetches: half of the
// time between two of the display's.
static constexpr Seconds quickCard = 8_ms;

bool MlxLayerTreeHost::fetching() const
{
    Locker take { m_takeLock };
    return fetchingLocked();
}

bool MlxLayerTreeHost::fetchingLocked() const
{
    return m_fetch && m_fetch->state.load() == Fetch::State::OnItsWay;
}

bool MlxLayerTreeHost::fetchFrame(uint32_t* pixels, int width, int height, int stride)
{
    Locker take { m_takeLock };
    return fetchFrameLocked(pixels, width, height, stride, true);
}

// (WAITS FOR QUICK CARD: a loop that has to turn, the window's on the main
// thread, waits here for a card that is quick; a thread that may wait does
// so itself, with the lock let go: takeFrameFromAnyThread.)
bool MlxLayerTreeHost::fetchFrameLocked(uint32_t* pixels, int width, int height, int stride, bool waitsForQuickCard)
{
    if (fetchingLocked())
        return true;
    // (There, or refused: the draw takes it, or presents it itself.)
    if (m_fetch || !m_fetches || !m_presentsDirectly || m_compositorGone.load())
        return false;
    IntSize size(width, height);
    {
        Locker locker { m_frameLock };
        if (!m_frameReadable || m_frame.size != size || holdsLastFrame(pixels, stride))
            return false;
    }
    Ref fetch = adoptRef(*new Fetch);
    fetch->pixels = pixels;
    fetch->stride = stride;
    fetch->size = size;
    fetch->asked = MonotonicTime::now();
    m_fetch = fetch.copyRef();
    m_compositorQueue->dispatch([this, alive = m_alive, fetch = WTF::move(fetch)]() mutable {
        if (alive->load())
            startFetch(WTF::move(fetch));
        else
            fetch->settle(Fetch::State::Refused, { });
    });
    if (!waitsForQuickCard || m_fetchesTook > quickCard)
        return true;
    m_fetch->waitUntil(m_fetch->asked + quickCard);
    m_fetch->held = MonotonicTime::now() - m_fetch->asked;
    return fetchingLocked();
}

// (The compositor's thread.)
void MlxLayerTreeHost::startFetch(Ref<Fetch>&& fetch)
{
    if (m_gpu)
        m_gpu->landFetch();
    enum class Way { Refused, Copied, Nothing } way = Way::Refused;
    {
        Locker locker { m_frameLock };
        if (!m_compositorGone.load() && m_gpu && m_presentsDirectly && m_frameReadable && m_frame.size == fetch->size && m_gpu->context->makeContextCurrent()) {
            auto lacks = takenLacks(fetch->pixels, fetch->stride, fetch->size);
            if (lacks.isEmpty())
                way = Way::Nothing;
            else if (m_gpu->present(fetch->pixels, fetch->size.width(), fetch->size.height(), fetch->stride, GPUCompositor::piecesToCopy(lacks), false))
                way = Way::Copied;
            if (way != Way::Refused) {
                MLX_CHAIN("window", "takes the frame%s (fetched: the card copies it)", m_newFrame.load() ? "" : " (none new)");
                m_newFrame = false;
                fetch->damage = m_frameDamageFull ? Vector<IntRect> { IntRect({ }, fetch->size) } : WTF::move(m_frameDamage);
                m_frameDamage = { };
                m_frameDamageFull = false;
            }
        }
    }
    if (way != Way::Copied) {
        fetch->settle(way == Way::Nothing ? Fetch::State::There : Fetch::State::Refused, [this] { sayFrameReady(); });
        return;
    }
    m_gpu->fetch = fetch.copyRef();
    // (One thread for every page's: a window fetches one frame at a time.)
    static NeverDestroyed<Ref<WorkQueue>> queue(WorkQueue::create("MlxFetchedFrames"_s));
    queue.get()->dispatch([this, fetch = WTF::move(fetch), presenter = m_gpu->presenter, given = MonotonicTime::now()] {
        bool there = mlxVulkanPresenterFinish(presenter) > 0;
        noteCopied(MonotonicTime::now() - given);
        // (This page's compositor goes after the fetch it waits for, and the
        // page after its compositor: both are here until it is settled.)
        fetch->settle(there ? Fetch::State::There : Fetch::State::Refused, [this] {
            sayFrameReady();
            Locker locker { m_stateLock };
            if (std::exchange(m_frameHeld, false) && !m_reasons.isEmpty() && !m_frameScheduled && !m_frameInProgress) {
                m_frameScheduled = true;
                m_compositorQueue->dispatch([this, alive = m_alive] {
                    if (alive->load())
                        renderFrame();
                });
            }
        });
    });
}

// Whether the frame that is due waits, a composed one waiting behind the one
// that the card copies: begun again when that is there, by the end of the
// fetch, or by the clock's next tick. (The compositor's thread.)
bool MlxLayerTreeHost::frameWaitsForCardLocked()
{
    if (!m_gpu || !m_newFrame.load() || !m_gpu->fetches())
        return false;
    m_frameHeld = true;
    return true;
}

// The frame that was fetched into PIXELS taken: nothing is left to be done;
// false when there is none, or it is not to be used (the window draws
// another buffer, or all of it): then what it changed is said with the next.
bool MlxLayerTreeHost::takeFetched(uint32_t* pixels, const IntSize& size, int stride, Vector<IntRect>& damage, bool intact)
{
    if (!m_fetch || fetchingLocked())
        return false;
    RefPtr fetch = std::exchange(m_fetch, nullptr);
    auto state = fetch->state.load();
    if (state == Fetch::State::There && intact && fetch->pixels == pixels && fetch->stride == stride && fetch->size == size) {
        damage = WTF::move(fetch->damage);
        m_fetchesTook = (m_fetchesTook * 3 + fetch->took) / 4;
        noteTaken(fetch->held);
        noteFetched(fetch->took);
        static bool trace = getenv("MLX_TRACE_COMPOSITOR");
        if (trace)
            fprintf(stderr, "compositor take %.1f ms (fetched in %.1f)\n", fetch->held.milliseconds(), fetch->took.milliseconds());
        // (The one composed meanwhile: told of while this one was on its
        // way, when the window could not draw it.)
        if (m_newFrame.load())
            sayFrameReady();
        return true;
    }
    Locker locker { m_frameLock };
    if (state == Fetch::State::There)
        addDamageLocked(fetch->damage);
    else {
        // (Refused, or lost on its way: no buffer is known to hold it.)
        m_taken.clear();
        m_frameDamageFull = true;
    }
    return false;
}

// The frame taken directly (m_presentsDirectly): on the compositor's
// thread, between its frames, the last frame copied by the GPU into PIXELS
// (the window's buffer, imported into ANGLE's device), what is past the
// frame its ground; read back there if the copy fails. (INTACT, PIXELS holding
// a frame taken before: only what it lacks of this one is copied. With that
// compositor gone the frame stays in the window until the next one's first.)
bool MlxLayerTreeHost::presentFrame(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact)
{
    if (takeFetched(pixels, IntSize(width, height), stride, damage, intact))
        return true;
    if (m_compositorGone.load())
        return intact;
    if (intact) {
        // (Drawn for the window's own sake, its toolbar's: the page's part
        // is there, and the compositor's thread is not asked.)
        Locker locker { m_frameLock };
        if (m_frameReadable && m_frame.size == IntSize(width, height) && holdsLastFrame(pixels, stride))
            return true;
    }
    bool taken = false;
    bool lost = false;
    auto asked = MonotonicTime::now();
    double presentTime = 0;
    m_compositorQueue->dispatchSync([&] {
        if (m_gpu)
            m_gpu->landFetch();
        Locker locker { m_frameLock };
        MLX_CHAIN("window", "takes the frame%s", m_newFrame.load() ? "" : " (none new)");
        m_newFrame = false;
        if (!m_frameReadable || m_frame.size.isEmpty() || !m_gpu)
            return;
        if (!m_gpu->context->makeContextCurrent()) {
            lost = true;
            return;
        }
        int copyWidth = std::min(width, m_frame.size.width());
        int copyHeight = std::min(height, m_frame.size.height());
        auto started = MonotonicTime::now();
        SkRegion lacks;
        bool part = intact && m_frame.size == IntSize(width, height);
        if (part)
            lacks = takenLacks(pixels, stride, m_frame.size);
        else
            m_taken.shrink(0);
        bool nothing = part && lacks.isEmpty();
        if (!nothing && !m_gpu->present(pixels, copyWidth, copyHeight, stride, GPUCompositor::piecesToCopy(lacks))) {
            if (mlxGPUGivenUp() || !m_gpu->holds() || !m_gpu->read(IntRect(0, 0, copyWidth, copyHeight), pixels, stride)) {
                lost = true;
                return;
            }
            // (A window buffer the device cannot import, wl_shm's memfd
            // pages on amdgpu: this frame read synchronously, the next
            // ones read asynchronously as without a presenter, instead of
            // a synchronous read of every frame, 60 ms each on an RX 580.)
            // (The next frame a whole one: m_frame's pixels hold none yet.)
            m_presentsDirectly = false;
            m_asynchronousReads = m_gpu->asynchronous;
            m_frameValid = false;
            if (getenv("MLX_TRACE_COMPOSITOR"))
                fprintf(stderr, "compositor: the window's buffer could not be presented on the GPU: frames %s\n", m_asynchronousReads ? "read back asynchronously" : "read back");
        }
        presentTime = (MonotonicTime::now() - started).milliseconds();
        for (int y = 0; y < height; ++y) {
            uint32_t* row = pixels + static_cast<size_t>(y) * stride;
            for (int x = y < copyHeight ? copyWidth : 0; x < width; ++x)
                row[x] = m_ground.load();
        }
        if (m_frameDamageFull || m_frame.size != IntSize(width, height))
            damage = { IntRect(0, 0, width, height) };
        else
            damage = WTF::move(m_frameDamage);
        m_frameDamage = { };
        m_frameDamageFull = false;
        taken = true;
    });
    if (lost) {
        {
            Locker locker { m_frameLock };
            m_taken.shrink(0);
        }
        m_compositorQueue->dispatchSync([this] { stopComposingOnGPU(); });
        return intact;
    }
    static bool trace = getenv("MLX_TRACE_COMPOSITOR");
    if (trace && taken)
        fprintf(stderr, "compositor take %.1f ms (presented %.1f)\n", (MonotonicTime::now() - asked).milliseconds(), presentTime);
    if (taken)
        noteTaken(MonotonicTime::now() - asked);
    return taken;
}

void MlxLayerTreeHost::composite(SkCanvas& canvas, Vector<IntRect>* damage)
{
    {
        Locker locker { m_stateLock };
        m_reasons = { };
    }
    IntSize size(canvas.getBaseLayerSize().width(), canvas.getBaseLayerSize().height());
    std::optional<Damage> frameDamage = Damage(size);
    FrameRecord record;
    record.asked = MonotonicTime::now();
    while (m_onGPU) {
        // (On the compositor's thread, where its context is: the whole
        // frame composed and read back into the canvas.)
        m_compositorQueue->dispatchSync([&] {
            flushCompositingState({ CompositionReason::RenderingUpdate, CompositionReason::AsyncScrolling });
            if (size.isEmpty() || !m_gpu)
                return;
            bool running = false;
            Vector<uint32_t> pixels(static_cast<size_t>(size.width()) * size.height());
            if (!paintFrameOnGPU(size, frameDamage, false, running) || !m_gpu->read(IntRect({ }, size), pixels.mutableSpan().data(), size.width())) {
                stopComposingOnGPU();
                return;
            }
            m_animationsRunning = running;
            auto info = SkImageInfo::MakeN32Premul(size.width(), size.height());
            canvas.writePixels(info, pixels.span().data(), static_cast<size_t>(size.width()) * 4, 0, 0);
        });
        if (!m_compositorGone.load())
            break;
        // (The picture asked for is the next one's that comes up; a page
        // that is going away gets no other, and no picture.)
        goOnAfterGPU(m_gpu ? m_gpu->error : GL_NO_ERROR);
        if (m_compositorGone.load())
            return;
    }
    if (!m_onGPU) {
        flushCompositingState({ CompositionReason::RenderingUpdate, CompositionReason::AsyncScrolling });
        SkPixmap pixels;
        if (m_card && m_card->ready() && canvas.peekPixels(&pixels) && pixels.colorType() == kN32_SkColorType && pixels.rowBytes() == static_cast<size_t>(size.width()) * 4)
            m_animationsRunning = paintFrameOnCard(canvas, pixels.writable_addr32(0, 0), false, nullptr, frameDamage, [](const SkRegion*) { });
        else
            m_animationsRunning = paintFrame(canvas, frameDamage, false, { });
    }
    record.painted(size, std::nullopt);
    record.paint = MonotonicTime::now() - record.asked;
    countFrame(WTF::move(record));
    if (damage && frameDamage) {
        damage->clear();
        for (const auto& rect : *frameDamage)
            damage->append(rect);
    }
}

// ---------------------------------------------------------------------------
// Wheel events (EventDispatcher's, WebKit2)

// A wheel's sequence of steps is the page's to stop at its first step only.
// Where a listener of the page may prevent the wheel's scrolling (not
// passive: the scrolling tree answers "synchronous"), every step went
// through the main thread, its scripts and a whole rendering update before
// anything moved: so scrolled all of a large video site. A touchpad's
// gesture is free after its first event if the page let that one pass
// (WebKit's WheelScrollGestureState, wheelEventGesturesBecomeNonBlocking); a
// wheel has no gesture, each step is an event alone. Here its steps are one
// sequence while they follow each other within a quarter of a second: the
// first goes to the page as before, and if the page did not prevent it, the
// rest move the layers on the scrolling thread at once and reach the page's
// listeners afterwards, no longer to be prevented (as a passive listener
// hears them, and as Chromium treats a wheel's sequence). A page that
// prevented the first hears every step first, as before.
//
// The page has 400 ms for its answer (wheelDeadline; what Firefox gives a
// page, apz.content_response_timeout): a page that computes 300 of 350 ms
// still says that its map is zoomed and not scrolled, and one that hangs is
// scrolled all the same. A page that left a question unanswered and has not
// come to it since has 50 ms for the next (what WebKit gives a gesture's
// first event, ThreadedScrollingTree's maxAllowableMainThreadDelay, which a
// wheel without phases never gets: waitForEventToBeProcessedByMainThread
// returns at once for it). A page whose last answer was that the sequence is
// its own has all the time it takes, as it had before: on a loaded machine
// the one that computes 300 of 350 ms was later than 400, and the page
// around its map moved. One question is out at a time; the steps that come
// meanwhile wait for its answer (m_wheelHeld). No answer in time: the sequence is let pass, the
// steps that waited scroll on the scrolling thread, and so does the first
// unless the main thread is in the middle of it (then it scrolls it itself
// when its listener returns, as it always did: nothing scrolls twice). The
// main thread, when it comes to a step that was decided without it, gives
// it to the listeners as one that cannot be prevented and does not scroll;
// what a listener says too late is not heard for that sequence. After a
// pause the next sequence asks again.
//
// The steps come from any thread (wheelFromAnyThread) and are decided on the
// scrolling thread (wheelOnThread): the sequence's state is under
// m_stateLock, the tree is the one the main thread made
// (mainThreadScrollingTree; never made here), and who brings a step waits
// for no one. m_stateLock is held while a step is handed to the scrolling
// thread or the main thread, so that the steps arrive there in their
// order; never while the tree is called (the tree calls requestComposition
// with its own lock held).

struct MlxTreeSynchronousReasons {
    using Type = bool ThreadedScrollingTree::*;
    friend Type mlxPrivateMember(MlxTreeSynchronousReasons);
};
template struct MlxPrivateMember<MlxTreeSynchronousReasons, &ThreadedScrollingTree::m_hasNodesWithSynchronousScrollingReasons>;

// Whether only the main thread scrolls what is under POINT of the view right.
// The tree answers "synchronous" for two things alike
// (ScrollingTree::computeWheelProcessingSteps): a listener that may prevent,
// and an area that the scrolling thread cannot scroll (a list box: the
// non-fast-scrollable region), where it looks first. A sequence over the
// second stays the main thread's whatever a listener said: let pass, its
// steps would scroll the page around the list and not the list. Asked once
// a sequence, when the main thread answers its first step. (A page that
// does not answer in time is not asked this either: there the wheel
// scrolls the page.)
static bool onlyMainThreadScrollsAt(Page& page, LocalFrame& frame, const IntPoint& point)
{
    RefPtr coordinator = page.scrollingCoordinator();
    RefPtr view = frame.view();
    if (!coordinator || !view)
        return false;
    return coordinator->absoluteEventTrackingRegions().trackingTypeForPoint(EventTrackingRegions::EventType::Wheel, view->windowToContents(point)) == TrackingType::Synchronous;
}

// How long the main thread of a page that only it scrolls right may be
// silent before the scrolling thread moves the layers without it.
static constexpr Seconds mainIsSilent = 100_ms;

// How long the page has to say whether it prevents a wheel's sequence.
static constexpr Seconds wheelAnswerDue = 400_ms;
static constexpr Seconds wheelAnswerDueOfSilent = 50_ms;
// How long the main thread may be in a rendering update before the scrolling
// thread stops leaving the layers' positions to it: half a tick.
static constexpr Seconds updateIsLate = 8_ms;

void MlxLayerTreeHost::handleWheelEvent(LocalFrame& frame, const PlatformWheelEvent& event)
{
    mlxPaintSoon(1_s);
    MLX_CHAIN("main", "wheel %d,%d", static_cast<int>(event.deltaX()), static_cast<int>(event.deltaY()));
    RefPtr tree = mainThreadScrollingTree();
    if (!tree || !is<ThreadedScrollingTree>(*tree) || m_mode == Mode::Synchronous) {
        MLX_CHAIN("main", "wheel: no scrolling tree of a thread's, the main thread scrolls");
        frame.eventHandler().handleWheelEvent(event, { WheelEventProcessingSteps::SynchronousScrolling, WheelEventProcessingSteps::BlockingDOMEventDispatch });
        return;
    }
    wheelFromAnyThread(event);
}

struct MlxLayerTreeHost::WheelForPage : ThreadSafeRefCounted<WheelForPage> {
    Vector<std::pair<PlatformWheelEvent, OptionSet<WheelEventProcessingSteps>>> steps;
    // (How many of the wheel's own they are.)
    unsigned count { 1 };
};

// BEFORE and EVENT, two steps of a wheel that wait for the main thread one
// after the other, as the one event a page is given for both, as long as
// both; none where that would say something else than the two did: other
// keys held, another direction, a gesture's phases, another place under the
// pointer (which ANYWHERE does not mind: then where the wheel is now).
static std::optional<PlatformWheelEvent> joinedWheel(const PlatformWheelEvent& before, const PlatformWheelEvent& event, bool anywhere)
{
    auto none = PlatformWheelEventPhase::None;
    if (before.phase() != none || event.phase() != none || before.momentumPhase() != none || event.momentumPhase() != none
        || before.modifiers() != event.modifiers() || before.granularity() != event.granularity()
        || before.hasPreciseScrollingDeltas() != event.hasPreciseScrollingDeltas() || before.inputSource() != event.inputSource()
        || before.deltaX() * event.deltaX() < 0 || before.deltaY() * event.deltaY() < 0
        || (!anywhere && before.position() != event.position()))
        return std::nullopt;
    PlatformWheelEvent joined(event.position(), event.globalPosition(), before.deltaX() + event.deltaX(), before.deltaY() + event.deltaY(),
        before.wheelTicksX() + event.wheelTicksX(), before.wheelTicksY() + event.wheelTicksY(), event.granularity(),
        event.shiftKey(), event.controlKey(), event.altKey(), event.metaKey());
    joined.setHasPreciseScrollingDeltas(event.hasPreciseScrollingDeltas());
    joined.setInputSource(event.inputSource());
    return joined;
}

// STEPS of EVENT that are the main thread's, done there when it comes to
// it. What comes before it does joins the step that waits already (as
// WebKit2 joins them, WebWheelEventCoalescer, and Chromium does): a page
// that did not answer for ten seconds hears of one long step, not of a
// thousand, and one whose listener takes longer than the wheel's steps
// come is not behind the wheel by all that ever came.
void MlxLayerTreeHost::wheelToMainThread(const PlatformWheelEvent& event, OptionSet<WheelEventProcessingSteps> steps)
{
    Locker locker { m_stateLock };
    wheelToMainThreadLocked(event, steps);
}

void MlxLayerTreeHost::wheelToMainThreadLocked(const PlatformWheelEvent& event, OptionSet<WheelEventProcessingSteps> steps)
{
    if (m_wheelForPage) {
        ++m_wheelForPage->count;
        auto& [last, lastSteps] = m_wheelForPage->steps.last();
        auto joined = steps == lastSteps ? joinedWheel(last, event, !steps.contains(WheelEventProcessingSteps::BlockingDOMEventDispatch)) : std::nullopt;
        if (joined)
            last = *joined;
        else
            m_wheelForPage->steps.append({ event, steps });
        return;
    }
    Ref waiting = adoptRef(*new WheelForPage);
    waiting->steps.append({ event, steps });
    m_wheelForPage = waiting.copyRef();
    RunLoop::mainSingleton().dispatch([this, alive = m_alive, waiting = WTF::move(waiting)] {
        if (!alive->load())
            return;
        Vector<std::pair<PlatformWheelEvent, OptionSet<WheelEventProcessingSteps>>> each;
        unsigned count;
        {
            Locker locker { m_stateLock };
            if (m_wheelForPage == waiting.ptr())
                m_wheelForPage = nullptr;
            each = std::exchange(waiting->steps, { });
            count = waiting->count;
        }
        auto done = makeScopeExit([&] {
            if (alive->load())
                m_wheelsUnderway -= count;
        });
        for (auto& [event, steps] : each) {
            RefPtr page = alive->load() ? m_page.get() : nullptr;
            RefPtr frame = page ? page->localMainFrame() : nullptr;
            if (!frame)
                return;
            frame->eventHandler().handleWheelEvent(event, steps - WheelEventProcessingSteps::AsyncScrolling);
        }
    });
}

bool MlxLayerTreeHost::scrollsWithoutPage(const PlatformWheelEvent& event)
{
    RefPtr<ScrollingTree> tree;
    {
        Locker locker { m_stateLock };
        tree = m_scrollingTree;
    }
    if (!tree || !is<ThreadedScrollingTree>(*tree) || m_mode == Mode::Synchronous)
        return false;
    {
        // (With the tree's lock held: wheelOnThread. Who asks may wait for
        // it, but is no window's thread.)
        Locker locker { downcast<ThreadedScrollingTree>(*tree).treeLock() };
        if (!tree->determineWheelEventProcessing(event).contains(WheelEventProcessingSteps::SynchronousScrolling))
            return true;
    }
    Locker locker { m_stateLock };
    return m_wheelSequence == WheelSequence::LetPass && MonotonicTime::now() - m_wheelBefore < 250_ms;
}

void MlxLayerTreeHost::wheelFromAnyThread(const PlatformWheelEvent& event)
{
    mlxPaintSoon(1_s);
    MLX_CHAIN("input", "wheel %d,%d", static_cast<int>(event.deltaX()), static_cast<int>(event.deltaY()));
    ++m_wheelSteps;
    ++m_wheelsUnderway;
    RefPtr<ScrollingTree> tree;
    {
        Locker locker { m_stateLock };
        tree = m_scrollingTree;
    }
    if (!m_alive->load())
        return;
    if (!tree || !is<ThreadedScrollingTree>(*tree) || m_mode == Mode::Synchronous) {
        // (A page before its first update: the main thread makes the tree,
        // or scrolls itself.)
        if (isMainThread()) {
            --m_wheelsUnderway;
            return;
        }
        MLX_CHAIN("scroll", "wheel: no scrolling tree yet, the step goes to the main thread");
        RunLoop::mainSingleton().dispatch([this, alive = m_alive, event] {
            if (!alive->load())
                return;
            RefPtr page = m_page.get();
            if (RefPtr frame = page ? page->localMainFrame() : nullptr)
                handleWheelEvent(*frame, event);
            if (alive->load())
                --m_wheelsUnderway;
        });
        return;
    }
    tree->willProcessWheelEvent();
    ScrollingThread::dispatch([this, alive = m_alive, threadedTree = Ref { downcast<ThreadedScrollingTree>(*tree) }, event, now = MonotonicTime::now()]() mutable {
        if (alive->load())
            wheelOnThread(WTF::move(threadedTree), event, now);
    });
}

// A step that came at NOW: whose it is. (The scrolling thread. Which of the
// page's listeners and layers are under the pointer is asked with the tree's
// lock held: a new page's tree is the old one with another root, which the
// main thread puts in under that lock and only then fills. WebKit2 asks from
// its event dispatcher's thread without, and so did the port: a wheel over a
// page that was just left found a root without a layer and read through
// null, or one that was gone. And here, not where the event comes from: the
// main thread holds that lock also while it takes over what was scrolled,
// which a window's thread is not to wait for.)
void MlxLayerTreeHost::wheelOnThread(Ref<ThreadedScrollingTree>&& threadedTree, const PlatformWheelEvent& event, MonotonicTime now)
{
    OptionSet<WheelEventProcessingSteps> steps;
    bool useMainThread;
    {
        Locker locker { threadedTree->treeLock() };
        steps = threadedTree->determineWheelEventProcessing(event);
        useMainThread = steps.contains(WheelEventProcessingSteps::SynchronousScrolling);
        // (A gesture's later events go to the scrolling thread to its end.)
        if ((event.phase() == PlatformWheelEventPhase::Changed || event.phase() == PlatformWheelEventPhase::Ended) && threadedTree->isUserScrollInProgressAtEventLocation(event))
            useMainThread = false;
    }
    bool mayPrevent = useMainThread && steps.contains(WheelEventProcessingSteps::BlockingDOMEventDispatch) && !mlxChainIsSerial();

    Locker locker { m_stateLock };
    if (now - std::exchange(m_wheelBefore, now) >= 250_ms && !m_wheelQuestion)
        m_wheelSequence = WheelSequence::Asked;
    if (mayPrevent) {
        switch (m_wheelSequence) {
        case WheelSequence::LetPass:
            steps = { WheelEventProcessingSteps::AsyncScrolling, WheelEventProcessingSteps::NonBlockingDOMEventDispatch };
            useMainThread = false;
            MLX_CHAIN("scroll", "wheel: the page let the sequence's first step pass, this one scrolls at once");
            break;
        case WheelSequence::Prevented:
            MLX_CHAIN("scroll", "wheel: the page is asked first (steps %u, the sequence is the page's)", static_cast<unsigned>(steps.toRaw()));
            break;
        case WheelSequence::Asked:
            if (m_wheelQuestion) {
                MLX_CHAIN("scroll", "wheel: waits for the page's answer to the sequence's first step");
                m_wheelHeld.append(event);
                return;
            }
            m_wheelQuestion = ++m_wheelQuestions;
            m_wheelQuestionAtMain = false;
            m_wheelAsked = event;
            // (What comes after the question reaches the page after it.)
            m_wheelForPage = nullptr;
            ++m_wheelsAsked;
            MLX_CHAIN("scroll", "wheel: the page is asked first (steps %u, question %llu)", static_cast<unsigned>(steps.toRaw()), static_cast<unsigned long long>(m_wheelQuestion));
            if (!m_wheelWasThePages) {
                RunLoop::currentSingleton().dispatchAfter(m_wheelsUnheard ? wheelAnswerDueOfSilent : wheelAnswerDue, [this, alive = m_alive, question = m_wheelQuestion] {
                    if (alive->load())
                        wheelDeadline(question);
                });
            }
            RunLoop::mainSingleton().dispatch([this, alive = m_alive, question = m_wheelQuestion, event, steps] {
                if (alive->load())
                    wheelAskedOfPage(question, event, steps);
            });
            return;
        }
    }
    // (Not at once: after steps that waited for an answer that has just come,
    // which wheelAskedOfPage sent here before.)
    ScrollingThread::dispatch([this, alive = m_alive, threadedTree = WTF::move(threadedTree), event, steps, useMainThread] {
        if (!alive->load())
            return;
        if (useMainThread) {
            threadedTree->willSendEventToMainThread(event);
            wheelToMainThread(event, steps);
            threadedTree->waitForEventToBeProcessedByMainThread(event);
            return;
        }
        scrollOnThread(threadedTree.get(), event, steps);
    });
}

// The main thread has come to the step the page was asked about.
void MlxLayerTreeHost::wheelAskedOfPage(uint64_t question, const PlatformWheelEvent& event, OptionSet<WheelEventProcessingSteps> steps)
{
    auto done = makeScopeExit([this, alive = m_alive] {
        if (alive->load())
            --m_wheelsUnderway;
    });
    RefPtr page = m_page.get();
    RefPtr frame = page ? page->localMainFrame() : nullptr;
    if (!frame) {
        // (Nobody to answer, and nothing to scroll: the question may have no
        // deadline that would close it.)
        Locker locker { m_stateLock };
        if (m_wheelQuestion == question) {
            m_wheelQuestion = 0;
            m_wheelAsked = std::nullopt;
            m_wheelsUnderway -= std::exchange(m_wheelHeld, { }).size();
            m_wheelWasThePages = false;
        } else
            --m_wheelsUnheard;
        return;
    }
    {
        Locker locker { m_stateLock };
        if (m_wheelQuestion == question)
            m_wheelQuestionAtMain = true;
        else {
            // (Decided without the page: its listeners hear of it.)
            --m_wheelsUnheard;
            steps = { WheelEventProcessingSteps::NonBlockingDOMEventDispatch };
        }
    }
    auto result = frame->eventHandler().handleWheelEvent(event, steps - WheelEventProcessingSteps::AsyncScrolling);
    if (!steps.contains(WheelEventProcessingSteps::BlockingDOMEventDispatch))
        return;
    bool prevented = result.second.contains(EventHandling::DefaultPrevented);
    bool mainThreads = !prevented && onlyMainThreadScrollsAt(*page, *frame, event.position());
    Locker locker { m_stateLock };
    m_wheelWasThePages = prevented || mainThreads;
    if (m_wheelQuestion != question) {
        MLX_CHAIN("main", "wheel: the page's answer comes after its time (%s), the sequence scrolls already", prevented ? "prevented" : "let pass");
        return;
    }
    m_wheelQuestion = 0;
    m_wheelAsked = std::nullopt;
    auto held = std::exchange(m_wheelHeld, { });
    RefPtr<ScrollingTree> tree = m_scrollingTree;
    if (prevented || mainThreads || !tree) {
        m_wheelSequence = WheelSequence::Prevented;
        MLX_CHAIN("main", "wheel: %s, %zu that waited go to it", prevented ? "the page prevented the sequence's first step" : "only the main thread scrolls what is under the wheel", held.size());
        for (auto& each : held)
            wheelToMainThreadLocked(each, steps);
        return;
    }
    m_wheelSequence = WheelSequence::LetPass;
    MLX_CHAIN("main", "wheel: the page let the sequence's first step pass, %zu that waited scroll", held.size());
    if (held.isEmpty())
        return;
    ScrollingThread::dispatch([this, alive = m_alive, threadedTree = Ref { downcast<ThreadedScrollingTree>(*tree) }, held = WTF::move(held)] {
        if (!alive->load())
            return;
        for (auto& each : held)
            scrollOnThread(threadedTree.get(), each, { WheelEventProcessingSteps::AsyncScrolling, WheelEventProcessingSteps::NonBlockingDOMEventDispatch });
    });
}

// The page's time for QUESTION is over. (The scrolling thread.)
void MlxLayerTreeHost::wheelDeadline(uint64_t question)
{
    std::optional<PlatformWheelEvent> first;
    Vector<PlatformWheelEvent> held;
    RefPtr<ScrollingTree> tree;
    {
        Locker locker { m_stateLock };
        if (m_wheelQuestion != question)
            return;
        if (m_treeChanges.load()) {
            // (There is no node to scroll: when there is one again.)
            RunLoop::currentSingleton().dispatchAfter(10_ms, [this, alive = m_alive, question] {
                if (alive->load())
                    wheelDeadline(question);
            });
            return;
        }
        m_wheelQuestion = 0;
        m_wheelSequence = WheelSequence::LetPass;
        first = std::exchange(m_wheelAsked, std::nullopt);
        // (The main thread is in the step's listener: the step is its own.)
        if (m_wheelQuestionAtMain)
            first = std::nullopt;
        else
            ++m_wheelsUnheard;
        held = std::exchange(m_wheelHeld, { });
        tree = m_scrollingTree;
        ++m_wheelsLetPassByDeadline;
    }
    MLX_CHAIN("scroll", "wheel: the page did not answer in time, the sequence scrolls without it (%zu steps waited%s)", held.size() + (first ? 1 : 0), first ? "" : ", the first is with the page");
    if (!tree)
        return;
    Ref threadedTree = downcast<ThreadedScrollingTree>(tree.releaseNonNull());
    // (The main thread hears of the first as of one decided: wheelAskedOfPage.)
    if (first) {
        threadedTree->handleWheelEvent(*first, { WheelEventProcessingSteps::AsyncScrolling });
        ++m_wheelsScrolledAtOnce;
        didScrollOnThread(threadedTree.get());
    }
    for (auto& each : held)
        scrollOnThread(threadedTree.get(), each, { WheelEventProcessingSteps::AsyncScrolling, WheelEventProcessingSteps::NonBlockingDOMEventDispatch });
}

// EVENT scrolled by the tree. (The scrolling thread.)
void MlxLayerTreeHost::scrollOnThread(ThreadedScrollingTree& tree, const PlatformWheelEvent& event, OptionSet<WheelEventProcessingSteps> steps)
{
    MLX_CHAIN("scroll", "wheel: its thread has it");
    if (m_treeChanges.load()) {
        // (changeCompositor: the node that would scroll is on its way out.
        // The main thread scrolls when it is through.)
        steps.remove(WheelEventProcessingSteps::AsyncScrolling);
        steps.add(WheelEventProcessingSteps::SynchronousScrolling);
        wheelToMainThread(event, steps);
        return;
    }
    auto result = tree.handleWheelEvent(event, steps);
    MLX_CHAIN("scroll", "wheel handled%s", result.needsMainThreadProcessing() ? ", the main thread's part sent there" : "");
    ++m_wheelsScrolledAtOnce;
    if (result.needsMainThreadProcessing())
        wheelToMainThread(event, result.steps);
    didScrollOnThread(tree);
    if (!result.needsMainThreadProcessing())
        --m_wheelsUnderway;
}

// The tree scrolled without the main thread: its layers are moved and a
// frame composed without it too. Upstream leaves that to its display
// link's tick (ThreadedScrollingTree::displayDidRefresh), which applies the
// positions only when a rendering update was scheduled and did not begin
// within a millisecond, or runs too long; a page whose script computes
// has scheduled none, and nothing moved while it did. So: the tree is told
// an update is scheduled (the scroll does schedule one, when the main
// thread hears of it), the frame clock ticks the tree (m_treeMoved), and
// where the main thread is not in an update that just began the positions
// are applied here and now, a tick and more earlier (requestComposition
// then begins the frame at once). Not where a node scrolls with the main
// thread only (a fixed background, content that is not composited:
// ThreadedScrollingTree::canUpdateLayersOnScrollingThread): such a page's
// scrolling waits for the page, as upstream's does.
void MlxLayerTreeHost::didScrollOnThread(ThreadedScrollingTree& tree)
{
    // (The wheel turns now: a step that waited for the page's answer came 50
    // ms ago, and a tree that saw no wheel for that long is not ticked.)
    tree.willProcessWheelEvent();
    tree.didScheduleRenderingUpdate();
    bool synchronous;
    {
        Locker locker { tree.treeLock() };
        synchronous = tree.*mlxPrivateMember(MlxTreeSynchronousReasons { });
    }
    if (synchronous != m_saidSynchronousScrolling.exchange(synchronous)) {
        static bool trace = getenv("MLX_TRACE_COMPOSITOR");
        if (trace)
            fprintf(stderr, "compositor: %s\n", synchronous ? "this page has content that only the main thread scrolls right (a fixed background or the like): its scrolling waits for the page" : "the page's scrolling waits for the page no longer");
    }
    double now = MonotonicTime::now().secondsSinceEpoch().seconds();
    // Such a page's layers follow its main thread, which paints what the
    // scroll moved in it (the fixed background). Unless the main thread
    // does not answer: asked with the first such step, and a tenth of a
    // second later still silent, the layers move without it. The fixed
    // part then moves with the page until the main thread paints again:
    // wrong for that long, where nothing at all would move otherwise.
    bool silent = false;
    if (synchronous) {
        double asked = m_mainAskedSince.load();
        if (!asked) {
            m_mainAskedSince = now;
            callOnMainThread([this, alive = m_alive] {
                if (alive->load())
                    m_mainAskedSince = 0;
            });
        } else
            silent = now - asked > mainIsSilent.seconds();
        if (silent && !m_saidSilent.exchange(true))
            MLX_CHAIN("scroll", "the main thread does not answer: the layers move without it");
    }
    if (!silent)
        m_saidSilent = false;
    double since = m_mainUpdatesSince.load();
    bool updateJustBegan = since && now - since < updateIsLate.seconds();
    if (silent || (!synchronous && !updateJustBegan)) {
        m_ownScroll = true;
        MLX_CHAIN("scroll", "the layers move now");
        tree.applyLayerPositions();
        m_ownScroll = false;
    }
    Locker locker { m_stateLock };
    m_treeMoved = true;
    scheduleFrameLocked();
}

void MlxLayerTreeHost::waitForScrollingThread()
{
    auto done = Box<BinarySemaphore>::create();
    ScrollingThread::dispatch([done] { done->signal(); });
    done->waitFor(50_ms);
}

auto MlxLayerTreeHost::scrolledFromAnyThread() -> Vector<ScrolledTo>
{
    Vector<ScrolledTo> places;
    RefPtr<ScrollingTree> tree;
    {
        Locker locker { m_stateLock };
        tree = m_scrollingTree;
    }
    if (!tree || !is<ThreadedScrollingTree>(*tree))
        return places;
    // (A step is decided there first and scrolled in a second task: twice.)
    waitForScrollingThread();
    waitForScrollingThread();
    tree->traverseScrollingTree([&](ScrollingNodeID node, ScrollingNodeType, std::optional<FloatPoint> position, std::optional<FloatPoint> viewport, bool) {
        if (position)
            places.append({ node, *position, viewport });
    });
    return places;
}

void MlxLayerTreeHost::takeOverScrolls()
{
    RefPtr page = m_page.get();
    if (!page || m_invalidated)
        return;
    if (RefPtr coordinator = dynamicDowncast<AsyncScrollingCoordinator>(page->scrollingCoordinator()))
        coordinator->synchronizeStateFromScrollingTree();
}

// Where the main thread has the page or the box that NODE is (null: gone).
static ScrollableArea* scrollableAreaOf(AsyncScrollingCoordinator& coordinator, LocalFrame& frame, ScrollingNodeID node)
{
    RefPtr view = coordinator.frameViewForScrollingNode(frame, node);
    if (!view)
        return nullptr;
    return view->scrollingNodeID() == node ? view.get() : view->scrollableAreaForScrollingNodeID(node);
}

void MlxLayerTreeHost::asScrolled(const Vector<ScrolledTo>& places, NOESCAPE const Function<void()>& function)
{
    RefPtr page = m_page.get();
    RefPtr frame = page ? page->localMainFrame() : nullptr;
    RefPtr coordinator = page && !m_invalidated ? dynamicDowncast<AsyncScrollingCoordinator>(page->scrollingCoordinator()) : nullptr;
    if (!frame || !coordinator) {
        function();
        return;
    }
    auto place = [&](const ScrolledTo& to) {
        coordinator->applyScrollUpdate({ to.node, to.position, ShouldFireScrollEnd::No, ScrollUpdateData { ScrollUpdateType::PositionUpdate, ScrollingLayerPositionAction::Sync, to.viewport ? std::optional<LayoutViewportOriginOrOverrideRect> { *to.viewport } : std::nullopt } }, ScrollType::User);
    };
    coordinator->applyPendingScrollUpdates();
    Vector<ScrolledTo> placed;
    for (auto& to : places) {
        auto* area = scrollableAreaOf(*coordinator, *frame, to.node);
        if (!area || area->scrollPosition() == roundedIntPoint(to.position))
            continue;
        place(to);
        placed.append(to);
    }
    function();
    if (placed.isEmpty())
        return;
    // (Back to where the scrolling thread has them now; but what the page
    // itself scrolled meanwhile stays where it put it.)
    coordinator->applyPendingScrollUpdates();
    RefPtr tree = coordinator->scrollingTree();
    if (!tree)
        return;
    Vector<ScrolledTo> now;
    tree->traverseScrollingTree([&](ScrollingNodeID node, ScrollingNodeType, std::optional<FloatPoint> position, std::optional<FloatPoint> viewport, bool) {
        if (position)
            now.append({ node, *position, viewport });
    });
    for (auto& to : now) {
        auto index = placed.findIf([&](auto& each) { return each.node == to.node; });
        if (index == notFound)
            continue;
        auto* area = scrollableAreaOf(*coordinator, *frame, to.node);
        if (area && area->scrollPosition() == roundedIntPoint(placed[index].position))
            place(to);
    }
}

MlxLayerTreeHost::WheelCounts MlxLayerTreeHost::wheelCounts() const
{
    return { m_wheelSteps.load(), m_wheelsScrolledAtOnce.load(), m_wheelsAsked.load(), m_wheelsLetPassByDeadline.load(), m_framesForScrolls.load() };
}

// The test's wheel: MLX_TEST_WHEEL=AFTER,STEPS,EVERY,DELTA[,X,Y[,TAKE[,BARE]]]
// turns a wheel over the first page from a thread of its own, STEPS steps of
// DELTA pixels (down when positive) EVERY milliseconds, beginning AFTER
// milliseconds after the page was made, at X,Y of the view (400,300): what a
// window on its own thread does (wheelFromAnyThread), for tests of a page
// whose main thread computes or hangs, where a window on the main thread
// cannot turn it (tools/check_voyager.sh, "busy"). With TAKE 1 it also takes
// every frame into a buffer of its own, as that window's frame thread does
// (takeFrameFromAnyThread; on the card's path no second frame is composed
// before the first is taken), and looks at each: how much of it is bare, the
// ground's colour or BARE's (RRGGBB, the page's own ground), where the
// scroll ran ahead of what was painted. (What is taken here the window does
// not hear of; it takes the last frame whole when the wheel has ended.)
// MLX_TEST_WHEEL_SHOT=FILE: the last frame taken written there, a PPM
// picture; MLX_TEST_WHEEL_COLUMN=FILE: of every frame taken a line, the
// milliseconds since the wheel began and the pixels of its column 2 from the
// top, each colour with the row it begins at (ROW:RRGGBB), so that a page of
// coloured rows says where it was in each: one that is scrolled down only
// never goes up again. It says what came of it: "test wheel: ...".
void MlxLayerTreeHost::startTestWheel()
{
    const char* variable = getenv("MLX_TEST_WHEEL");
    static std::atomic<bool> started { false };
    if (!variable || m_mode != Mode::Threaded || started.exchange(true))
        return;
    int after = 0, count = 0, every = 16, delta = 0, x = 400, y = 300, take = 0;
    unsigned bare = 0x1000000;
    if (sscanf(variable, "%d,%d,%d,%d,%d,%d,%d,%x", &after, &count, &every, &delta, &x, &y, &take, &bare) < 4 || count < 1 || every < 1) {
        fprintf(stderr, "test wheel: MLX_TEST_WHEEL=AFTER,STEPS,EVERY,DELTA[,X,Y[,TAKE[,BARE]]]\n");
        return;
    }
    Thread::create("MlxTestWheel"_s, [this, alive = m_alive, after, count, every, delta, x, y, take, bare] {
        sleep(Seconds::fromMilliseconds(after));
        WheelCounts before;
        unsigned framesBefore = 0;
        {
            Locker locker { s_testWheelLock };
            if (!alive->load())
                return;
            before = wheelCounts();
            framesBefore = m_frames.load();
        }
        // (The frames taken: a buffer of whole pages, as a window's.)
        uint32_t* pixels = nullptr;
        IntSize taken;
        unsigned takes = 0;
        double bareSum = 0, bareMost = 0;
        Seconds takeSum, takeMost;
        const char* columnName = getenv("MLX_TEST_WHEEL_COLUMN");
        FILE* columns = columnName ? fopen(columnName, "w") : nullptr;
        auto closesColumns = makeScopeExit([&] {
            if (columns)
                fclose(columns);
        });
        auto began = MonotonicTime::now();
        auto takeOne = [&] {
            if (!take || !hasNewFrame())
                return;
            IntSize size;
            {
                Locker locker { m_frameLock };
                size = m_frame.size;
            }
            if (size.isEmpty())
                return;
            if (size != taken) {
                if (pixels)
                    munmap(pixels, static_cast<size_t>(taken.width()) * taken.height() * 4);
                pixels = static_cast<uint32_t*>(mmap(nullptr, static_cast<size_t>(size.width()) * size.height() * 4, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0));
                bool mapped = pixels != MAP_FAILED;
                if (!mapped)
                    pixels = nullptr;
                taken = mapped ? size : IntSize();
                if (!mapped)
                    return;
                Vector<IntRect> damage;
                takeFrameFromAnyThread(pixels, size.width(), size.height(), size.width(), damage, false);
                return;
            }
            Vector<IntRect> damage;
            auto asked = MonotonicTime::now();
            if (!takeFrameFromAnyThread(pixels, size.width(), size.height(), size.width(), damage, true))
                return;
            auto took = MonotonicTime::now() - asked;
            takeSum += took;
            takeMost = std::max(takeMost, took);
            ++takes;
            uint32_t ground = (m_forcedDark.load() ? mlxForcedDarkColor(SkColors::kWhite).toSkColor() : m_ground.load()) & 0xFFFFFF;
            size_t looked = 0, found = 0;
            for (int row = 2; row < size.height(); row += 4) {
                const uint32_t* line = pixels + static_cast<size_t>(row) * size.width();
                for (int column = 2; column < size.width(); column += 4) {
                    uint32_t pixel = line[column] & 0xFFFFFF;
                    ++looked;
                    if (pixel == ground || pixel == bare)
                        ++found;
                }
            }
            double share = looked ? 100.0 * found / looked : 0;
            bareSum += share;
            bareMost = std::max(bareMost, share);
            if (!columns || size.width() < 3)
                return;
            fprintf(columns, "%.1f", (MonotonicTime::now() - began).milliseconds());
            uint32_t before = 0x1000000;
            for (int row = 0; row < size.height(); ++row) {
                uint32_t pixel = pixels[static_cast<size_t>(row) * size.width() + 2] & 0xFFFFFF;
                if (pixel != std::exchange(before, pixel))
                    fprintf(columns, " %d:%06x", row, pixel);
            }
            fputc('\n', columns);
        };
        began = MonotonicTime::now();
        MLX_CHAIN("test", "wheel begins");
        IntPoint at(x, y);
        // (WebCore's wheel deltas point the other way: positive scrolls up.)
        PlatformWheelEvent event(at, at, 0, -delta, 0, -delta / 40.0f, PlatformWheelEventGranularity::ScrollByPixelWheelEvent, false, false, false, false);
        for (int step = 0; step <= count; ++step) {
            // (After the last step its frames, for a tenth of a second.)
            auto next = began + Seconds::fromMilliseconds(step < count ? (step + 1) * every : count * every + 100);
            {
                Locker locker { s_testWheelLock };
                if (!alive->load())
                    return;
                if (step < count)
                    wheelFromAnyThread(event);
            }
            while (MonotonicTime::now() < next) {
                {
                    Locker locker { s_testWheelLock };
                    if (!alive->load())
                        return;
                    takeOne();
                }
                sleep(take ? 1_ms : std::max(0_s, next - MonotonicTime::now()));
            }
        }
        Locker locker { s_testWheelLock };
        if (!alive->load())
            return;
        MLX_CHAIN("test", "wheel ends");
        auto now = wheelCounts();
        double seconds = (MonotonicTime::now() - began).seconds();
        unsigned frames = m_frames.load() - framesBefore;
        fprintf(stderr, "test wheel: %d steps in %.0f ms: %llu scrolled by the scrolling thread, %llu asked of the page, %llu let pass by the deadline; %u frames composed (%.1f a second), %llu of them for layers the scrolling thread moved\n",
            count, seconds * 1000, static_cast<unsigned long long>(now.scrolledAtOnce - before.scrolledAtOnce), static_cast<unsigned long long>(now.askedOfPage - before.askedOfPage),
            static_cast<unsigned long long>(now.letPassByDeadline - before.letPassByDeadline), frames, frames / seconds, static_cast<unsigned long long>(now.framesForScrolls - before.framesForScrolls));
        if (take) {
            fprintf(stderr, "test wheel: %u frames taken (%.1f a second), a take %.2f ms, the longest %.2f ms; bare: %.1f %% of a frame, at most %.1f %%\n",
                takes, takes / seconds, takes ? takeSum.milliseconds() / takes : 0, takeMost.milliseconds(), takes ? bareSum / takes : 0, bareMost);
        }
        const char* shot = getenv("MLX_TEST_WHEEL_SHOT");
        if (FILE* file = pixels && shot ? fopen(shot, "wb") : nullptr) {
            fprintf(file, "P6\n%d %d\n255\n", taken.width(), taken.height());
            Vector<uint8_t> row(static_cast<size_t>(taken.width()) * 3);
            for (int line = 0; line < taken.height(); ++line) {
                const uint32_t* from = pixels + static_cast<size_t>(line) * taken.width();
                for (int column = 0; column < taken.width(); ++column) {
                    row[column * 3] = from[column] >> 16;
                    row[column * 3 + 1] = from[column] >> 8;
                    row[column * 3 + 2] = from[column];
                }
                fwrite(row.span().data(), 1, row.size(), file);
            }
            fclose(file);
        }
        if (pixels)
            munmap(pixels, static_cast<size_t>(taken.width()) * taken.height() * 4);
        if (!takes)
            return;
        // (What changed is told to one taker, once: the window heard nothing
        // of what the frames taken here had changed, and showed the page as
        // it was before them for good, white where its tiles came last. It
        // takes the last one whole.)
        {
            Locker locker { m_frameLock };
            if (!m_hasFrame)
                return;
            m_frameDamageFull = true;
            sayNewFrameLocked();
        }
        sayFrameReady();
    })->detach();
}

// ---------------------------------------------------------------------------
// Counts

void MlxLayerTreeHost::FrameRecord::painted(const IntSize& size, const std::optional<Damage>& rects)
{
    if (!rects) {
        damage = size;
        pixels = static_cast<uint64_t>(size.width()) * size.height();
        return;
    }
    damage = rects->isEmpty() ? IntSize() : rects->bounds().size();
    for (const auto& rect : rects->rectsForPainting())
        pixels += static_cast<uint64_t>(rect.width()) * rect.height();
}

// The frame made, done now. It followed the one before when it was wanted
// by then, or within the display's next ticks: an animation of the page's
// script asks for its next frame on the tick after the one before is
// shown, an animation of the compositor's at once; a caret's blink half a
// second later.
void MlxLayerTreeHost::countFrame(FrameRecord&& record)
{
    ++m_frames;
    noteFrame(record);
    record.ended = MonotonicTime::now();
    Seconds ticks = 3_s / MlxDisplayLink::framesPerSecond();
    Locker locker { m_recordsLock };
    if (!m_records.isEmpty()) {
        record.before = m_records.last().ended;
        record.followed = record.asked <= record.before + ticks;
    }
    m_records.append(WTF::move(record));
    auto now = m_records.last().ended;
    while (now - m_records.first().ended > 1_s)
        m_records.removeAt(0);
}

MlxLayerTreeHost::LastSecond MlxLayerTreeHost::lastSecond() const
{
    LastSecond last;
    Locker locker { m_recordsLock };
    bool followed = !m_records.isEmpty();
    for (const auto& record : m_records) {
        ++last.frames;
        followed = followed && record.followed;
        last.flush = std::max(last.flush, record.flush);
        last.tiles = std::max(last.tiles, record.tiles);
        last.wait = std::max(last.wait, record.wait);
        last.paint = std::max(last.paint, record.paint);
        if (record.pixels >= last.pixels) {
            last.pixels = record.pixels;
            last.damage = record.damage;
        }
    }
    if (followed) {
        // (From the end of the frame before the first of them: a frame
        // slower than a second has a rate too.)
        auto span = m_records.last().ended - m_records.first().before;
        if (span > 0_s)
            last.rate = last.frames / span.seconds();
    }
    return last;
}

// ---------------------------------------------------------------------
// The figures of the process's frames (GPUFigures): sums in nanoseconds,
// added to by the compositor's thread and by the thread that takes
// frames, read by any.

// (libmlxvulkan.so.1's, compiler/libc/vulkan/vulkan.mlx.)
extern "C" size_t mlxVulkanFigures(uint64_t* into, size_t room);

namespace {
struct FigureSums {
    std::atomic<uint64_t> frames { 0 };
    std::atomic<uint64_t> flush { 0 };
    std::atomic<uint64_t> tiles { 0 };
    std::atomic<uint64_t> wait { 0 };
    std::atomic<uint64_t> compose { 0 };
    std::atomic<uint64_t> takes { 0 };
    std::atomic<uint64_t> take { 0 };
    std::atomic<uint64_t> fetches { 0 };
    std::atomic<uint64_t> fetch { 0 };
    std::atomic<uint64_t> presents { 0 };
    std::atomic<uint64_t> submit { 0 };
    std::atomic<uint64_t> copy { 0 };
    std::atomic<uint64_t> presentedBytes { 0 };
    std::atomic<uint64_t> updates { 0 };
    std::atomic<uint64_t> update { 0 };
};
FigureSums s_figures;

uint64_t nanosecondsOf(Seconds time)
{
    return time > 0_s ? static_cast<uint64_t>(time.nanoseconds()) : 0;
}
}

void MlxLayerTreeHost::noteFrame(const FrameRecord& record)
{
    ++s_figures.frames;
    s_figures.flush += nanosecondsOf(record.flush);
    s_figures.tiles += nanosecondsOf(record.tiles);
    s_figures.wait += nanosecondsOf(record.wait);
    s_figures.compose += nanosecondsOf(record.paint);
}

void MlxLayerTreeHost::notePresented(Seconds submit, Seconds copy, uint64_t bytes)
{
    ++s_figures.presents;
    s_figures.submit += nanosecondsOf(submit);
    s_figures.copy += nanosecondsOf(copy);
    s_figures.presentedBytes += bytes;
}

// The card's time over a copy nobody waited for, the drawing of its frame
// with it (startFetch), and over a frame from the window's asking for it
// until it could draw it (takeFetched).
void MlxLayerTreeHost::noteCopied(Seconds copy)
{
    s_figures.copy += nanosecondsOf(copy);
}

void MlxLayerTreeHost::noteFetched(Seconds time)
{
    ++s_figures.fetches;
    s_figures.fetch += nanosecondsOf(time);
}

void MlxLayerTreeHost::noteUpdated(Seconds time)
{
    ++s_figures.updates;
    s_figures.update += nanosecondsOf(time);
}

void MlxLayerTreeHost::noteTaken(Seconds held)
{
    ++s_figures.takes;
    s_figures.take += nanosecondsOf(held);
}

MlxLayerTreeHost::GPUFigures MlxLayerTreeHost::gpuFigures()
{
    GPUFigures figures;
    figures.frames = s_figures.frames.load();
    figures.flush = Seconds::fromNanoseconds(s_figures.flush.load());
    figures.tiles = Seconds::fromNanoseconds(s_figures.tiles.load());
    figures.wait = Seconds::fromNanoseconds(s_figures.wait.load());
    figures.compose = Seconds::fromNanoseconds(s_figures.compose.load());
    figures.takes = s_figures.takes.load();
    figures.take = Seconds::fromNanoseconds(s_figures.take.load());
    figures.fetches = s_figures.fetches.load();
    figures.fetch = Seconds::fromNanoseconds(s_figures.fetch.load());
    figures.presents = s_figures.presents.load();
    figures.submit = Seconds::fromNanoseconds(s_figures.submit.load());
    figures.copy = Seconds::fromNanoseconds(s_figures.copy.load());
    figures.presentedBytes = s_figures.presentedBytes.load();
    figures.updates = s_figures.updates.load();
    figures.update = Seconds::fromNanoseconds(s_figures.update.load());
    // (The library answers from its own counters, without opening a
    // driver: nothing is asked of a card the processor's path never had.)
    size_t numbers = mlxVulkanFigures(figures.driver.data(), figures.driver.size());
    figures.driverNumbers = static_cast<unsigned>(std::min(numbers, figures.driver.size()));
    return figures;
}

} // namespace WebCore

#endif // USE(COORDINATED_GRAPHICS) && USE(SKIA)

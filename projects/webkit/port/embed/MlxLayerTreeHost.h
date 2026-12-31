// A page's composited layers (PORT.md, "Compositing"): what
// WebKit2's LayerTreeHost, CoordinatedSceneState and ThreadedCompositor
// (Source/WebKit, which the port does not build) are to WPE, for the
// port's single process. WebCore's coordinated graphics make the layers
// (GraphicsLayerCoordinated, each with its thread-safe
// CoordinatedPlatformLayer: this host is their client), paint their
// tiles (the port's SkiaPaintingEngine: recorded on the main thread,
// played back on worker threads) and composite them (SkiaCompositingLayer:
// transforms, opacity, clips, filters, CSS animations of transform and
// opacity run on the compositor's clock, damage). The host keeps the
// scene (the layers made, the root and its children), runs WebCore's
// rendering update when the frame clock says (a DisplayRefreshMonitor of
// the port: requestAnimationFrame and the rendering update at the
// display's rate) and composes frames into a raster frame of the view's
// size, with the damage of each.
//
// On the GPU when it can (WPE's way): the compositor thread owns a GL
// context of ANGLE's surfaceless EGL display (PlatformDisplayMlx.h), the
// layers' targets are TextureMapperLayers, their tiles textures, and
// WebKit's TextureMapper composes them into a framebuffer of the view's
// size, of which each frame's damage is read back into the raster frame
// (Threaded: asynchronously, the frame ready when its read is done).
// On the CPU (no Vulkan device, setGPUCompositingAllowed(false),
// MLX_COMPOSITING=cpu, or a GPU that is given up: its trial picture wrong,
// MlxGPUTrial.h, or its device lost in the middle of a page, which then goes
// on here until there is a new one): SkiaCompositingLayer composes the layers
// straight into a raster frame of the compositor's own, exchanged for the
// last one when it is done (m_frameLock: the rule).
// A page whose frame our own driver refused, or had no room for, begins anew
// on the GPU, and goes to the CPU for a while when it is refused again
// (goOnAfterGPU); the other pages stay where they are.
// Between the two, the card without graphics (MLX_COMPOSITING=card, or no
// GL on it): SkiaCompositingLayer's drawing done by compute kernels
// (MlxCardCanvas.h), any frame that they cannot by the CPU.
//
// Threaded (Voyager): a compositor thread composes when something asks for
// a frame (a rendering update, a scroll of the scrolling thread, a running
// animation), on the ticks of MlxDisplayLink, the process's frame clock;
// the embedder takes each frame and its damage (takeFrame) when told one
// is ready (the frame-ready callback, on the compositor thread). Wheel
// events go to the scrolling thread first (WebCore's ThreadedScrollingTree,
// as WebKit2's EventDispatcher sends them), which scrolls the layers
// without the main thread; what it cannot handle goes to the main thread.
//
// Synchronous (webcore-dump): composite() composes on the calling thread
// (on the GPU: on the compositor's thread, waited for), after the painting
// of the tiles is done.
#pragma once

#include "CoordinatedPlatformLayer.h"
#include "DisplayRefreshMonitorFactory.h"
#include "GraphicsLayerFactory.h"
#include "IntRect.h"
#include "IntSize.h"
#include "PlatformWheelEvent.h"
#include "ScrollingNodeID.h"
#include "port/embed/MlxCardCanvas.h"
#include <array>
#include <atomic>
#include <memory>
#include <optional>
#include <wtf/Function.h>
#include <wtf/HashMap.h>
#include <wtf/HashSet.h>
#include <wtf/Lock.h>
#include <wtf/MonotonicTime.h>
#include <wtf/OptionSet.h>
#include <wtf/RefPtr.h>
#include <wtf/RunLoop.h>
#include <wtf/Seconds.h>
#include <wtf/TZoneMallocInlines.h>
#include <wtf/Vector.h>
#include <wtf/WeakPtr.h>
#include <wtf/WorkQueue.h>
#include <wtf/text/WTFString.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkRegion.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

class SkCanvas;

namespace WebCore {

class Damage;
class GraphicsLayer;
class GraphicsLayerCoordinated;
class LocalFrame;
class NativeImage;
class Page;
class ScrollableArea;
class ScrollingCoordinator;
class ScrollingTree;
class Settings;
class ThreadedScrollingTree;
enum class WheelEventProcessingSteps : uint8_t;
class SkiaPaintingEngine;

class MlxDisplayLinkObserver;
class MlxDarkPage;

class MlxLayerTreeHost final : public GraphicsLayerFactory, public CoordinatedPlatformLayer::Client, public DisplayRefreshMonitorFactory, public CanMakeWeakPtr<MlxLayerTreeHost> {
    WTF_MAKE_NONCOPYABLE(MlxLayerTreeHost);
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxLayerTreeHost);
public:
    enum class Mode : bool { Threaded, Synchronous };

    MlxLayerTreeHost(Page&, Mode);
    ~MlxLayerTreeHost();

    // The settings of a composited page: compositing forced (the view's
    // root has a layer: the main frame scrolls on the scrolling thread),
    // fixed elements composited, frames and overflow scrolled
    // asynchronously, damage propagated for compositing from it.
    static void configure(Settings&);

    // Whether hosts made from now on may compose on the GPU (true by
    // default: on the GPU when a display exists, on any Vulkan device,
    // software ones included; MLX_COMPOSITING=cpu never);
    // false is the CPU's compositor (an embedder's --no-gpu-compositing).
    static void setGPUCompositingAllowed(bool);
    // Whether this host composes on the GPU.
    bool composesOnGPU() const { return m_onGPU; }
    // Whether the card without its graphics is tried by the first frame
    // (MlxCardCanvas.h): it says itself what came of it.
    bool mayComposeOnCard() const { return m_mayComposeOnCard; }
    // Why the host composes where it does (the device, or what chose).
    const String& compositingReason() const { return m_compositingReason; }
    // How the page is composed, and who paints its tiles, in words for a
    // person ("by the processor (no Vulkan device)"); and how long until the
    // GPU is tried again, where it is to be.
    String wayInWords() const;
    String tilesInWords() const;
    std::optional<Seconds> gpuTriedAgainIn() const;

    // The host of LAYER's page (the client of its platform layer).
    static MlxLayerTreeHost& of(const GraphicsLayerCoordinated&);

    // What the page's ChromeClient forwards.
    GraphicsLayerFactory* graphicsLayerFactory() { return this; }
    DisplayRefreshMonitorFactory* displayRefreshMonitorFactory() { return this; }
    void attachRootGraphicsLayer(GraphicsLayer*);
    void attachViewOverlayGraphicsLayer(GraphicsLayer*);
    // The rendering update is due (RenderingUpdateScheduler, on the
    // frame clock's tick): run now, or after the frame of the one before.
    void triggerRenderingUpdate();
    // (The page's asynchronous scrolling: WebCore's threaded coordinator
    // and tree, as WPE's; the host finds the tree on its page.)
    static RefPtr<ScrollingCoordinator> createScrollingCoordinator(Page&);
    // (For it: the scrolling thread animates a scroll of the page's.)
    static void scrollAnimationBegins(Page&);
    // (A composited scrolled area's scrollbars drawn by the scrolling
    // thread; ChromeClient::ensureScrollbarsController.)
    static void ensureScrollbarsController(Page&, ScrollableArea&);

    // The view's size (the frame's), whether its frames are wanted (a tab
    // shown), whether its layers are painted in forced dark, and what is
    // seen where nothing of the page is (before it has painted, past a
    // frame smaller than the window): 0xFFRRGGBB, white at first.
    void setSize(const IntSize&);
    void setVisible(bool);
    void setForcedDark(bool);
    bool paintsForcedDark() const { return m_forcedDark.load(); }
    // (Main thread: the grounds of its layers, for painting them dark.)
    MlxDarkPage& darkPage() { return *m_darkPage; }
    void setGround(uint32_t);

    // WebCore's rendering update: style, layout, animation frames, the
    // layers' changes flushed (tiles recorded), the scene committed, a
    // frame asked for.
    void updateRendering();

    // Threaded: CALLBACK runs after each frame, on the compositor's thread
    // or the one that waits for the card, and with no lock of the host's
    // that anybody else waits for: it must not call the host. Set from any
    // thread; when this returns, the callback there was before is not
    // running and will not be called again.
    void setFrameReadyCallback(Function<void()>&&);

    // The frame's way into the window. These may be called from ANY
    // thread, one call at a time among them (m_takeLock sees to that), and
    // beside wheelFromAnyThread and everything the main thread does with
    // the host but its destruction: none of them waits for the main thread.
    // (The lock is the main thread's too while the page changes its
    // compositor, leaveCompositor to the end of startCompositor: a frame
    // is taken from the one before, or from the next, not from the
    // middle. The compositor's thread never takes it.)
    //
    // The last frame copied into PIXELS (WIDTH x HEIGHT, STRIDE words a
    // row; what the frame does not cover is cleared), DAMAGE the
    // rectangles that changed since the last take (all of it after a
    // resize or a first take); false when no frame is composed yet.
    // (INTACT: nobody but takes of this size wrote into these pixels, or
    // into others that frames were taken into: a window's buffers in turn.
    // Only what these lack of the last frame is copied.)
    bool takeFrame(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact = false);
    // The same for a thread that may wait for the card (a window's own
    // frame thread, not a loop that has to turn): where the card copies
    // the frame (fetchFrame), its copy is waited for here, with no lock of
    // the host's held, and then taken; a frame is presented once, not
    // fetched and presented.
    bool takeFrameFromAnyThread(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact = false);
    // Whether takeFrame's frame is copied into the pixels by the GPU (the
    // pixels then memory the GPU can import: a wl_shm pool's).
    bool presentsDirectly() const;
    // Whether a frame was composed since the last take.
    bool hasNewFrame() const { return m_newFrame.load(); }
    // The last frame wanted in PIXELS, one of the window's buffers, which
    // holds a frame taken before (takeFrame's INTACT): true when the card
    // copies it there now. Then nothing is drawn into the window's buffers,
    // and none is let go, while it is on its way (fetching); the frame's
    // callback is called when it is not any more, and takeFrame has it at
    // once. False: takeFrame it now.
    bool fetchFrame(uint32_t* pixels, int width, int height, int stride);
    bool fetching() const;

    // Synchronous: the scene composed into CANVAS now (the tiles' painting
    // waited for); the damage of this frame in DAMAGE when given.
    void composite(SkCanvas&, Vector<IntRect>* damage = nullptr);
    // Synchronous: whether CSS animations of the layers still run (another
    // composite() shows their next state).
    bool hasRunningAnimations() const { return m_animationsRunning.load(); }

    // A wheel event: to the scrolling thread first. (The main thread; the
    // page's scrolling tree is made here when there is none yet.)
    void handleWheelEvent(LocalFrame&, const PlatformWheelEvent&);
    // The same from any thread, and never waiting for the main thread: the
    // scrolling thread moves the layers and the compositor composes them
    // while the page computes. The page's listeners hear of the step
    // afterwards; one that may prevent it is asked first, for 50 ms at most
    // (MlxLayerTreeHost.cpp, "Wheel events"). Before the page has a
    // scrolling tree the step goes to the main thread and scrolls when that
    // comes to it.
    void wheelFromAnyThread(const PlatformWheelEvent&);
    // What the scrolling thread scrolled is the page's now (its scroll
    // position, its hit tests), not at its next update: before a click is
    // given to a page that was scrolled a moment ago. (The main thread.)
    void takeOverScrolls();
    // The scrolling thread is done with what it was given before this call.
    // It waits for the main thread nowhere without an end of its own; it is
    // waited for no longer than 50 ms all the same. (Any other thread.)
    static void waitForScrollingThread();
    // How many steps wheelFromAnyThread was given that are not done with:
    // the scrolling thread has them, or the main thread is to do or to
    // answer them, by its loop's next turns. (Any thread.)
    unsigned wheelsUnderway() const { return m_wheelsUnderway; }
    // Whether wheelFromAnyThread(EVENT) would scroll without asking the
    // page. (Any thread.)
    bool scrollsWithoutPage(const PlatformWheelEvent&);
    // Where the page and every box in it are scrolled to, the steps
    // wheelFromAnyThread was given before this call taken; FUNCTION called
    // with the page as it was scrolled then, whatever was scrolled since
    // (what the user pressed is pressed on what was seen), which is so again
    // after it. (Any thread but the scrolling thread, and with
    // waitForScrollingThread's wait; the main thread.)
    struct ScrolledTo {
        ScrollingNodeID node;
        FloatPoint position;
        std::optional<FloatPoint> viewport;
    };
    Vector<ScrolledTo> scrolledFromAnyThread();
    void asScrolled(const Vector<ScrolledTo>&, NOESCAPE const Function<void()>&);
    // The wheel's steps counted, any thread: all that came, those the
    // scrolling thread scrolled without the main thread, and the frames
    // composed for layers that the scrolling thread moved.
    struct WheelCounts {
        uint64_t steps { 0 };
        uint64_t scrolledAtOnce { 0 };
        uint64_t askedOfPage { 0 };
        uint64_t letPassByDeadline { 0 };
        uint64_t framesForScrolls { 0 };
    };
    WheelCounts wheelCounts() const;

    // Counts: the layers' contents recorded on the main thread (paints),
    // frames composed, and what the frames of the last second were (the
    // second up to the last frame's end).
    unsigned paints() const { return m_paints.load(); }
    unsigned frames() const { return m_frames.load(); }
    struct LastSecond {
        unsigned frames { 0 };
        // Frames a second, when each of them was wanted by the time the
        // one before was done (or on the next ticks): how fast frames are
        // made. Without a value nothing changed between two of them (a
        // blinking caret: two a second), and their number says nothing of
        // the speed.
        std::optional<double> rate;
        // The largest of its frames: the layers' changes taken (flush),
        // the update's wait for its tiles' painting on the workers
        // (tiles), the wait for the frame's pixels (wait), the painting.
        Seconds flush;
        Seconds tiles;
        Seconds wait;
        Seconds paint;
        // What was painted, in the frame that painted most: the bounds of
        // its damage and the pixels in it.
        IntSize damage;
        uint64_t pixels { 0 };
    };
    LastSecond lastSecond() const;
    // What every host of the process did since it began, as sums: for the
    // one line a browser says of its frames every few seconds and its
    // page of them (Voyager's VOYAGER_TRACE=gpu, voyager://gpu); a reader
    // takes two and subtracts. Counting is a few atomic adds a frame.
    struct GPUFigures {
        // Frames composed, and in them: the layers' changes taken with
        // the tiles' uploads (flush), the wait of updates for their
        // tiles' painting (tiles), the wait for the frame's pixels
        // (wait), the composing itself (compose).
        uint64_t frames { 0 };
        Seconds flush;
        Seconds tiles;
        Seconds wait;
        Seconds compose;
        // The page's updates on the main thread (style, layout, the
        // layers' recording) and their time.
        uint64_t updates { 0 };
        Seconds update;
        // Frames the embedder took and the time that held its thread; of
        // them those fetched (fetchFrame), and the time from its asking
        // for one until it was drawn; of frames presented by the card, the
        // giving of ANGLE's work to the card (submit), the time from there
        // until the card had drawn the frame and copied it into the
        // window's buffer (copy), and the bytes copied.
        uint64_t takes { 0 };
        Seconds take;
        uint64_t fetches { 0 };
        Seconds fetch;
        uint64_t presents { 0 };
        Seconds submit;
        Seconds copy;
        uint64_t presentedBytes { 0 };
        // Our own driver's counts (mlxVulkanFigures of libmlxvulkan, in
        // the order of projects/brix/vulkan/figures.mlx): submits, words,
        // nanoseconds in the card's submit, waits, nanoseconds in them,
        // draws, passes, copy packets, bytes copied, submits without
        // room. `driverNumbers` is 0 with another driver or none.
        std::array<uint64_t, 10> driver { };
        unsigned driverNumbers { 0 };
    };
    WEBCORE_EXPORT static GPUFigures gpuFigures();
    // (Called where a frame is presented and taken.)
    static void notePresented(Seconds submit, Seconds copy, uint64_t bytes);
    static void noteTaken(Seconds held);
    static void noteCopied(Seconds);
    static void noteFetched(Seconds);
    static void noteUpdated(Seconds);
    void didPaintLayer() { ++m_paints; }
    // Somebody waits for what a page shows next (the embedder's input, a
    // load it begins): for a moment all processors paint and no frame
    // waits for its pace (MlxPaintWorkers.h).
    static void somebodyWaits();
    // On the GPU, with counting asked for (setCountsTextures): the GL
    // textures in the compositors' share group (BitmapTexturePool's,
    // WebGL's, the frames' targets), counted by the compositor thread
    // twice a second at most while it composes.
    void setCountsTextures(bool counts) { m_countsTextures = counts; }
    unsigned textures() const { return m_textures.load(); }

    // The page goes away: the layers let go, the compositor stopped.
    void invalidate();

    // The frame clock's tick (MlxDisplayLink, its thread): false once no
    // frame is wanted.
    bool displayLinkFired(MonotonicTime);

private:
    bool takeFrameLocked(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact) WTF_REQUIRES_LOCK(m_takeLock);
    bool fetchFrameLocked(uint32_t* pixels, int width, int height, int stride, bool waitsForQuickCard) WTF_REQUIRES_LOCK(m_takeLock);
    bool fetchingLocked() const WTF_REQUIRES_LOCK(m_takeLock);
    void sayFrameReady();
    bool presentFrame(uint32_t* pixels, int width, int height, int stride, Vector<IntRect>& damage, bool intact) WTF_REQUIRES_LOCK(m_takeLock);
    struct Fetch;
    void startFetch(Ref<Fetch>&&);
    bool takeFetched(uint32_t* pixels, const IntSize&, int stride, Vector<IntRect>& damage, bool intact) WTF_REQUIRES_LOCK(m_takeLock);
    bool frameWaitsForCardLocked() WTF_REQUIRES_LOCK(m_stateLock);

    // GraphicsLayerFactory
    Ref<GraphicsLayer> createGraphicsLayer(GraphicsLayer::Type, GraphicsLayerClient&) final;

    // CoordinatedPlatformLayer::Client
    void attachLayer(CoordinatedPlatformLayer&) final;
    void detachLayer(CoordinatedPlatformLayer&) final;
    SkiaPaintingEngine& paintingEngine() const final { return *m_paintingEngine; }
    Ref<CoordinatedImageBackingStore> imageBackingStore(Ref<NativeImage>&&) final;
    void notifyCompositionRequired() final;
    bool isCompositionRequiredOrOngoing() const final;
    void requestComposition(CompositionReason) final;
    RunLoop* compositingRunLoop() const final;
    int maxTextureSize() const final { return 8192; }
    void willPaintTile() final { ++m_pendingTiles; }
    void didPaintTile() final;

    // DisplayRefreshMonitorFactory
    RefPtr<DisplayRefreshMonitor> createDisplayRefreshMonitor(PlatformDisplayID) final;

    // A frame made, for lastSecond().
    struct FrameRecord {
        MonotonicTime asked;
        MonotonicTime ended;
        // (The end of the frame before it, and whether it followed that
        // one: countFrame.)
        MonotonicTime before;
        bool followed { false };
        Seconds flush;
        Seconds tiles;
        Seconds wait;
        Seconds paint;
        IntSize damage;
        uint64_t pixels { 0 };

        // DAMAGE of a frame of SIZE (none: the whole of it).
        void painted(const IntSize& size, const std::optional<Damage>&);
    };

    // (How long a page is behind the others until its tiles go, and how
    // long after its last frame it is at rest.)
    static constexpr Seconds tilesHeldUnseen = 10_s;
    static constexpr Seconds restBegins = 4_s;
    void holdTiles(bool);
    void forgetBetweenFrames();
    void restLater();
    void updateRootChildren();
    bool flushScene();
    void flushPendingState();
    void commitScene();
    void flushCompositingState(const OptionSet<CompositionReason>&);
    void oweDamage();
    void payDamageOwed();
    void requestCompositionForRenderingUpdate();
    void scheduleFrameLocked() WTF_REQUIRES_LOCK(m_stateLock);
    void renderFrame();
    void renderFrameOnGPU(bool& running, MonotonicTime& locked, MonotonicTime& composed, FrameRecord&);
    void takeReads(bool wait);
    void scheduleReadPoll();
    bool paintFrame(SkCanvas&, std::optional<Damage>& frameDamage, bool targetValid, NOESCAPE const Function<void(const SkRegion*)>& willPaint);
    bool paintLayers(SkCanvas&, std::optional<Damage>& frameDamage, bool targetValid);
    // The frame composed on the card into PIXELS, FRAMECANVAS's (PAGES: the
    // card may write into them itself, MlxFramePixels; LAST: the
    // frame before, null when there is none), or by the processor what the
    // card does not take.
    bool paintFrameOnCard(SkCanvas& frameCanvas, uint32_t* pixels, bool pages, const uint32_t* last, std::optional<Damage>& frameDamage, NOESCAPE const Function<void(const SkRegion*)>& willPaint);
    // The GPU's compositor (its GL context, TextureMapper and framebuffer,
    // on the compositor thread): the frame of SIZE composed (only its
    // damage when TARGETVALID), the damage in FRAMEDAMAGE; false when its
    // context is lost.
    struct GPUCompositor;
    bool paintFrameOnGPU(const IntSize&, std::optional<Damage>& frameDamage, bool targetValid, bool& running);
    // The compositor of the page: begun (the constructor); a frame of the
    // GPU's that is not to be shown (its device lost, or, on our own driver,
    // drawn with an error), after which the compositor's thread shows none
    // (stopComposingOnGPU) and the main thread takes the page to its next
    // compositor, its layers made anew (goOnAfterGPU, changeCompositor); the
    // GPU's return (PlatformDisplayMlx.h, mlxWhenGPUReturns).
    void startCompositor();
    void leaveCompositor();
    void changeCompositor();
    void stopComposingOnGPU();
    void goOnAfterGPU(unsigned error);
    void waitForGPU();
    void letGoOfGPU();
    void comeBackToGPU();
    static void sayOfPage(const String&);
    static HashSet<MlxLayerTreeHost*>& allHosts();
    static void forEachHost(void (MlxLayerTreeHost::*)());
    void didTakeRenderingUpdate();
    void wheelOnThread(Ref<ThreadedScrollingTree>&&, const PlatformWheelEvent&, MonotonicTime);
    void wheelToMainThread(const PlatformWheelEvent&, OptionSet<WheelEventProcessingSteps>);
    void wheelToMainThreadLocked(const PlatformWheelEvent&, OptionSet<WheelEventProcessingSteps>) WTF_REQUIRES_LOCK(m_stateLock);
    void wheelAskedOfPage(uint64_t question, const PlatformWheelEvent&, OptionSet<WheelEventProcessingSteps>);
    void wheelDeadline(uint64_t question);
    void scrollOnThread(ThreadedScrollingTree&, const PlatformWheelEvent&, OptionSet<WheelEventProcessingSteps>);
    void didScrollOnThread(ThreadedScrollingTree&);
    void startTestWheel();
    void didCompositeRenderingUpdate();
    void beginNextUpdatesFrameLocked() WTF_REQUIRES_LOCK(m_stateLock);
    bool updateWaitsForPace();
    bool animationWaitsLocked(MonotonicTime) WTF_REQUIRES_LOCK(m_stateLock);
    void addReasonLocked(CompositionReason, MonotonicTime asked) WTF_REQUIRES_LOCK(m_stateLock);
    void waitForTilesLocked() WTF_REQUIRES_LOCK(m_stateLock);
    void countFrame(FrameRecord&&);
    static void noteFrame(const FrameRecord&);
    RefPtr<ScrollingTree> mainThreadScrollingTree();

    WeakPtr<Page> m_page;
    Mode m_mode;
    Ref<CoordinatedPlatformLayer> m_rootLayer;
    GraphicsLayer* m_rootCompositingLayer { nullptr };
    GraphicsLayer* m_overlayCompositingLayer { nullptr };
    std::unique_ptr<SkiaPaintingEngine> m_paintingEngine;
    HashMap<uint64_t, Ref<CoordinatedImageBackingStore>> m_imageBackingStores;
    // (Written on the main thread, under m_frameLock.)
    IntSize m_size;
    std::atomic<bool> m_forcedDark { false };
    const std::unique_ptr<MlxDarkPage> m_darkPage;
    std::atomic<uint32_t> m_ground { 0xFFFFFFFF };
    std::atomic<bool> m_visible { true };
    // (The main thread's: whether the layers may have tiles, and how often
    // the page went behind the others.)
    bool m_holdsTiles { true };
    unsigned m_timesHidden { 0 };
    bool m_invalidated { false };
    // (False once the host is gone: what was dispatched to the main
    // thread before then does nothing.)
    std::shared_ptr<std::atomic<bool>> m_alive;

    // The scene (CoordinatedSceneState's): the layers made (main thread),
    // those handed to the compositor at the last flush, those it has.
    Lock m_layersLock;
    HashSet<Ref<CoordinatedPlatformLayer>> m_layers WTF_GUARDED_BY_LOCK(m_layersLock);
    HashSet<Ref<CoordinatedPlatformLayer>> m_layersToRemove;
    // The layer behind a layer (its backdrop filter's), by the identifier of
    // the one it is behind: GraphicsLayerCoordinated's destructor leaves it
    // with a pointer to itself.
    HashMap<PlatformLayerIdentifier, Ref<CoordinatedPlatformLayer>> m_backdrops;
    Lock m_pendingLayersLock;
    HashSet<Ref<CoordinatedPlatformLayer>> m_pendingLayers WTF_GUARDED_BY_LOCK(m_pendingLayersLock);
    HashSet<Ref<CoordinatedPlatformLayer>> m_pendingLayersToRemove WTF_GUARDED_BY_LOCK(m_pendingLayersLock);
    HashSet<Ref<CoordinatedPlatformLayer>> m_committedLayers;
    // The damage frames without a rendering update took of layers whose
    // change comes with the next one (oweDamage; the layers' addresses
    // only, compared with those committed. Compositor thread).
    HashMap<CoordinatedPlatformLayer*, std::optional<Damage>> m_damageOwed;
    Lock m_sceneStateLock;
    std::atomic<bool> m_didChangeLayers { false };
    std::atomic<unsigned> m_pendingTiles { 0 };

    // The rendering update's pacing (LayerTreeHost's): one at a time,
    // the next after the compositor has shown the one before.
    bool m_compositionRequired { false };
    bool m_compositionRequiredInScrollingThread { false };
    bool m_isWaitingForRenderer { false };
    bool m_scheduledWhileWaitingForRenderer { false };
    bool m_isUpdatingRendering { false };
    // (The same for the scrolling thread: when the update that runs began,
    // the monotonic clock's seconds; 0 while none runs.)
    std::atomic<double> m_mainUpdatesSince { 0 };
    bool m_pendingResize { false };
    // (When the update that runs was wanted: when it began, or when it was
    // due while the compositor still showed the one before.)
    MonotonicTime m_updateWanted;
    // (WheelSequence and the sequence's state: below, under m_stateLock.)
    enum class WheelSequence : uint8_t { Asked, LetPass, Prevented };
    // The updates' pace (updateWaitsForPace): the one that waits, when the
    // last began, and how long after the last frame that changed a pixel
    // the page's updates rest.
    static constexpr Seconds updatesRestAfter = 1500_ms;
    std::unique_ptr<RunLoop::Timer> m_paceTimer;
    MonotonicTime m_lastUpdate;

    // The compositor (ThreadedCompositor's state).
    RefPtr<WorkQueue> m_compositorQueue;
    std::unique_ptr<MlxDisplayLinkObserver> m_displayLinkObserver;
    mutable Lock m_stateLock;
    OptionSet<CompositionReason> m_reasons WTF_GUARDED_BY_LOCK(m_stateLock);
    // (When the first of the reasons came.)
    MonotonicTime m_asked WTF_GUARDED_BY_LOCK(m_stateLock);
    bool m_frameScheduled WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    bool m_frameInProgress WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    bool m_waitingForTiles WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    // (Since when, and how long the update to be shown next waited.)
    MonotonicTime m_waitingForTilesSince WTF_GUARDED_BY_LOCK(m_stateLock);
    // When the last two rendering updates asked for their frames.
    MonotonicTime m_updateAsked WTF_GUARDED_BY_LOCK(m_stateLock);
    MonotonicTime m_updateAskedBefore WTF_GUARDED_BY_LOCK(m_stateLock);
    Seconds m_waitedForTiles WTF_GUARDED_BY_LOCK(m_stateLock);
    bool m_notifyRenderingUpdate WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    // (The frames in a row that only an animation wanted and that changed
    // no pixel, half a second of them: it rests. When the last frame ended.)
    static constexpr unsigned framesUnseenBeforeRest = 30;
    unsigned m_framesUnseen WTF_GUARDED_BY_LOCK(m_stateLock) { 0 };
    MonotonicTime m_lastFrameEnded WTF_GUARDED_BY_LOCK(m_stateLock);
    // (When the last frame that changed a pixel ended.)
    MonotonicTime m_lastFrameSeen WTF_GUARDED_BY_LOCK(m_stateLock);
    RefPtr<ScrollingTree> m_scrollingTree WTF_GUARDED_BY_LOCK(m_stateLock);
    // A wheel's sequence of steps (any thread: wheelFromAnyThread, the
    // scrolling thread's deadline, the main thread's answer): when the last
    // step came, what the page did with the first that it could prevent,
    // and the question that is out: its number (0: none), whether the main
    // thread has come to it, its step, and the steps that came since and
    // wait for the answer.
    MonotonicTime m_wheelBefore WTF_GUARDED_BY_LOCK(m_stateLock);
    WheelSequence m_wheelSequence WTF_GUARDED_BY_LOCK(m_stateLock) { WheelSequence::Asked };
    uint64_t m_wheelQuestion WTF_GUARDED_BY_LOCK(m_stateLock) { 0 };
    uint64_t m_wheelQuestions WTF_GUARDED_BY_LOCK(m_stateLock) { 0 };
    bool m_wheelQuestionAtMain WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    // (The questions decided without the page that the main thread has not
    // come to: it does not answer.)
    unsigned m_wheelsUnheard WTF_GUARDED_BY_LOCK(m_stateLock) { 0 };
    // (The last answer was that the sequence is the page's: the next one is
    // waited for however long it takes.)
    bool m_wheelWasThePages WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    std::optional<PlatformWheelEvent> m_wheelAsked WTF_GUARDED_BY_LOCK(m_stateLock);
    Vector<PlatformWheelEvent> m_wheelHeld WTF_GUARDED_BY_LOCK(m_stateLock);
    // The steps on their way to the main thread, one task there for all that
    // come until it begins (wheelToMainThread); none once it has begun, or
    // when another question went out after it.
    struct WheelForPage;
    RefPtr<WheelForPage> m_wheelForPage WTF_GUARDED_BY_LOCK(m_stateLock);
    // The page's layers, and the scrolling tree's nodes with them, are being
    // made anew (changeCompositor): the wheel's steps wait for the main
    // thread, whose they are then.
    std::atomic<bool> m_treeChanges { false };
    // The scrolling thread scrolled since the frame clock's last tick: the
    // tree is ticked (its positions applied where the main thread is late).
    bool m_treeMoved WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    // When the last frame was begun at once for layers that the scrolling
    // thread moved: one a tick, the rest at the tick.
    MonotonicTime m_scrollFrameBegan WTF_GUARDED_BY_LOCK(m_stateLock);
    // (The page has an element that only the main thread scrolls right:
    // said once.)
    std::atomic<bool> m_saidSynchronousScrolling { false };
    // When the scrolling thread asked the main thread of such a page
    // whether it is there (seconds; 0: answered), and whether it said that
    // it is not.
    std::atomic<double> m_mainAskedSince { 0 };
    std::atomic<bool> m_saidSilent { false };
    // While the scrolling thread applies the positions of a scroll of its
    // own (didScrollOnThread): requestComposition begins that frame at once.
    std::atomic<bool> m_ownScroll { false };
    std::atomic<uint64_t> m_wheelSteps { 0 };
    std::atomic<unsigned> m_wheelsUnderway { 0 };
    std::atomic<uint64_t> m_wheelsScrolledAtOnce { 0 };
    std::atomic<uint64_t> m_wheelsAsked { 0 };
    std::atomic<uint64_t> m_wheelsLetPassByDeadline { 0 };
    std::atomic<uint64_t> m_framesForScrolls { 0 };
    Lock m_frameReadyLock;
    Function<void()> m_frameReady WTF_GUARDED_BY_LOCK(m_frameReadyLock);
    // The frame's way into the window, one taker at a time, and not while
    // the page changes its compositor (above: takeFrame). Order: m_takeLock,
    // then m_stateLock, then m_frameLock; who holds it may wait for the
    // compositor's thread (presentFrame), which therefore never takes it.
    // Under it: m_fetch, m_fetchesTook, and for those who are not the
    // compositor's thread m_presentsDirectly, m_fetches, m_compositorQueue.
    mutable Lock m_takeLock;
    std::atomic<bool> m_animationsRunning { false };
    std::unique_ptr<GPUCompositor> m_gpu;
    // (Not on the GPU: the card's compute kernels, MlxCardCanvas.h; null
    // when frames are the processor's.)
    std::unique_ptr<MlxCardCompositor> m_card;
    bool m_onGPU { false };
    bool m_mayComposeOnCard { false };
    // (On the GPU, Threaded: frames read back asynchronously.)
    bool m_asynchronousReads { false };
    // (On the GPU in the Threaded mode, the frame copied by the GPU into
    // the embedder's buffer when it is taken: presentFrame.)
    bool m_presentsDirectly { false };
    // (Directly, unless MLX_COMPOSITOR_PRESENT=wait: fetched, fetchFrame.
    // The one under way, or done and not taken yet, the main thread's;
    // whether a frame waits to be composed until it is there.)
    bool m_fetches { false };
    RefPtr<Fetch> m_fetch;
    // From the asking until it was there, the last ones' (quickCard).
    Seconds m_fetchesTook;
    bool m_frameHeld WTF_GUARDED_BY_LOCK(m_stateLock) { false };
    bool m_readPollScheduled { false };
    // (From the end of a compositor until there is the next.)
    std::atomic<bool> m_compositorGone { false };
    String m_compositingReason;
    bool m_tilesOnGPU { false };
    // (Whether the last frame was the card's compute kernels'.)
    std::atomic<bool> m_cardComposed { false };
    // The page's own trouble with the GPU (main thread): since when it is
    // composed there, its errors in a row, until when it stays away and why.
    MonotonicTime m_gpuSince;
    unsigned m_errorsInARow { 0 };
    MonotonicTime m_gpuAgainAt;
    String m_whyNotGPU;
    bool m_comesBackWhenShown { false };
    // (On the GPU: the damage the layers' TextureMapperLayers infer in the
    // view's coordinates, shared by all, as LayerTreeHost's.)
    std::shared_ptr<Damage> m_globalDamage;

    // The frames between the compositor, which paints them, and the
    // embedder, which takes them (takeFrame, main thread).
    //
    // The rule: m_frameLock is held to hand a frame over or to copy it,
    // never while one is painted (nor while layers are flushed or a lock
    // of a layer is waited for). So the main thread waits for the
    // exchange of two buffers at most, however long a frame paints, and
    // the compositor for the copy of a frame.
    //
    // Under m_frameLock, by either thread: m_size (written by the main
    // thread only, which reads it without), m_frameDamage,
    // m_frameDamageFull, m_frameValid, m_frameReadable, m_taken. m_frame is
    // written by the compositor thread only, under the lock; so the
    // compositor thread reads it without, the main thread under it.
    // The compositor thread's own, with no lock: m_target, m_targetStale,
    // the layers' targets, m_gpu. Atomic: m_newFrame, m_hasFrame,
    // m_forcedDark, m_visible, the counts. m_asynchronousReads and
    // m_presentsDirectly change only while the main thread waits for the
    // compositor thread (the constructor, presentFrame, goOnAfterGPU).
    // m_frameReady is
    // set before the first rendering update.
    //
    // What the main thread does while a frame paints is for the next one:
    // a new size (setSize) finds m_frame of another size then; a wish for
    // a whole frame (wantWholeFrame) is m_frameValid cleared, which the
    // frame that paints took when it began and does not set again. A page
    // that goes away (invalidate) waits on the compositor's queue for the
    // frame that paints, and none follows.
    struct Frame {
        MlxFramePixels pixels;
        IntSize size;

        // A frame of SIZE, transparent.
        static Frame ofSize(const IntSize&);
    };
    void wantWholeFrame();
    bool beginFrame(IntSize&);
    bool paintTarget(const IntSize&, bool valid, std::optional<Damage>&, bool& running);
    void completeTarget(const SkRegion* painted);
    Seconds handOver(const std::optional<Damage>&, NOESCAPE const Function<void()>& finish);
    void sayNewFrameLocked();
    template<typename Rects> void addDamageLocked(const Rects&) WTF_REQUIRES_LOCK(m_frameLock);
    Lock m_frameLock;
    // The last frame finished, and its damage since the embedder took one.
    Frame m_frame;
    Vector<IntRect> m_frameDamage WTF_GUARDED_BY_LOCK(m_frameLock);
    bool m_frameDamageFull WTF_GUARDED_BY_LOCK(m_frameLock) { true };
    // The pixels frames were taken into, the last first, and where they are
    // not the frame that was taken last.
    struct Taken {
        uint32_t* pixels;
        int stride;
        SkRegion lacks;
    };
    Vector<Taken> m_taken WTF_GUARDED_BY_LOCK(m_frameLock);
    bool holdsLastFrame(const uint32_t* pixels, int stride) const WTF_REQUIRES_LOCK(m_frameLock);
    SkRegion takenLacks(uint32_t* pixels, int stride, const IntSize&) WTF_REQUIRES_LOCK(m_frameLock);
    // Whether the next frame may paint only what changed since the last.
    bool m_frameValid WTF_GUARDED_BY_LOCK(m_frameLock) { false };
    // Whether m_frame is to be taken.
    bool m_frameReadable WTF_GUARDED_BY_LOCK(m_frameLock) { false };
    std::atomic<bool> m_newFrame { false };
    // On the CPU, the frame that is painted: handed over, it is the last
    // frame and that one's pixels the next target; they hold the last
    // frame too, except in m_targetStale.
    Frame m_target;
    SkRegion m_targetStale;
    // (The compositor thread's: restLater() looks again.)
    bool m_restIsDue { false };
    std::atomic<bool> m_hasFrame { false };

    std::atomic<unsigned> m_paints { 0 };
    std::atomic<unsigned> m_frames { 0 };
    std::atomic<bool> m_countsTextures { false };
    std::atomic<unsigned> m_textures { 0 };
    MonotonicTime m_texturesCounted;
    // The frames of the last second.
    mutable Lock m_recordsLock;
    Vector<FrameRecord> m_records WTF_GUARDED_BY_LOCK(m_recordsLock);
};

// The frame chain's time line (MLX_TRACE_COMPOSITOR=2): whether it is
// written, and a line of it, WHO the thread.
bool mlxTracesChain();
void mlxSayOfChain(const char* who, const char* format, ...);
// MLX_FRAME_CHAIN=serial: the chain one step after the other, as it was.
bool mlxChainIsSerial();

// The CPU's compositor's filter results, kept by the thread that composes
// (SkiaCompositingLayerMlx.cpp): a frame begins; all let go.
void mlxBeginFilterFrame();
void mlxForgetFilterResults();

} // namespace WebCore

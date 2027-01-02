// Voyager's engine (PORT.md, M5): WebCore in Voyager's process, as the
// port's single-process embedding has it. This is the program's main: it
// keeps the tabs, each a Page of the port's clients (MlxFrameLoaderClient,
// the port's platform strategies; a chrome client that notes what needs
// painting and opens new tabs for window.open and `target=_blank`;
// WebCore's empty clients for the rest), and hands the window to
// voyager_run (projects/voyager/voyager.mlx, libvoyager.so), which owns the
// Wayland window (std.ui.host: wl_shm buffers, keys, clipboard) and calls
// back through the table of functions below: open, close and show a tab;
// load a URL in one; run WebCore's pending work (WTF's generic RunLoop,
// one cycle, every tab's: background tabs keep running); hand the shown
// tab's latest frame to the window's pixels with its damage (each tab's
// MlxLayerTreeHost composites its layers on a compositor thread at the
// display's rate, on the GPU when there is a Vulkan device, a software one
// included (else, or with --no-gpu-compositing or MLX_COMPOSITING=cpu, on
// the CPU), and scrolls on the scrolling thread,
// PORT.md "Compositing"; with --no-compositing the view is painted whole through
// GraphicsContextSkia, as before M8), and the pointer's, the wheel's and the keyboard's
// events to it (WebCore's EventHandler; text typed into an editable
// element through the Editor, editing keys as its commands; a link
// clicked with the middle button or Ctrl opens in a new tab behind), the
// selection's text and pasting, each tab's title, URL and loading,
// reloading and stopping, the desktop's colour scheme (dark: the Pages'
// dark appearance, so `prefers-color-scheme: dark` matches and a page that
// allows it is drawn dark, the theme's controls too, and what a page has
// light all the same is painted dark: the port's forced dark mode,
// MlxDarkMode.h, but on the sites voyager.conf leaves as they are,
// voyager_site_dark). Its internal pages are the voyager: scheme (the port's
// MlxSchemeHandler: no web page can reach them): voyager://, voyager://about
// and voyager://version, made by pages.mlx (voyager_page) from the facts
// gathered here; voyager://about/icon.png is the icon the build put in
// (VoyagerBuild.h). about:about and about:version (any about: but blank
// and srcdoc) are voyager://about and voyager://version.
//
//     voyager [--font FILE]... [--size WIDTHxHEIGHT] [--profile DIR] [--no-compositing] [--no-gpu-compositing] [FILE|URL]
//     (with neither, the start page: voyager://about)
//
// Built by ./mlx build webkit-mlx-voyager (mlx-out/webkit/mlx/bin/voyager);
// tools/check_voyager.sh runs it on the compositor.
#include "config.h"
#include "filter.h"

#include "Chrome.h"
#include "DeprecatedGlobalSettings.h"
#include "Document.h"
#include "DocumentFullscreen.h"
#include "DocumentLoader.h"
#include "Element.h"
#include "HTMLElement.h"
#include "HTMLVideoElement.h"
#include "FrameSelection.h"
#include "HitTestResult.h"
#include "HitTestRequest.h"
#include "Editor.h"
#include "EditorClient.h"
#include "EmptyClients.h"
#include "KeyboardEvent.h"
#include "SpellChecker.h"
#include "TextCheckerClient.h"
#include "UndoStep.h"
#include "EventHandler.h"
#include "EventNames.h"
#include "FocusController.h"
#include "FontRenderOptions.h"
#include "FrameLoadRequest.h"
#include "FrameLoader.h"
#include "GraphicsContextSkia.h"
#include "HandleUserInputEventResult.h"
#include "LocalFrame.h"
#include "LocalFrameInlines.h"
#include "LocalFrameView.h"
#include "NavigationAction.h"
#include "WindowFeatures.h"
#include "port/platform/graphics/mlx/MlxDarkImages.h"
#include "port/platform/graphics/mlx/MlxDarkMode.h"
#include "Page.h"
#include "PageConfiguration.h"
#include "PlatformKeyboardEvent.h"
#include "PlatformMouseEvent.h"
#include "PlatformWheelEvent.h"
#include "ResourceRequest.h"
#include "ScrollingCoordinator.h"
#include "ScrollingCoordinatorTypes.h"
#include "OriginAccessPatterns.h"
#include "SecurityPolicy.h"
#include "Settings.h"
#include "UserGestureIndicator.h"
#include "CommonAtomStrings.h"
#include "port/MlxWebPort.h"
#include "port/embed/MlxFrameLoaderClient.h"
#include "UserAgent.h"
#include "port/platform/mlx/MediaSessionMlx.h"
#include "port/platform/mlx/UserAgentMlx.h"
#include "CookieJar.h"
#include "port/embed/MlxNetwork.h"
#include "port/embed/MlxWebSocket.h"
#include "SocketProvider.h"
#include "port/embed/MlxPlatformStrategies.h"
#include "port/embed/MlxSchemeHandler.h"
#include "port/embed/MlxProfile.h"
#include "port/embed/MlxMemory.h"
#include "port/embed/MlxDownloads.h"
#include "port/embed/MlxLayerTreeHost.h"
#include "port/embed/MlxChromeClient.h"
#include "port/platform/mlx/PlatformScreenMlx.h"
#include <wtf/text/StringToIntegerConversion.h>
#include "FileChooser.h"
#include <wtf/FileSystem.h>
#include <hb-version.h>
#include <libxml/xmlversion.h>
#include <skia/core/SkMilestone.h>
#include <sqlite3.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <time.h>
#include <unicode/uvernum.h>
#include <zlib.h>
#if __has_include("voyager/VoyagerBuild.h")
#include "voyager/VoyagerBuild.h"
#else
#define VOYAGER_VERSION "0.1"
#define VOYAGER_BUILD "dev"
#define VOYAGER_GIT_COMMIT ""
#define VOYAGER_CODEGEN_EPOCH ""
static const unsigned char voyagerIcon[] = { 0 };
#endif
#include <JavaScriptCore/InitializeThreading.h>
#include <pal/SessionID.h>
#include <skia/core/SkCanvas.h>
#include <skia/core/SkSurface.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <utility>
#include <wtf/FileSystem.h>
#include <wtf/HashMap.h>
#include <wtf/MainThread.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RunLoop.h>
#include <wtf/Threading.h>
#include <wtf/threads/BinarySemaphore.h>
#include <wtf/Condition.h>
#include <wtf/Lock.h>
#include <wtf/ThreadSafeRefCounted.h>
#include <JavaScriptCore/VM.h>
#include "CommonVM.h"
#include "AsyncScrollingCoordinator.h"
#include <atomic>
#include <wtf/text/CString.h>

using namespace WebCore;

namespace {

// What Voyager's window asks of the engine: the functions of
// VoyagerEngine (voyager.mlx declares the same table). TAB is a tab's id
// (from open, or from opened for a tab the engine opened itself); the
// events and paint go to the tab shown (select).
struct Engine;

// A download's facts for the window (voyager.mlx's DownloadFacts): its
// bytes so far and expected (0: not known), bytes a second lately, its
// id, its state (0 running, 1 done, 2 failed, 3 paused, 4 cancelled),
// whether it can be resumed after a pause.
struct VoyagerDownload {
    uint64_t received;
    uint64_t expected;
    uint64_t rate;
    uint32_t id;
    int32_t state;
    int32_t resumable;
    int32_t reserved;
};

enum : int { DownloadPause, DownloadResume, DownloadCancel, DownloadClear };

struct VoyagerEngine {
    Engine* engine;
    // A tab the window opens, under the id it chose (windowTabs and above:
    // the window shows it before the engine has heard of it).
    void (*open)(Engine*, int tab, const char* url);
    void (*close)(Engine*, int tab);
    void (*select)(Engine*, int tab);
    int (*opened)(Engine*, int* foreground);
    // (NUMBER: the load's, which loadNumber answers once the tab's URL is
    // what this load made it.)
    int (*load)(Engine*, int tab, const char* url, int number);
    void (*resize)(Engine*, int width, int height);
    // WebCore's loop turned once, what is due done: 1 when the tab shown
    // has something to show that no compositor says by itself.
    int (*cycle)(Engine*);
    void (*pointer)(Engine*, int kind, int x, int y, int button, unsigned modifiers);
    void (*key)(Engine*, int down, unsigned code, const char* text, unsigned modifiers);
    char* (*selectedText)(Engine*);
    void (*insertText)(Engine*, const char* text);
    char* (*title)(Engine*, int tab);
    char* (*url)(Engine*, int tab);
    void (*release)(char*);
    void (*reload)(Engine*, int tab);
    void (*stop)(Engine*, int tab);
    int (*loading)(Engine*, int tab);
    // The desktop's scheme (bit 0: dark) and whether sites are painted
    // dark (bit 1), which voyager_site_dark says of each: again when what
    // it says changed. A tab's darkness: 0 nothing to darken, 1 darkened,
    // 2 left as it is for its site's sake, 3 painted in forced dark with
    // nothing in it changed.
    void (*setDark)(Engine*, int dark);
    int (*forcedDark)(Engine*, int tab);
    // A page's file chooser waiting (<input type=file>): what it accepts
    // (its MIME types and extensions, comma-separated; "" for anything),
    // MULTIPLE set when it takes several files; null when none waits.
    // choose answers it: PATHS one a line, or null to cancel.
    char* (*chooser)(Engine*, int* multiple);
    void (*choose)(Engine*, const char* paths);
    // Where downloads are saved (Voyager's XDG_DOWNLOAD_DIR), and the
    // downloads (in the order they started): how many, and each one's
    // name (released) and facts (VoyagerDownload).
    void (*setDownloads)(Engine*, const char* directory);
    int (*downloadCount)(Engine*);
    char* (*download)(Engine*, int index, VoyagerDownload*);
    // A download's path (the file's once done, its partial file's while
    // it runs; released) and MIME type (released), by index.
    char* (*downloadPath)(Engine*, int index);
    char* (*downloadType)(Engine*, int index);
    // A download paused (DOWNLOAD_PAUSE), resumed, cancelled, by its id;
    // the finished ones cleared off the list (DOWNLOAD_CLEAR, no id).
    void (*downloadAction)(Engine*, unsigned id, int action);
    // The tab the desktop's media controls asked to show (MPRIS Raise:
    // the one whose page plays), 0 for none.
    int (*raised)(Engine*);
    // Where the pages are (FACTS, eight numbers in the window's pixels):
    // the window's width and height, the page's left and top in it, the
    // screen's width and height and the part of it the desktop leaves to
    // windows (0 by 0 each: not known). Again when one of them changed.
    void (*place)(Engine*, const int* facts);
    // The window has its first size (resize, place): the page Voyager was
    // started with is loaded now, not before (a page asks for the window's
    // width in its first script).
    void (*begin)(Engine*);
    // The number of the load (load's NUMBER) that made the tab's URL what
    // it is now; 0 when the page went there itself.
    int (*loadNumber)(Engine*, int tab);
    // The link to the window (link.mlx's, by its address, for
    // libvoyager.so's exports): the engine's two threads beside WebCore
    // are started, which wait there. frames gives the window the
    // compositors' frames, input takes its wheel. detach: both have ended.
    void (*attach)(Engine*, uintptr_t link);
    void (*detach)(Engine*);
    // Whether the tab's page is to have the whole window now (an element of
    // it was asked to be shown so, element.requestFullscreen): 1, else 0.
    int (*fullscreen)(Engine*, int tab);
    // The window has the tab's page so (ON), or has it beside its toolbar
    // again: what the page waits for. ON 0 while the page still is so: the
    // user left it (Escape, another tab).
    void (*setFullscreen)(Engine*, int tab, int on);
    // voyager.conf's text came (voyager_site_dark and the blocker's
    // questions are answered from it).
    void (*settingsCame)(Engine*);
    // What was blocked on the tab's page, ads and trackers (filter.h): -1
    // where nothing ever is, else twice the number of its loads, one more
    // when its site is not left alone.
    int (*blocking)(Engine*, int tab);
    int (*tracking)(Engine*, int tab);
};

// The messages of the window's thread as libvoyager.so's exports hand
// them over (link.mlx's Want, Landed and Input, field for field).
struct VoyagerWant {
    uint64_t serial;
    uintptr_t pixels;
    int32_t width;
    int32_t height;
    int32_t stride;
    int32_t tab;
    uint32_t intact;
    uint32_t dark;
};

constexpr unsigned mostRects = 12;

struct VoyagerLanded {
    uint64_t serial;
    uint32_t state;
    uint32_t whole;
    uint32_t count;
    int32_t rects[mostRects * 4];
};

enum : uint32_t { InputWheel = 1, InputEndScript = 2, InputLeave = 3 };

struct VoyagerInput {
    uint32_t kind;
    int32_t tab;
    int32_t x;
    int32_t y;
    int32_t dx;
    int32_t dy;
    int32_t screenX;
    int32_t screenY;
    uint32_t modifiers;
    uint32_t presses;
};

// libvoyager.so's (library.mlx), each for the thread named: the
// compositors' (a frame is ready), any (the main thread's loop has work),
// frames (the next frame wanted, 0: none any more; it is there), input
// (the next step, 0: none any more), any (how many of them the window has
// sent), main (the two channels closed).
extern "C" void voyager_frame_ready(uintptr_t link);
extern "C" void voyager_wake_engine(uintptr_t link);
extern "C" uint32_t voyager_frame_next(uintptr_t link, VoyagerWant*);
extern "C" void voyager_frame_done(uintptr_t link, const VoyagerLanded*);
extern "C" uint32_t voyager_input_next(uintptr_t link, VoyagerInput*);
extern "C" uint64_t voyager_inputs_sent(uintptr_t link);
extern "C" void voyager_link_close(uintptr_t link);

// The ids of the tabs the window opens begin here (voyager.mlx's
// WINDOW_TABS); the engine's own count from 1.
constexpr int windowTabs = 1 << 20;

// The modifiers as voyager.mlx gives them.
constexpr unsigned modifierShift = 1;
constexpr unsigned modifierControl = 2;
constexpr unsigned modifierAlt = 4;
constexpr unsigned modifierMeta = 8;

// The pointer's events as voyager.mlx gives them.
constexpr int pointerMotion = 0;
constexpr int pointerPress = 1;
constexpr int pointerRelease = 2;

struct Tab;
Tab* openTab(Engine&, bool foreground, LocalFrame* opener = nullptr);
void keepDark(Engine&, Tab&);
uint32_t groundOf(const Engine&);

// The chrome client of a tab (the port's MlxChromeClient: the window, the
// screen and the pointer as a desktop browser's, enginePlace): its layers
// are its compositor's (the tab's
// MlxLayerTreeHost: the layer factory, the root layer, the rendering
// update on the frame clock, asynchronous scrolling); a new window
// (window.open, a `target=_blank` link: MlxFrameLoaderClient's
// dispatchCreatePage) is a new tab, shown.
class VoyagerChromeClient final : public MlxChromeClient {
public:
    VoyagerChromeClient(Engine& engine, Tab& tab, bool& dirty, RefPtr<Page>& page, std::unique_ptr<MlxLayerTreeHost>& host)
        : m_engine(engine)
        , m_tab(tab)
        , m_dirty(dirty)
        , m_page(page)
        , m_host(host)
    {
    }

private:
    // (--no-compositing: the view painted whole, again where it changed.)
    void invalidateContentsAndRootView(const IntRect&) final { m_dirty = true; }
    RefPtr<Page> createWindow(LocalFrame&, const String&, const WindowFeatures&, const NavigationAction&) final;
    std::pair<URL, DidFilterLinkDecoration> applyLinkDecorationFilteringWithResult(const URL&, LinkDecorationFilteringTrigger) const final;
    void runOpenPanel(LocalFrame&, FileChooser&) final;

    GraphicsLayerFactory* graphicsLayerFactory() const final { return m_host ? m_host->graphicsLayerFactory() : nullptr; }
    DisplayRefreshMonitorFactory* displayRefreshMonitorFactory() const final { return m_host ? m_host->displayRefreshMonitorFactory() : nullptr; }
    void attachRootGraphicsLayer(LocalFrame&, GraphicsLayer* layer) final
    {
        if (m_host)
            m_host->attachRootGraphicsLayer(layer);
    }
    void attachViewOverlayGraphicsLayer(GraphicsLayer* layer) final
    {
        if (m_host)
            m_host->attachViewOverlayGraphicsLayer(layer);
    }
    // An element shown over the whole window: the window is told (the
    // engine's fullscreen) and answers once it is so (engineSetFullscreen).
    bool supportsFullScreenForElement(const Element&, bool) final { return true; }
    void enterFullScreenForElement(Element&, HTMLMediaElementEnums::VideoFullscreenMode, CompletionHandler<void(ExceptionOr<void>)>&&, CompletionHandler<bool(bool)>&&) final;
    void exitFullScreenForElement(Element*, CompletionHandler<void()>&&) final;
    // A <video>'s own way there (webkitEnterFullscreen, the button of
    // WebKit's media controls): the same.
    bool supportsVideoFullscreen(HTMLMediaElementEnums::VideoFullscreenMode mode) final { return mode == HTMLMediaElementEnums::VideoFullscreenModeStandard; }
    bool canEnterVideoFullscreen(HTMLVideoElement&, HTMLMediaElementEnums::VideoFullscreenMode mode) const final { return mode == HTMLMediaElementEnums::VideoFullscreenModeStandard; }
    void enterVideoFullscreenForVideoElement(HTMLVideoElement&, HTMLMediaElementEnums::VideoFullscreenMode, bool) final;
    void exitVideoFullscreenForVideoElement(HTMLVideoElement&, CompletionHandler<void(bool)>&&) final;
    void setNeedsOneShotDrawingSynchronization() final { }
    // A page behind has none (as WebKit's suspended LayerTreeHost): WebCore
    // calls this for a hidden page at once, in the middle of the layout or
    // the update that wants another, not on the frame clock. engineSelect
    // asks for one when it is shown.
    void triggerRenderingUpdate() final
    {
        if (!m_host || !m_page || !m_page->isVisible())
            return;
        // (Each update paints as its page is to be painted: one committed
        // since the last is known before its first pixel.)
        keepDark(m_engine, m_tab);
        m_host->triggerRenderingUpdate();
    }
    void ensureScrollbarsController(Page& page, ScrollableArea& area, bool update) const final
    {
        if (m_host)
            MlxLayerTreeHost::ensureScrollbarsController(page, area);
        else
            ChromeClient::ensureScrollbarsController(page, area, update);
    }
    RefPtr<ScrollingCoordinator> createScrollingCoordinator(Page& page) const final { return MlxLayerTreeHost::createScrollingCoordinator(page); }

    Engine& m_engine;
    Tab& m_tab;
    bool& m_dirty;
    RefPtr<Page>& m_page;
    std::unique_ptr<MlxLayerTreeHost>& m_host;
};

// A key that types nothing: its DOM key, its key identifier (the older
// name WebCore's EventHandler goes by for a key's default action: "Down"
// scrolls a line, "U+0009" moves the focus, "PageDown" a page; WPE's
// names), its Windows key code (WebCore's key codes are Windows'), the
// editing command it is in an editable element (none: the page's), and the
// command it is where nothing is edited, if that is another one (WebCore's
// own default action for Home and End is some ports' only).
struct EditingKey {
    unsigned code;
    ASCIILiteral key;
    ASCIILiteral keyIdentifier;
    int windowsKeyCode;
    ASCIILiteral command;
    ASCIILiteral pageCommand { ""_s };
};

constexpr EditingKey editingKeys[] = {
    { 14, "Backspace"_s, "U+0008"_s, 0x08, "DeleteBackward"_s },
    { 15, "Tab"_s, "U+0009"_s, 0x09, ""_s },
    { 28, "Enter"_s, "Enter"_s, 0x0D, "InsertNewline"_s },
    { 1, "Escape"_s, "U+001B"_s, 0x1B, ""_s },
    { 111, "Delete"_s, "U+007F"_s, 0x2E, "DeleteForward"_s },
    { 105, "ArrowLeft"_s, "Left"_s, 0x25, "MoveLeft"_s },
    { 103, "ArrowUp"_s, "Up"_s, 0x26, "MoveUp"_s },
    { 106, "ArrowRight"_s, "Right"_s, 0x27, "MoveRight"_s },
    { 108, "ArrowDown"_s, "Down"_s, 0x28, "MoveDown"_s },
    { 102, "Home"_s, "Home"_s, 0x24, "MoveToBeginningOfLine"_s, "ScrollToBeginningOfDocument"_s },
    { 107, "End"_s, "End"_s, 0x23, "MoveToEndOfLine"_s, "ScrollToEndOfDocument"_s },
    { 104, "PageUp"_s, "PageUp"_s, 0x21, "ScrollPageBackward"_s },
    { 109, "PageDown"_s, "PageDown"_s, 0x22, "ScrollPageForward"_s },
};

// The editor client: editing allowed (WebCore's empty one refuses every
// selection and insertion), and the keys' default actions in an editable
// element, as WPE's WebEditorClient has them: a key down runs its editing
// command, a key press types its text. No undo, no spell checking yet.
class VoyagerEditorClient final : public EditorClient {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(VoyagerEditorClient);
    WTF_OVERRIDE_DELETE_FOR_CHECKED_PTR(VoyagerEditorClient);
private:
    bool shouldDeleteRange(const std::optional<SimpleRange>&) final { return true; }
    bool smartInsertDeleteEnabled() final { return false; }
    bool isSelectTrailingWhitespaceEnabled() const final { return false; }
    bool isContinuousSpellCheckingEnabled() final { return false; }
    void toggleContinuousSpellChecking() final { }
    bool isGrammarCheckingEnabled() final { return false; }
    void toggleGrammarChecking() final { }
    int spellCheckerDocumentTag() final { return -1; }

    bool shouldBeginEditing(const SimpleRange&) final { return true; }
    bool shouldEndEditing(const SimpleRange&) final { return true; }
    bool shouldInsertNode(Node&, const std::optional<SimpleRange>&, EditorInsertAction) final { return true; }
    bool shouldInsertText(const String&, const std::optional<SimpleRange>&, EditorInsertAction) final { return true; }
    bool shouldChangeSelectedRange(const std::optional<SimpleRange>&, const std::optional<SimpleRange>&, Affinity, bool) final { return true; }

    bool shouldApplyStyle(const StyleProperties&, const std::optional<SimpleRange>&) final { return true; }
    void didApplyStyle() final { }
    bool shouldMoveRangeAfterDelete(const SimpleRange&, const SimpleRange&) final { return true; }

    void didBeginEditing() final { }
    void respondToChangedContents() final { }
    void respondToChangedSelection(LocalFrame*) final { }
    void updateEditorStateAfterLayoutIfEditabilityChanged() final { }
    void discardedComposition(const Document&) final { }
    void canceledComposition() final { }
    void didUpdateComposition() final { }
    void didEndEditing() final { }
    void didEndUserTriggeredSelectionChanges() final { }
    void willWriteSelectionToPasteboard(const std::optional<SimpleRange>&) final { }
    void didWriteSelectionToPasteboard() final { }
    void getClientPasteboardData(const std::optional<SimpleRange>&, Vector<std::pair<String, RefPtr<SharedBuffer>>>&) final { }
    void requestCandidatesForSelection(const VisibleSelection&) final { }
    void handleAcceptedCandidateWithSoftSpaces(TextCheckingResult) final { }

    void registerUndoStep(UndoStep&) final { }
    void registerRedoStep(UndoStep&) final { }
    void clearUndoRedoOperations() final { }

    DOMPasteAccessResponse requestDOMPasteAccess(DOMPasteAccessCategory, FrameIdentifier, const String&) final { return DOMPasteAccessResponse::DeniedForGesture; }

    bool canCopyCut(LocalFrame*, bool defaultValue) const final { return defaultValue; }
    bool canPaste(LocalFrame*, bool defaultValue) const final { return defaultValue; }
    bool canUndo() const final { return false; }
    bool canRedo() const final { return false; }
    void undo() final { }
    void redo() final { }

    void handleKeyboardEvent(KeyboardEvent& event) final
    {
        auto* platformEvent = event.underlyingPlatformEvent();
        RefPtr node = dynamicDowncast<Node>(event.target());
        RefPtr frame = node ? node->document().frame() : nullptr;
        if (!platformEvent || !frame)
            return;
        auto& editor = frame->editor();
        if (event.type() == eventNames().keydownEvent) {
            for (auto& key : editingKeys) {
                if (key.windowsKeyCode == platformEvent->windowsVirtualKeyCode() && !key.command.isEmpty() && String(key.key) == platformEvent->key()) {
                    if (editor.command(String(key.command)).execute(&event))
                        event.setDefaultHandled();
                    return;
                }
            }
            return;
        }
        if (event.type() != eventNames().keypressEvent || platformEvent->controlKey() || platformEvent->altKey() || platformEvent->metaKey())
            return;
        // (A key's control character, a Backspace's or an Enter's, is its
        // key down's command, not text.)
        auto text = platformEvent->text();
        if (text.isEmpty() || text[0] < 0x20 || text[0] == 0x7F)
            return;
        if (editor.insertText(text, &event))
            event.setDefaultHandled();
    }
    void handleInputMethodKeydown(KeyboardEvent&) final { }

    void textFieldDidBeginEditing(Element&) final { }
    void textFieldDidEndEditing(Element&) final { }
    void textDidChangeInTextField(Element&) final { }
    bool doTextFieldCommandFromEvent(Element&, KeyboardEvent*) final { return false; }
    void textWillBeDeletedInTextField(Element&) final { }
    void textDidChangeInTextArea(Element&) final { }
    void overflowScrollPositionChanged() final { }
    void subFrameScrollPositionChanged() final { }

    bool performTwoStepDrop(DocumentFragment&, const SimpleRange&, bool) final { return false; }

#if USE(AUTOMATIC_TEXT_REPLACEMENT)
    void showSubstitutionsPanel(bool) final { }
    bool substitutionsPanelIsShowing() final { return false; }
    void toggleSmartInsertDelete() final { }
    bool isAutomaticQuoteSubstitutionEnabled() final { return false; }
    void toggleAutomaticQuoteSubstitution() final { }
    bool isAutomaticLinkDetectionEnabled() final { return false; }
    void toggleAutomaticLinkDetection() final { }
    bool isAutomaticDashSubstitutionEnabled() final { return false; }
    void toggleAutomaticDashSubstitution() final { }
    bool isAutomaticTextReplacementEnabled() final { return false; }
    void toggleAutomaticTextReplacement() final { }
    bool isAutomaticSpellingCorrectionEnabled() final { return false; }
    void toggleAutomaticSpellingCorrection() final { }
    bool isSmartListsEnabled() final { return false; }
    void toggleSmartLists() { }
#endif

    TextCheckerClient* textChecker() final { return &m_textCheckerClient; }

    void updateSpellingUIWithGrammarString(const String&, const GrammarDetail&) final { }
    void updateSpellingUIWithMisspelledWord(const String&) final { }
    void showSpellingUI(bool) final { }
    bool spellingUIIsShowing() final { return false; }

    void setInputMethodState(Element*) final { }

    class NoTextChecker final : public TextCheckerClient {
        bool shouldEraseMarkersAfterChangeSelection(TextCheckingType) const final { return true; }
        void ignoreWordInSpellDocument(const String&) final { }
        void learnWord(const String&) final { }
        void checkSpellingOfString(StringView, int*, int*) final { }
        void checkGrammarOfString(StringView, Vector<GrammarDetail>&, int*, int*) final { }
#if USE(UNIFIED_TEXT_CHECKING)
        Vector<TextCheckingResult> checkTextOfParagraph(StringView, OptionSet<TextCheckingType>, const VisibleSelection&) final { return { }; }
#endif
        void getGuessesForWord(const String&, const String&, const VisibleSelection&, Vector<String>&) final { }
        void requestCheckingOfString(TextCheckingRequest& request, const VisibleSelection&) final { request.didCancel(); }
        void requestExtendedCheckingOfString(TextCheckingRequest& request, const VisibleSelection&) final { request.didCancel(); }
    };

    NoTextChecker m_textCheckerClient;
};

// A tab's compositor for the threads beside the main one (frames, input):
// they go in while it is there and say when they have left; the main
// thread shuts it before it lets the compositor go, and waits until nobody
// is inside. Nobody inside waits for the main thread (MlxLayerTreeHost's
// takeFrameFromAnyThread and wheelFromAnyThread do not), and the main
// thread holds no lock of the compositor's while it shuts.
class Door : public ThreadSafeRefCounted<Door> {
public:
    static Ref<Door> create(MlxLayerTreeHost* host) { return adoptRef(*new Door(host)); }

    MlxLayerTreeHost* enter()
    {
        Locker locker { m_lock };
        if (!m_host)
            return nullptr;
        ++m_inside;
        return m_host;
    }

    void leave()
    {
        Locker locker { m_lock };
        if (!--m_inside)
            m_empty.notifyAll();
    }

    void shut()
    {
        Locker locker { m_lock };
        m_host = nullptr;
        while (m_inside)
            m_empty.wait(m_lock);
    }

private:
    explicit Door(MlxLayerTreeHost* host)
        : m_host(host)
    {
    }

    Lock m_lock;
    Condition m_empty;
    MlxLayerTreeHost* m_host WTF_GUARDED_BY_LOCK(m_lock);
    unsigned m_inside WTF_GUARDED_BY_LOCK(m_lock) { 0 };
};

// A tab: its page, the clicks counted on it, and whether it is to be
// painted again.
struct Tab {
    int id { 0 };
    RefPtr<Page> page;
    RefPtr<LocalFrame> frame;
    MlxFrameLoaderClient* client { nullptr };
    // Its chrome client (the page's own; told the window's place).
    MlxChromeClient* chrome { nullptr };
    // Its compositor (made after the page, let go after it), and the way
    // to it for the engine's other threads.
    std::unique_ptr<MlxLayerTreeHost> host;
    RefPtr<Door> door;
    // The load the window last asked for (its number), and the one that
    // made the URL what it is.
    Vector<std::pair<String, int>> askedLoads;
    int landedLoad { 0 };
    String landedURL;
    // The page whose link it was opened by (MlxFrameLoaderClient's new
    // window, a middle click).
    URL openedFrom;
    bool dirty { true };
    int clickCount { 0 };
    MonotonicTime lastPress;
    IntPoint lastPressPosition;
    MouseButton pressedButton { MouseButton::None };
    MonotonicTime lastUpdate;
    // mayDarken's last answers, for which document, by which of
    // voyager.conf's rules (Engine::darkRules) and when (the page's own
    // word is looked for again at most every 250 ms).
    std::optional<ScriptExecutionContextIdentifier> darkDocument;
    unsigned darkRules { 0 };
    MonotonicTime darkCheckedAt;
    bool darkSite { false };
    bool darkDesign { false };
    // An element of the page has the whole window, or is to have it; what
    // waits for the window to be so (the page's promise, the element) and
    // for it to be as before again.
    bool fullscreen { false };
    RefPtr<Element> enteringElement;
    CompletionHandler<void(ExceptionOr<void>)> willEnter;
    CompletionHandler<bool(bool)> didEnter;
    Vector<CompletionHandler<void()>> didExit;
    MonotonicTime fullscreenAskedAt;
    // What the ad blocker knows of its page.
    FilteredPage filtered;
    // A link pressed with the middle button or Ctrl: opened in a tab
    // behind on the release (the page sees neither).
    URL heldLink;
    MouseButton heldLinkButton { MouseButton::None };
};

// The window's counts of presses go round after four billion.
static bool isBefore(uint32_t a, uint32_t b) { return static_cast<int32_t>(a - b) < 0; }

// The last of the PRESSES the window had sent, and those before it that are
// not taken yet, were made with TAB's page, and the boxes in it, scrolled to
// PLACES; they are scrolled further since.
struct ScrolledPast {
    uint32_t presses { 0 };
    int tab { 0 };
    Vector<MlxLayerTreeHost::ScrolledTo> places;
};

struct Engine {
    HashMap<int, std::unique_ptr<Tab>> tabs;
    // The tab shown (null: none yet, or it was closed).
    Tab* shown { nullptr };
    int nextId { 1 };
    // The tabs the engine opened itself, for the window: id, and whether
    // shown at once.
    Vector<std::pair<int, bool>> opened;
    // The tabs the media controls asked to show, for the window.
    Vector<int> raised;
    IntSize size;
    // The window and the page's part of it (enginePlace; empty before the
    // window said them), and the page Voyager was started with, loaded
    // when the window has its first size (engineBegin).
    FloatRect window;
    FloatRect pageInWindow;
    CString firstTarget;
    int firstTab { 0 };
    bool dark { false };
    // Forced dark allowed: a page painted dark on a dark desktop, where
    // voyager.conf has its site so; how often its rules came.
    bool forceDark { false };
    unsigned darkRules { 0 };
    // VOYAGER_TRACE in the environment: each event on standard error.
    bool trace { false };
    // Composited (each tab's MlxLayerTreeHost); --no-compositing: each
    // frame the view painted whole on the main thread, as before M8 (for
    // comparison, profiles).
    bool compositing { true };
    // A page's file chooser waiting for the window's (chooser, choose).
    RefPtr<FileChooser> chooser;
    // The link to the window's thread (attach; 0 before), and the two
    // threads of the engine's that serve it.
    std::atomic<uintptr_t> link { 0 };
    RefPtr<Thread> framesThread;
    // The threads are to end (engineDetach); the frames thread has.
    std::atomic<bool> leaving { false };
    BinarySemaphore framesEnded;
    RefPtr<Thread> inputThread;
    // The main thread's loop was told that it has work (RunLoop's wake-up),
    // and has not turned since: one call of the window's library for many.
    std::atomic<bool> wakeAsked { false };
    // The tabs' doors, for those threads.
    Lock doorsLock;
    HashMap<int, RefPtr<Door>> doors WTF_GUARDED_BY_LOCK(doorsLock);
    // The window's wheel steps that only the main thread can take (a tab
    // without a compositor, or one it has not made yet), in their order: the
    // input thread puts them here, takeWheels takes them. inputsTaken: what
    // the input thread is done with, of all that the window sent it (a press
    // of the pointer waits for the steps before it: settleWheels).
    // pressesTaken: the presses and releases the main thread has come to;
    // scrolledPast: those it had not come to when a later step scrolled
    // (scrollPastPresses).
    Lock wheelsLock;
    Condition wheelsSettled;
    Vector<VoyagerInput> wheels;
    uint64_t inputsTaken { 0 };
    uint32_t pressesTaken { 0 };
    Vector<ScrolledPast> scrolledPast;
    // VOYAGER_TRACE: the shown tab's compositor's counts last written.
    unsigned tracedPaints { 0 };
    unsigned tracedFrames { 0 };
    bool tracedCompositing { false };
    MonotonicTime lastTrace;
};

// The window is to look: a frame is ready, or something to show.
void signalWindow(Engine& engine)
{
    if (auto link = engine.link.load())
        voyager_frame_ready(link);
}

RefPtr<Door> doorOf(Engine& engine, int id)
{
    Locker locker { engine.doorsLock };
    return engine.doors.get(id);
}

Tab* tabOf(Engine* engine, int id)
{
    if (id <= 0)
        return nullptr;
    auto found = engine->tabs.find(id);
    return found == engine->tabs.end() ? nullptr : found->value.get();
}

OptionSet<PlatformEvent::Modifier> modifiersOf(unsigned modifiers)
{
    OptionSet<PlatformEvent::Modifier> result;
    if (modifiers & modifierShift)
        result.add(PlatformEvent::Modifier::ShiftKey);
    if (modifiers & modifierControl)
        result.add(PlatformEvent::Modifier::ControlKey);
    if (modifiers & modifierAlt)
        result.add(PlatformEvent::Modifier::AltKey);
    if (modifiers & modifierMeta)
        result.add(PlatformEvent::Modifier::MetaKey);
    return result;
}

char* copied(const String& string)
{
    auto utf8 = string.utf8();
    char* result = static_cast<char*>(malloc(utf8.length() + 1));
    if (!result)
        return nullptr;
    memcpy(result, utf8.data(), utf8.length());
    result[utf8.length()] = 0;
    return result;
}

URL urlOf(const char* target)
{
    String argument = String::fromUTF8(target);
    // about: pages but WebCore's own (blank, srcdoc) are Voyager's: about:about
    // is voyager://about, about:version voyager://version (as Chrome's
    // about:version is chrome://version).
    if (argument.startsWithIgnoringASCIICase("about:"_s)) {
        String name = argument.substring(6);
        if (!equalLettersIgnoringASCIICase(name, "blank"_s) && !equalLettersIgnoringASCIICase(name, "srcdoc"_s))
            return URL { makeString("voyager://"_s, name) };
        return URL { argument };
    }
    if (argument.startsWith("file:"_s) || argument.startsWith("data:"_s) || argument.startsWith("http:"_s) || argument.startsWith("https:"_s))
        return URL { argument };
    URL schemeURL { argument };
    if (schemeURL.isValid() && MlxSchemeHandler::handles(schemeURL))
        return schemeURL;
    String path = argument;
    char directory[4096];
    if (!argument.startsWith('/') && getcwd(directory, sizeof(directory)))
        path = FileSystem::pathByAppendingComponent(String::fromUTF8(directory), argument);
    return URL::fileURLWithFileSystemPath(path);
}

// A new tab (its page made, its main frame showing nothing yet), noted for
// the window as opened when the engine opened it itself (FOREGROUND: to be
// shown at once).
Tab* makeTab(Engine& engine, LocalFrame* opener, int id = 0)
{
    auto owned = std::make_unique<Tab>();
    Tab* tab = owned.get();
    tab->id = id ? id : engine.nextId++;
    auto configuration = pageConfigurationWithEmptyClients(std::nullopt, PAL::SessionID::defaultSessionID());
    auto chrome = makeUniqueRef<VoyagerChromeClient>(engine, *tab, tab->dirty, tab->page, tab->host);
    // (The window's place from its first script on: outerWidth.)
    chrome->setWindow(engine.window, engine.pageInWindow);
    tab->chrome = chrome.ptr();
    configuration.chromeClient = WTF::move(chrome);
    configuration.editorClient = makeUniqueRef<VoyagerEditorClient>();
    // The profile's: the cookie jar, web sockets, web storage, IndexedDB.
    MlxProfile::configure(configuration);
    // (A window.open's tab: its opener the frame that opened it.)
    configuration.mainFrameOpener = opener;
    IntSize size = engine.size;
    configuration.mainFrameCreationParameters = PageConfiguration::LocalMainFrameCreationParameters {
        CompletionHandler<UniqueRef<LocalFrameLoaderClient>(LocalFrame&, FrameLoader&)> { [tab, size](auto&, auto& frameLoader) {
            auto client = makeUniqueRefWithoutRefCountedCheck<MlxFrameLoaderClient>(frameLoader, size);
            tab->client = client.ptr();
            return client;
        } },
        SandboxFlags { },
        ReferrerPolicy::EmptyString
    };
    tab->page = Page::create(WTF::move(configuration));
    MediaSessionMlx::singleton().addPage(*tab->page);
    auto& settings = tab->page->settings();
    settings.setScriptEnabled(true);
    if (engine.compositing) {
        tab->host = makeUnique<MlxLayerTreeHost>(*tab->page, MlxLayerTreeHost::Mode::Threaded);
        // (Its ground before its first frame: a frame composed before the
        // page's first update, for the tab shown or its size, was white
        // on a dark desktop, once in a few runs of a loaded machine.)
        tab->host->setGround(groundOf(engine));
        tab->host->setCountsTextures(engine.trace);
        // (With VOYAGER_TRACE, where the first tab composes and why: the
        // Vulkan device and whether it is a CPU's.)
        if (engine.trace && !engine.tracedCompositing) {
            engine.tracedCompositing = true;
            fprintf(stderr, "voyager: compositing on the %s (%s)\n", tab->host->composesOnGPU() ? "GPU" : tab->host->mayComposeOnCard() ? "card without graphics, if it opens, else the CPU" : "CPU", tab->host->compositingReason().utf8().data());
        }
        tab->host->setSize(size);
        tab->host->setFrameReadyCallback([&engine] { signalWindow(engine); });
        MlxLayerTreeHost::configure(settings);
    } else
        settings.setAcceleratedCompositingEnabled(false);
    MlxChromeClient::configure(settings);
    settings.setLoadsImagesAutomatically(true);
    settings.setAllowFileAccessFromFileURLs(true);
    settings.setUsesBackForwardCache(false);
    settings.setLocalStorageEnabled(true);
    settings.setSessionStorageEnabled(true);
    settings.setDownloadAttributeEnabled(true);
    // navigator.mediaCapabilities, which video sites ask what plays
    // (MediaPlayerPrivateMlx answers): off in WebCore, on in WebKit.
    settings.setMediaCapabilitiesEnabled(true);
    // With VOYAGER_TRACE, the page's console on standard error as WebKit
    // writes it to the system's console, a line a message: "URL:LINE:COLUMN:
    // CONSOLE [SOURCE] LEVEL TEXT" (any frame's: its scripts' console.log,
    // .warn and .error with every argument, an exception no script caught
    // and a promise rejected with no handler as "CONSOLE JS ERROR", what
    // the loader, CSP and the network warn of): what WebKit's inspector
    // would show, for a page that fails where no one can look (brixOS in
    // QEMU, tools/brix_voyager_shots.sh's serial line). (EmptyChromeClient's
    // addMessageToConsole has the first argument of a console call only.)
    settings.setLogsPageMessagesToSystemConsoleEnabled(engine.trace);
    // The generic families' fonts, as Fontconfig's aliases (what the
    // port's FontCache gives the generic families anyway, so pages look
    // the same). WebCore's defaults are empty (WebKit's UI process sets
    // them): `font-family: -webkit-body` (YouTube's search box) was then a
    // null family, which a Backspace's typing style handed the CSS value
    // pool as a key, Voyager dying.
    settings.setStandardFontFamily("serif"_s);
    settings.setSerifFontFamily("serif"_s);
    settings.setSansSerifFontFamily("sans-serif"_s);
    settings.setFixedFontFamily("monospace"_s);
    settings.setCursiveFontFamily("cursive"_s);
    settings.setFantasyFontFamily("fantasy"_s);
    settings.setPictographFontFamily("serif"_s);
    tab->frame = tab->page->localMainFrame();
    if (!tab->frame || !tab->client)
        return nullptr;
    tab->frame->init();
    tab->page->setUseColorAppearance(engine.dark, false);
    // With VOYAGER_TRACE, each page's end ("voyager: tab N loaded: URL
    // TITLE", or "voyager: tab N failed: URL (DOMAIN CODE: WHY)"), what a run that waits for
    // a page reads (a QEMU run of brixOS's), and an internal page's text
    // once it has loaded ("voyager: tab N text LINE", each line): what
    // tools/check_voyager.sh reads of voyager://version.
    if (engine.trace) {
        tab->client->setLoadFinishedCallback([tab](bool succeeded) {
            RefPtr document = tab->frame->document();
            if (document && succeeded)
                fprintf(stderr, "voyager: tab %d loaded: %s %s\n", tab->id, document->url().string().utf8().data(), document->title().utf8().data());
            else if (!succeeded) {
                // A load that failed before it was committed (no answer, a
                // TLS handshake refused) is its provisional loader's: the
                // document is still the one before it (about:blank at
                // first), the address asked for the loader's.
                RefPtr provisional = tab->frame->loader().provisionalDocumentLoader();
                URL failed = provisional ? provisional->url() : document ? document->url() : URL();
                // Then why, as the network layer said it: its domain, its
                // code, its words ("org.mlx.network 3: The secure
                // connection failed: certificate: unknown authority (GTS
                // Root R1)").
                const ResourceError& error = tab->client->lastError();
                if (error.isNull())
                    fprintf(stderr, "voyager: tab %d failed: %s\n", tab->id, failed.string().utf8().data());
                else
                    fprintf(stderr, "voyager: tab %d failed: %s (%s %d: %s)\n", tab->id, failed.string().utf8().data(), error.domain().utf8().data(), error.errorCode(), error.localizedDescription().utf8().data());
            }
            RefPtr body = document ? document->bodyOrFrameset() : nullptr;
            if (!body || !document->url().protocolIs("voyager"_s))
                return;
            for (auto line : StringView(body->innerText()).split('\n')) {
                if (!line.isEmpty())
                    fprintf(stderr, "voyager: tab %d text %s\n", tab->id, line.utf8().data());
            }
        });
    }
    // Behind the others until it is shown (engineSelect).
    tab->page->setIsVisible(false);
    if (tab->host)
        tab->host->setVisible(false);
    tab->door = Door::create(tab->host.get());
    {
        Locker locker { engine.doorsLock };
        engine.doors.set(tab->id, tab->door);
    }
    engine.tabs.add(tab->id, WTF::move(owned));
    if (engine.trace)
        fprintf(stderr, "voyager: engine made tab %d\n", tab->id);
    return tab;
}

Tab* openTab(Engine& engine, bool foreground, LocalFrame* opener)
{
    Tab* tab = makeTab(engine, opener);
    if (tab)
        engine.opened.append({ tab->id, foreground });
    return tab;
}

RefPtr<Page> VoyagerChromeClient::createWindow(LocalFrame& opener, const String&, const WindowFeatures&, const NavigationAction& action)
{
    // (A window for an ad is not opened: the page is told null.)
    if (RefPtr document = opener.document(); document && VoyagerFilter::singleton().blocks(*document, action.url(), MlxContentFilter::Popup))
        return nullptr;
    Tab* tab = openTab(m_engine, true, &opener);
    if (RefPtr openerPage = opener.page(); tab && openerPage) {
        MlxProfile::pageOpened(*openerPage, *tab->page);
        tab->openedFrom = openerPage->mainFrameURL();
    }
    if (m_engine.trace)
        fprintf(stderr, "voyager: new window for %s: tab %d\n", action.url().string().utf8().data(), tab ? tab->id : 0);
    return tab ? tab->page : nullptr;
}

// The address a page (or a frame) goes to, asked before anything is sent,
// and again for each address a server sends it on to: a link's, made plain
// (VoyagerFilter::plain). Who leads there is the page whose load was sent
// on, else the one that is shown, else the one that opened this tab.
std::pair<URL, DidFilterLinkDecoration> VoyagerChromeClient::applyLinkDecorationFilteringWithResult(const URL& url, LinkDecorationFilteringTrigger trigger) const
{
    RefPtr frame = m_tab.frame;
    if (trigger != LinkDecorationFilteringTrigger::Navigation || !frame)
        return { url, DidFilterLinkDecoration::No };
    URL from = m_tab.openedFrom;
    if (RefPtr document = frame->document(); document && document->url().protocolIsInHTTPFamily())
        from = document->url();
    if (RefPtr loader = frame->loader().provisionalDocumentLoader()) {
        if (loader->isRequestFromClientOrUserInput())
            from = { };
        else if (auto& requester = loader->triggeringAction().requester(); requester && requester->topOrigin->data().toURL().protocolIsInHTTPFamily())
            from = requester->topOrigin->data().toURL();
    }
    URL plain = VoyagerFilter::singleton().plain(url, from);
    bool isOther = plain != url;
    return { WTF::move(plain), isOther ? DidFilterLinkDecoration::Yes : DidFilterLinkDecoration::No };
}

// A page asks for files: the window shows its chooser (one at a time:
// a page asking again cancels the one before).
void VoyagerChromeClient::runOpenPanel(LocalFrame&, FileChooser& chooser)
{
    if (RefPtr waiting = std::exchange(m_engine.chooser, &chooser))
        waiting->cancelFileChoosing();
    if (m_engine.trace)
        fprintf(stderr, "voyager: file chooser (%s)\n", chooser.settings().allowsMultipleFiles ? "several files" : "one file");
}

// ---------------------------------------------------------------------
// An element over the whole window (element.requestFullscreen, a video's
// button). WebCore asks the chrome client; the pilot tells the window
// (engineFullscreen), which takes its toolbar and its sidebar away, has the
// compositor give it the screen and answers when it has its new size
// (engineSetFullscreen). Then the page is told: the element is laid out
// over the view, which has that size by then. The way back is the same.
// A window that does not answer (a compositor that gives no screen) is not
// waited for longer than fullscreenWithin.

constexpr Seconds fullscreenWithin = 1_s;

// The window is as the page asked (or is not waited for any more).
static void fullscreenSettled(Engine& engine, Tab& tab)
{
    if (auto willEnter = std::exchange(tab.willEnter, nullptr)) {
        RefPtr element = std::exchange(tab.enteringElement, nullptr);
        auto didEnter = std::exchange(tab.didEnter, nullptr);
        auto entered = element->document().fullscreen().willEnterFullscreen(*element, HTMLMediaElementEnums::VideoFullscreenModeStandard);
        bool refused = entered.hasException();
        if (engine.trace)
            fprintf(stderr, "voyager: tab %d: <%s> %s\n", tab.id, element->localName().string().utf8().data(), refused ? "is not shown over the window" : "is over the window");
        willEnter(WTF::move(entered));
        didEnter(!refused);
        if (refused)
            tab.fullscreen = false;
    }
    for (auto& didExit : std::exchange(tab.didExit, { }))
        didExit();
    tab.dirty = true;
}

void VoyagerChromeClient::enterFullScreenForElement(Element& element, HTMLMediaElementEnums::VideoFullscreenMode, CompletionHandler<void(ExceptionOr<void>)>&& willEnter, CompletionHandler<bool(bool)>&& didEnter)
{
    bool already = m_tab.fullscreen && m_tab.didExit.isEmpty() && !m_tab.willEnter;
    // (One that still waits is not shown any more.)
    if (auto before = std::exchange(m_tab.willEnter, nullptr)) {
        before(Exception { ExceptionCode::TypeError, "Another element was asked to be shown fullscreen."_s });
        std::exchange(m_tab.didEnter, nullptr)(false);
    }
    m_tab.enteringElement = &element;
    m_tab.willEnter = WTF::move(willEnter);
    m_tab.didEnter = WTF::move(didEnter);
    m_tab.fullscreen = true;
    m_tab.fullscreenAskedAt = MonotonicTime::now();
    if (already)
        fullscreenSettled(m_engine, m_tab);
}

void VoyagerChromeClient::exitFullScreenForElement(Element*, CompletionHandler<void()>&& didExit)
{
    bool already = !m_tab.fullscreen;
    m_tab.didExit.append(WTF::move(didExit));
    m_tab.fullscreen = false;
    m_tab.fullscreenAskedAt = MonotonicTime::now();
    if (already)
        fullscreenSettled(m_engine, m_tab);
}

// (WebCore has checked the user's gesture and taken it: HTMLMediaElement's
// enterFullscreen. The element's own way asks for it once more.)
void VoyagerChromeClient::enterVideoFullscreenForVideoElement(HTMLVideoElement& video, HTMLMediaElementEnums::VideoFullscreenMode, bool)
{
    Ref document = video.document();
    UserGestureIndicator gesture(IsProcessingUserGesture::Yes, document.ptr());
    document->fullscreen().requestFullscreen(video, DocumentFullscreen::ExemptIFrameAllowFullscreenRequirement, [weakVideo = WeakPtr { video }](ExceptionOr<void> result) {
        if (RefPtr video = weakVideo.get(); video && result.hasException())
            video->exitFullscreen();
    });
}

void VoyagerChromeClient::exitVideoFullscreenForVideoElement(HTMLVideoElement& video, CompletionHandler<void(bool)>&& completionHandler)
{
    video.didStopBeingFullscreenElement();
    completionHandler(true);
}

int engineFullscreen(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    if (!tab)
        return 0;
    bool waits = tab->willEnter || !tab->didExit.isEmpty();
    if (waits && MonotonicTime::now() - tab->fullscreenAskedAt > fullscreenWithin) {
        if (engine->trace)
            fprintf(stderr, "voyager: tab %d: the window did not answer\n", tab->id);
        fullscreenSettled(*engine, *tab);
        waits = false;
    }
    // (A page that was left while an element of it was so: its document is
    // gone, and asks for nothing any more.)
    if (tab->fullscreen && !waits) {
        RefPtr document = tab->frame->document();
        if (!document || !document->fullscreen().isFullscreen())
            tab->fullscreen = false;
    }
    return tab->fullscreen ? 1 : 0;
}

void engineSetFullscreen(Engine* engine, int id, int on)
{
    Tab* tab = tabOf(engine, id);
    if (!tab)
        return;
    if (!on && tab->fullscreen) {
        // The user left it. (An element that still waits never was so.)
        if (auto willEnter = std::exchange(tab->willEnter, nullptr)) {
            tab->enteringElement = nullptr;
            tab->fullscreen = false;
            willEnter(Exception { ExceptionCode::TypeError, "The user left fullscreen."_s });
            std::exchange(tab->didEnter, nullptr)(false);
            return;
        }
        tab->fullscreen = false;
        if (RefPtr document = tab->frame->document())
            document->fullscreen().fullyExitFullscreen();
        return;
    }
    fullscreenSettled(*engine, *tab);
}

void engineSettingsCame(Engine*) { VoyagerFilter::singleton().settingsCame(); }

int engineBlocking(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    return tab && tab->page ? VoyagerFilter::singleton().state(*tab->page, VoyagerFilter::Ads) : -1;
}

int engineTracking(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    return tab && tab->page ? VoyagerFilter::singleton().state(*tab->page, VoyagerFilter::Trackers) : -1;
}

int loadInto(Tab* tab, const char* target)
{
    URL url = urlOf(target);
    if (!tab || !url.isValid())
        return 0;
    // (The user goes there, no page: what the tab shows is not where from.)
    tab->openedFrom = { };
    ResourceRequest request { URL { url } };
    request.setIsSameSite(true);
    FrameLoadRequest load(*tab->frame, WTF::move(request));
    load.setIsRequestFromClientOrUserInput();
    tab->frame->loader().load(WTF::move(load));
    tab->dirty = true;
    return 1;
}

// The connection the first page is asked for on, begun while the window
// opens: the names looked up, TCP and TLS are done when the page's load
// begins (engineBegin), which waits for the window's size.
void connectAhead(const URL& url)
{
    if (!url.protocolIsInHTTPFamily())
        return;
    ResourceRequest request { URL { url } };
    request.setFirstPartyForCookies(url);
    MlxNetwork::preconnect(request);
}

// The list of the machine's fonts read on a thread of its own, while the
// compositor and the window come up: the first page's style asks for a
// font at once, and would read some sixty files for it on the main thread
// (the first time; later the directories' cache).
void readFontsAhead()
{
    mlxweb_fonts_environment();
    Thread::create("Fonts"_s, [] {
        mlxweb_fonts_load();
    })->detach();
}

// A tab of its own (TARGET loaded in it, none when empty): its id, 0
// when it could not be made.
void engineOpen(Engine* engine, int id, const char* target)
{
    if (id < windowTabs || tabOf(engine, id))
        return;
    Tab* tab = makeTab(*engine, nullptr, id);
    if (tab && target && *target)
        loadInto(tab, target);
}

void engineClose(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    if (!tab)
        return;
    if (engine->trace)
        fprintf(stderr, "voyager: engine closes tab %d\n", id);
    if (engine->shown == tab)
        engine->shown = nullptr;
    // (Nobody of the other threads in its compositor from here on.)
    {
        Locker locker { engine->doorsLock };
        engine->doors.remove(id);
    }
    tab->door->shut();
    // (What waited for the window: nothing is shown any more.)
    if (auto willEnter = std::exchange(tab->willEnter, nullptr)) {
        tab->enteringElement = nullptr;
        willEnter(Exception { ExceptionCode::TypeError, "The tab was closed."_s });
        std::exchange(tab->didEnter, nullptr)(false);
    }
    for (auto& didExit : std::exchange(tab->didExit, { }))
        didExit();
    if (tab->host)
        tab->host->invalidate();
    tab->frame->loader().stopAllLoaders();
    tab->frame->loader().detachFromParent();
    MlxProfile::pageClosed(*tab->page);
    MediaSessionMlx::singleton().removePage(*tab->page);
    tab->frame = nullptr;
    tab->page = nullptr;
    tab->host = nullptr;
    engine->tabs.remove(id);
    // (Its pictures' dark copies too: another tab's are made again when it
    // paints anew.)
    mlxDarkImagesForget();
}

// The tab shown: the one painted, given the events, active and focused.
void engineSelect(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    if (!tab)
        return;
    for (auto& other : engine->tabs.values()) {
        // The page is told (document.hidden, visibilitychange): behind,
        // its scripts, loads and sound go on, its animation frames and
        // animated images rest, nothing is painted, and of a video a
        // picture a second is read.
        other->page->setIsVisible(other.get() == tab);
        other->page->focusController().setActive(other.get() == tab);
        other->page->focusController().setFocused(other.get() == tab);
        // (Only the tab shown is composed.)
        if (other->host)
            other->host->setVisible(other.get() == tab);
    }
    // (What changed while it was behind was not painted.)
    tab->page->scheduleRenderingUpdate({ });
    engine->shown = tab;
    tab->dirty = true;
}

// A tab the engine opened itself since the last call (window.open, a
// link's target, a link clicked with the middle button or Ctrl): its id,
// FOREGROUND whether to show it; 0 when there is none.
int engineOpened(Engine* engine, int* foreground)
{
    if (engine->opened.isEmpty())
        return 0;
    auto entry = engine->opened.first();
    engine->opened.removeAt(0);
    if (foreground)
        *foreground = entry.second ? 1 : 0;
    return entry.first;
}

int engineLoad(Engine* engine, int id, const char* target, int number)
{
    MlxLayerTreeHost::somebodyWaits();
    Tab* tab = tabOf(engine, id);
    if (tab && number) {
        if (tab->askedLoads.size() == 8)
            tab->askedLoads.removeAt(0);
        tab->askedLoads.append({ urlOf(target).string(), number });
    }
    return loadInto(tab, target);
}

// Which of the loads the window asked for (their numbers) made the tab's
// URL what engineUrl last said: the one for that URL, with those asked
// before it forgotten; where none is for it (a redirect), the oldest one
// still waiting; 0 when the window asked for none (the page went there).
int engineLoadNumber(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    return tab ? tab->landedLoad : 0;
}

int engineRaised(Engine* engine)
{
    if (engine->raised.isEmpty())
        return 0;
    int id = engine->raised.first();
    engine->raised.removeAt(0);
    return id;
}

void engineResize(Engine* engine, int width, int height)
{
    if (width <= 0 || height <= 0 || IntSize(width, height) == engine->size)
        return;
    engine->size = IntSize(width, height);
    for (auto& tab : engine->tabs.values()) {
        tab->client->setViewSize(engine->size);
        if (RefPtr view = tab->frame->view())
            view->resize(engine->size);
        if (tab->host)
            tab->host->setSize(engine->size);
        tab->dirty = true;
    }
}

// The window's and the screen's sizes for the pages (VoyagerEngine's
// place): each tab's chrome client has the window, the port's screen
// (PlatformScreenMlx.h: screen.width, the device-width media queries) the
// output. Of a screen the window system did not describe, the window is
// what is known: the screen is then as large as the window (never the
// page's part alone, which would make outerWidth larger than the screen).
void enginePlace(Engine* engine, const int* facts)
{
    FloatRect window(0, 0, facts[0], facts[1]);
    FloatRect page(facts[2], facts[3], engine->size.width(), engine->size.height());
    if (window != engine->window || page != engine->pageInWindow) {
        engine->window = window;
        engine->pageInWindow = page;
        for (auto& tab : engine->tabs.values())
            tab->chrome->setWindow(window, page);
    }
    MlxScreen screen;
    screen.rect = facts[4] > 0 && facts[5] > 0 ? FloatRect(0, 0, facts[4], facts[5]) : window;
    screen.availableRect = facts[4] > 0 && facts[5] > 0 && facts[6] > 0 && facts[7] > 0 ? FloatRect(0, 0, facts[6], facts[7]) : screen.rect;
    if (screen.rect == mlxScreen().rect && screen.availableRect == mlxScreen().availableRect)
        return;
    setMlxScreen(screen);
    if (engine->trace)
        fprintf(stderr, "voyager: screen %dx%d, free %dx%d%s\n", static_cast<int>(screen.rect.width()), static_cast<int>(screen.rect.height()), static_cast<int>(screen.availableRect.width()), static_cast<int>(screen.availableRect.height()), facts[4] > 0 && facts[5] > 0 ? "" : " (the window's: no output described)");
    // (The device-width media queries of the pages there are.)
    for (auto& tab : engine->tabs.values())
        tab->page->screenPropertiesDidChange();
}

// The page Voyager was started with, once (VoyagerEngine's begin).
void engineBegin(Engine* engine)
{
    CString target = std::exchange(engine->firstTarget, CString());
    Tab* tab = tabOf(engine, std::exchange(engine->firstTab, 0));
    if (!tab || target.isNull())
        return;
    if (engine->trace)
        fprintf(stderr, "voyager: first load at %dx%d in a window of %dx%d\n", engine->size.width(), engine->size.height(), static_cast<int>(engine->window.width()), static_cast<int>(engine->window.height()));
    loadInto(tab, target.data());
}

// ---------------------------------------------------------------------
// The frames in figures, for the test on the real machine: every three
// seconds in which frames were made, what a frame cost (noteGPUFigures).
// With VOYAGER_TRACE each is a line; the last ones in which a page moved
// are kept, with the page's site, and are a table on voyager://gpu
// (addGPUFacts): a page scrolled, then that page opened in another tab, and
// one photograph of it says where the time went. Sums of the process's
// compositors (MlxLayerTreeHost::gpuFigures) and of our Vulkan driver
// (libmlxvulkan's mlxVulkanFigures), two readings subtracted.

struct GPUReading {
    MlxLayerTreeHost::GPUFigures figures;
    MonotonicTime at;
};

struct GPUSpan {
    double seconds { 0 };
    uint64_t frames { 0 };
    double fps { 0 };
    // Frames the window showed a second, and the longest time between two
    // of them (milliseconds; a second and more is a page at rest).
    double shown { 0 };
    double apart { 0 };
    // Milliseconds a frame (an update, a frame taken).
    double update { 0 };
    double tiles { 0 };
    double flush { 0 };
    double compose { 0 };
    double wait { 0 };
    uint64_t takes { 0 };
    double take { 0 };
    uint64_t fetches { 0 };
    double fetch { 0 };
    uint64_t presents { 0 };
    double submit { 0 };
    double copy { 0 };
    double presentedMB { 0 };
    // Our driver's, a frame; `driver` false with another driver or none.
    bool driver { false };
    double submits { 0 };
    double words { 0 };
    double draws { 0 };
    double passes { 0 };
    double copies { 0 };
    double copiedMB { 0 };
    double inSubmit { 0 };
    double waits { 0 };
    double waiting { 0 };
    uint64_t noRoom { 0 };
};

// Three seconds in which the page of SITE moved (fewer, one at least, when
// another tab was shown then).
struct GPUMoment {
    MonotonicTime at;
    CString site;
    GPUSpan span;
};
static Vector<GPUMoment> s_moments;
constexpr size_t mostMoments = 12;
// (Fewer frames are a caret's or a spinner's.)
constexpr uint64_t framesOfAMoment = 10;

// The longest time between two frames shown since it was last asked, and
// when the last was.
// (Written by the frames thread, read by the main one: seconds.)
static std::atomic<double> s_framesApart { 0 };
static std::atomic<double> s_frameShownAt { 0 };

static GPUSpan gpuSpan(const GPUReading& before, const GPUReading& after)
{
    GPUSpan span;
    auto& a = before.figures;
    auto& b = after.figures;
    span.seconds = (after.at - before.at).seconds();
    span.frames = b.frames - a.frames;
    double frames = std::max<uint64_t>(span.frames, 1);
    if (span.seconds > 0)
        span.fps = span.frames / span.seconds;
    span.update = (b.update - a.update).milliseconds() / std::max<uint64_t>(b.updates - a.updates, 1);
    span.tiles = (b.tiles - a.tiles).milliseconds() / frames;
    span.flush = (b.flush - a.flush).milliseconds() / frames;
    span.compose = (b.compose - a.compose).milliseconds() / frames;
    span.wait = (b.wait - a.wait).milliseconds() / frames;
    span.takes = b.takes - a.takes;
    span.take = (b.take - a.take).milliseconds() / std::max<uint64_t>(span.takes, 1);
    if (span.seconds > 0)
        span.shown = span.takes / span.seconds;
    span.fetches = b.fetches - a.fetches;
    span.fetch = (b.fetch - a.fetch).milliseconds() / std::max<uint64_t>(span.fetches, 1);
    span.presents = b.presents - a.presents;
    double presents = std::max<uint64_t>(span.presents, 1);
    span.submit = (b.submit - a.submit).milliseconds() / presents;
    span.copy = (b.copy - a.copy).milliseconds() / presents;
    span.presentedMB = (b.presentedBytes - a.presentedBytes) / 1048576.0 / presents;
    span.driver = b.driverNumbers >= 10 && a.driverNumbers == b.driverNumbers;
    if (span.driver) {
        auto of = [&](unsigned k) { return static_cast<double>(b.driver[k] - a.driver[k]); };
        span.submits = of(0) / frames;
        span.words = of(1) / frames;
        span.inSubmit = of(2) / 1e6 / frames;
        span.waits = of(3) / frames;
        span.waiting = of(4) / 1e6 / frames;
        span.draws = of(5) / frames;
        span.passes = of(6) / frames;
        span.copies = of(7) / frames;
        span.copiedMB = of(8) / 1048576.0 / frames;
        span.noRoom = b.driver[9] - a.driver[9];
    }
    return span;
}

static GPUReading gpuReading()
{
    return { MlxLayerTreeHost::gpuFigures(), MonotonicTime::now() };
}

// The page of TAB: its site (its host, or its scheme where it has none) and
// whether it is one of Voyager's own.
struct GPUPage {
    int tab { 0 };
    CString site;
    bool own { false };
};

static GPUPage pageOf(const Tab& tab)
{
    RefPtr document = tab.frame->document();
    if (!document)
        return { tab.id, CString(""), true };
    const URL& url = document->url();
    return { tab.id, (url.host().isEmpty() ? url.protocol().toString() : url.host().toString()).utf8(), url.isEmpty() || url.protocolIs("voyager"_s) };
}

static void sayGPUSpan(const Tab& shown, const CString& site, const GPUSpan& span)
{
    char card[200] = "";
    if (span.driver)
        snprintf(card, sizeof(card), "; our driver a frame: %.1f submits %.0f words %.0f draws %.1f passes %.0f copies %.2f MB, in the card's submit %.2f ms, %.1f waits %.2f ms, no room %llu times", span.submits, span.words, span.draws, span.passes, span.copies, span.copiedMB, span.inSubmit, span.waits, span.waiting, static_cast<unsigned long long>(span.noRoom));
    char taken[200] = "";
    if (span.fetches)
        snprintf(taken, sizeof(taken), ", there %.2f ms after it was asked for", span.fetch);
    size_t length = strlen(taken);
    if (span.presents)
        snprintf(taken + length, sizeof(taken) - length, ", given to the card in %.2f and drawn and copied by it %.2f ms later (%.2f MB)", span.submit, span.copy, span.presentedMB);
    fprintf(stderr, "voyager: gpu: composed %s, tiles painted %s; %s, %.1f s: fps %.1f (%llu frames), shown %.1f, at most %.0f ms apart; a frame: update %.1f tiles %.1f flush %.1f compose %.1f wait %.1f ms; a frame taken: %.2f ms%s%s\n",
        shown.host->wayInWords().utf8().data(), shown.host->tilesInWords().utf8().data(), site.data(), span.seconds, span.fps, static_cast<unsigned long long>(span.frames), span.shown, span.apart,
        span.update, span.tiles, span.flush, span.compose, span.wait, span.take, taken, card);
}

// (A cycle of the engine's, with SHOWN the tab shown. A span ends with its
// tab's being shown too, and is the page's of that tab.)
static void noteGPUFigures(const Engine& engine, const Tab& shown, MonotonicTime now)
{
    static GPUReading last = gpuReading();
    static NeverDestroyed<GPUPage> before;
    auto page = std::exchange(before.get(), pageOf(shown));
    bool left = page.tab && page.tab != shown.id;
    auto lasted = now - last.at;
    if (lasted < 3_s && !left)
        return;
    auto reading = gpuReading();
    auto span = gpuSpan(last, reading);
    last = reading;
    span.apart = s_framesApart.exchange(0) * 1000;
    if (!span.frames)
        return;
    if (engine.trace)
        sayGPUSpan(shown, page.site, span);
    if (span.frames < framesOfAMoment || lasted < 1_s || page.own)
        return;
    if (s_moments.size() == mostMoments)
        s_moments.removeAt(0);
    s_moments.append({ now, WTF::move(page.site), span });
}

// A frame of a page goes to the window now.
static void noteFrameShown()
{
    double now = MonotonicTime::now().secondsSinceEpoch().seconds();
    double apart = now - s_frameShownAt.exchange(now);
    if (apart < 1 && apart > s_framesApart.load())
        s_framesApart = apart;
}

static CString gpuNumber(const char* format, double value)
{
    char text[64];
    snprintf(text, sizeof(text), format, value);
    return CString(text);
}

// voyager://gpu's rows: the last moment in which a page moved, every figure,
// and then the last moments, the newest first, a row each: its label begins
// with a bar, a bar is between its cells, and a star before the cell of the
// thread that took longest over a frame (the page's updates; the tiles'
// painting; the compositor; the card).
static void addGPUFacts(Vector<std::pair<CString, CString>>& facts)
{
    auto add = [&](const char* label, CString&& value) { facts.append({ CString(label), WTF::move(value) }); };
    auto now = MonotonicTime::now();
    if (s_moments.isEmpty())
        add("Figures", CString("none yet: no page has moved since Voyager began"));
    else {
        auto& moment = s_moments.last();
        auto& span = moment.span;
        add("Page", CString(moment.site));
        add("Frames shown a second", gpuNumber("%.1f", span.shown));
        add("Longest time between two of them", gpuNumber("%.0f ms", span.apart));
        add("Frames composed a second", gpuNumber("%.1f", span.fps));
        add("Update of the page, each", gpuNumber("%.1f ms", span.update));
        add("Wait for tiles, a frame", gpuNumber("%.1f ms", span.tiles));
        add("Layers taken and tiles uploaded (flush), a frame", gpuNumber("%.1f ms", span.flush));
        add("Composing, a frame", gpuNumber("%.1f ms", span.compose));
        add("Wait for the frame's pixels, a frame", gpuNumber("%.1f ms", span.wait));
        add("Taking a frame holds the window's thread", gpuNumber("%.2f ms", span.take));
        if (span.fetches)
            add("A frame is there after the window asked for it", gpuNumber("%.2f ms", span.fetch));
        if (span.presents) {
            add("Giving a frame's work to the card", gpuNumber("%.2f ms", span.submit));
            add("The card draws it and copies it into the window", gpuNumber("%.2f ms", span.copy));
            add("Copied into the window, a frame", gpuNumber("%.2f MB", span.presentedMB));
        }
        if (span.driver) {
            add("Our driver: submits a frame", gpuNumber("%.1f", span.submits));
            add("Our driver: words of commands a frame", gpuNumber("%.0f", span.words));
            add("Our driver: draws a frame", gpuNumber("%.0f", span.draws));
            add("Our driver: render passes a frame", gpuNumber("%.1f", span.passes));
            add("Our driver: copies a frame", gpuNumber("%.0f", span.copies));
            add("Our driver: copied by the card a frame (uploads and the window)", gpuNumber("%.2f MB", span.copiedMB));
            add("Our driver: in the card's submit, a frame", gpuNumber("%.2f ms", span.inSubmit));
            add("Our driver: waits for the card a frame", gpuNumber("%.1f", span.waits));
            add("Our driver: waiting for the card, a frame", gpuNumber("%.2f ms", span.waiting));
            add("Our driver: submits the card had no room for", gpuNumber("%.0f", static_cast<double>(span.noRoom)));
        } else
            add("Our driver", CString("not in use (another driver's counts are not known)"));
    }
    for (const char* variable : { "ANGLE_FEATURE_OVERRIDES_ENABLED", "ANGLE_FEATURE_OVERRIDES_DISABLED", "MLX_COMPOSITING", "MLX_PAINTING" }) {
        if (const char* value = getenv(variable); value && *value)
            add(variable, CString(value));
    }
    if (s_moments.isEmpty())
        return;
    add("|When", CString("Page|Shown a second|Longest apart|Composed a second|Update|Tiles|Compositor|Card|Held|Submits|Draws|MB copied"));
    for (size_t k = s_moments.size(); k--;) {
        auto& moment = s_moments[k];
        auto& span = moment.span;
        double compositor = span.flush + span.compose + span.wait;
        double longest = std::max({ span.update, span.tiles, compositor, span.copy });
        auto cell = [&](double time) { return gpuNumber(time == longest ? "*%.1f ms" : "%.1f ms", time); };
        char row[400];
        int length = snprintf(row, sizeof(row), "%s|%.1f|%.0f ms|%.1f|%s|%s|%s|%s|%.2f ms", moment.site.data(), span.shown, span.apart, span.fps, cell(span.update).data(), cell(span.tiles).data(), cell(compositor).data(), span.presents ? cell(span.copy).data() : "", span.take);
        if (span.driver && length > 0 && static_cast<size_t>(length) < sizeof(row))
            snprintf(row + length, sizeof(row) - length, "|%.1f|%.0f|%.2f", span.submits, span.draws, span.copiedMB);
        add(gpuNumber("|%.0f s ago", (now - moment.at).seconds()).data(), CString(row));
    }
}


// One turn of WebCore's loop (timers, loads, tasks: every tab's); 1 when the
// tab shown is to be painted again and no compositor says so
// (--no-compositing). (Each page's
// rendering update runs on the frame clock: its compositor's
// MlxLayerTreeHost.) With VOYAGER_TRACE, the shown tab's compositor's
// counts when they change, twice a second at most ("voyager: compositor
// paints P frames F [textures T] slowest paint A wait B flush C tiles D ms
// damage WxH N pixels fps R": the layers painted on the main thread, the
// frames composed, on the GPU the textures of the compositors' share
// group; then of the frames of the last second the largest times and the
// largest damage (MlxLayerTreeHost::LastSecond), and the frames a second.
// When nothing changed between two of them that is no frame rate, and the
// line ends "idle between, in the last second N": the frames made).
static int turnLoop(Engine* engine)
{
    if (mlxTracesChain())
        mlxSayOfChain("main", "loop turn begins");
    RunLoop::cycle();
    if (mlxTracesChain())
        mlxSayOfChain("main", "loop turn ends");
    if (!engine->compositing) {
        // Each page's rendering update (scroll and resize events,
        // animation frames, intersection observers), at most every 30 ms;
        // a tab behind, every 200 ms.
        auto now = MonotonicTime::now();
        for (auto& tab : engine->tabs.values()) {
            auto interval = tab.get() == engine->shown ? 30_ms : 200_ms;
            if (now - tab->lastUpdate >= interval) {
                tab->lastUpdate = now;
                tab->page->isolatedUpdateRendering();
            }
        }
        Tab* shown = engine->shown;
        if (!shown)
            return 0;
        if (RefPtr view = shown->frame->view()) {
            if (view->needsLayout())
                shown->dirty = true;
        }
        return shown->dirty ? 1 : 0;
    }
    Tab* shown = engine->shown;
    if (!shown)
        return 0;
    keepDark(*engine, *shown);
    auto now = MonotonicTime::now();
    noteGPUFigures(*engine, *shown, now);
    if (engine->trace && now - engine->lastTrace >= 500_ms) {
        unsigned paints = shown->host->paints();
        unsigned frames = shown->host->frames();
        if (paints != engine->tracedPaints || frames != engine->tracedFrames) {
            engine->lastTrace = now;
            engine->tracedPaints = paints;
            engine->tracedFrames = frames;
            auto last = shown->host->lastSecond();
            char textures[32] = "";
            if (shown->host->composesOnGPU())
                snprintf(textures, sizeof(textures), " textures %u", shown->host->textures());
            char pace[64];
            if (last.rate)
                snprintf(pace, sizeof(pace), "fps %.1f", *last.rate);
            else
                snprintf(pace, sizeof(pace), "idle between, in the last second %u", last.frames);
            fprintf(stderr, "voyager: compositor paints %u frames %u%s slowest paint %.1f wait %.1f flush %.1f tiles %.1f ms damage %dx%d %llu pixels %s\n", paints, frames, textures, last.paint.milliseconds(), last.wait.milliseconds(), last.flush.milliseconds(), last.tiles.milliseconds(), last.damage.width(), last.damage.height(), static_cast<unsigned long long>(last.pixels), pace);
        }
    }
    // (Its frames are the compositor's to say, signalWindow: said here as
    // well, a frame the window took meanwhile had it draw once for nothing.)
    return 0;
}

// WebCore's loop turned (VoyagerEngine's cycle): the pilot calls it when
// the main thread's wake was raised, and every 15 ms. The frames of the
// compositors do not pass here: the frames thread gives them to the window.
static void takeWheels(Engine*);

int engineCycle(Engine* engine)
{
    engine->wakeAsked = false;
    takeWheels(engine);
    return turnLoop(engine);
}

// A tab's darkness, as the window is told (VoyagerEngine's forcedDark).
enum class Darkness : int { None, Darkened, Left, Unchanged };

extern "C" uint32_t voyager_site_dark(const char* url);

// Whether the tab's page is painted in forced dark, and if not, whether
// that is its site's (Left): the desktop is dark, the page is not one of
// Voyager's own (which have their dark design) and does not say that it is
// only light (mlxPageHasDarkDesign), and voyager.conf does not leave its
// site as it is.
Darkness mayDarken(const Engine& engine, Tab& tab)
{
    RefPtr document = tab.frame ? tab.frame->document() : nullptr;
    if (!engine.dark || !engine.forceDark || !document || document->url().protocolIs("voyager"_s))
        return Darkness::None;
    auto now = MonotonicTime::now();
    bool another = tab.darkDocument != document->identifier();
    if (another || tab.darkRules != engine.darkRules) {
        tab.darkRules = engine.darkRules;
        tab.darkSite = voyager_site_dark(document->url().string().utf8().data());
    }
    if (another || now - tab.darkCheckedAt >= 250_ms) {
        tab.darkDocument = document->identifier();
        tab.darkCheckedAt = now;
        tab.darkDesign = mlxPageHasDarkDesign(*document);
    }
    if (tab.darkDesign)
        return Darkness::None;
    return tab.darkSite ? Darkness::Darkened : Darkness::Left;
}

bool isForcedDark(const Engine& engine, Tab& tab) { return mayDarken(engine, tab) == Darkness::Darkened; }

// What is seen where no page is yet: a new tab, one that waits for its
// page, the window's part a resize brought before the page is laid out
// for it. Dark on a dark desktop, whatever the page will be.
uint32_t groundOf(const Engine& engine)
{
    return engine.dark ? mlxForcedDarkColor(SkColors::kWhite).toSkColor() : 0xFFFFFFFF;
}

// The tab's compositor told how its page is painted now.
void keepDark(Engine& engine, Tab& tab)
{
    if (!tab.host)
        return;
    tab.host->setGround(groundOf(engine));
    tab.host->setForcedDark(isForcedDark(engine, tab));
}

// --no-compositing: the view painted whole into the window's pixels on
// the main thread (Skia raster through GraphicsContextSkia; forced dark
// through MlxDarkModeCanvas).
void paintWhole(Engine* engine, Tab* tab, uint32_t* pixels, int width, int height, int stride)
{
    RefPtr view = tab->frame->view();
    if (!view)
        return;
    view->updateLayoutAndStyleIfNeededRecursive();
    auto info = SkImageInfo::MakeN32Premul(width, height);
    auto surface = SkSurfaces::WrapPixels(info, pixels, static_cast<size_t>(stride) * sizeof(uint32_t));
    if (!surface)
        return;
    if (isForcedDark(*engine, *tab)) {
        surface->getCanvas()->clear(mlxForcedDarkColor(SkColors::kWhite));
        MlxDarkModeCanvas dark(*surface->getCanvas());
        GraphicsContextSkia context(dark, RenderingMode::Unaccelerated, RenderingPurpose::DOM);
        view->paint(context, IntRect(0, 0, width, height));
        return;
    }
    surface->getCanvas()->clear(SK_ColorWHITE);
    GraphicsContextSkia context(*surface->getCanvas(), RenderingMode::Unaccelerated, RenderingPurpose::DOM);
    view->paint(context, IntRect(0, 0, width, height));
}

// The dark ground and the light one, for the frames thread too.
static uint32_t groundFor(bool dark)
{
    return dark ? mlxForcedDarkColor(SkColors::kWhite).toSkColor() : 0xFFFFFFFF;
}

// ---------------------------------------------------------------------
// The frames thread: the window's thread asks for the newest frame of a
// tab in one of its buffers (link.mlx's Want) and waits for the answer;
// this thread copies it there from the tab's compositor, or has the card
// copy it, and says what changed (Landed). The main thread is not asked:
// a page that computes holds no frame back. Until the first frame, and
// for a tab that is gone, the ground.
//
// What the window's pixels were last given is this thread's to know (the
// door of the tab's compositor, the size): pixels that are INTACT and were
// given that compositor's frame of this size get only what changed since
// (a frame that changed a line copies a line, not the window).
//
// --no-compositing has no compositor: the view is painted whole on the
// main thread, which this thread waits for, and the window with it (the
// option is for comparison and profiles; a page that computes holds the
// window there, as it did before the window had its thread).
static void serveFrames(Engine& engine, uintptr_t link)
{
    RefPtr<Door> paintedDoor;
    IntSize paintedSize;
    for (VoyagerWant want; voyager_frame_next(link, &want);) {
        VoyagerLanded landed { };
        landed.serial = want.serial;
        auto* pixels = reinterpret_cast<uint32_t*>(want.pixels);
        int width = want.width;
        int height = want.height;
        int stride = want.stride;
        IntSize size(width, height);
        Vector<IntRect> damage;
        bool taken = false;
        RefPtr<Door> door = doorOf(engine, want.tab);
        bool composed = false;
        // (A card that has not finished the copy in a second writes there
        // still: nothing else does, and the window is not answered, until it
        // has. The door is left between two looks, for a tab that closes.)
        for (bool onItsWay = true; onItsWay && !engine.leaving.load();) {
            auto* host = door ? door->enter() : nullptr;
            if (!host)
                break;
            composed = true;
            bool intact = want.intact && paintedDoor == door && paintedSize == size;
            // (Where the card copies it there, the copy is waited for in
            // this call, where nobody's loop stands still for it.)
            taken = host->takeFrameFromAnyThread(pixels, width, height, stride, damage, intact);
            onItsWay = !taken && host->fetching();
            door->leave();
            if (taken) {
                paintedDoor = door;
                paintedSize = size;
                if (!damage.isEmpty())
                    noteFrameShown();
            }
        }
        if (!composed && !engine.compositing && want.tab) {
            callOnMainRunLoopAndWait([&] {
                Tab* tab = tabOf(&engine, want.tab);
                if (!tab)
                    return;
                tab->dirty = false;
                paintWhole(&engine, tab, pixels, width, height, stride);
                taken = true;
            });
            paintedDoor = nullptr;
            damage = { IntRect(0, 0, width, height) };
        }
        if (!taken) {
            paintedDoor = nullptr;
            uint32_t ground = groundFor(want.dark);
            for (int y = 0; y < height; ++y) {
                for (int x = 0; x < width; ++x)
                    pixels[static_cast<size_t>(y) * stride + x] = ground;
            }
            damage = { IntRect(0, 0, width, height) };
        }
        landed.state = taken ? 1 : 0;
        if (damage.size() > mostRects) {
            // (Their bounds: one rectangle the window can name.)
            IntRect bounds;
            for (auto& rect : damage)
                bounds.unite(rect);
            damage = { bounds };
        }
        for (auto& rect : damage) {
            if (rect == IntRect(0, 0, width, height))
                landed.whole = 1;
            landed.rects[landed.count * 4] = rect.x();
            landed.rects[landed.count * 4 + 1] = rect.y();
            landed.rects[landed.count * 4 + 2] = rect.width();
            landed.rects[landed.count * 4 + 3] = rect.height();
            ++landed.count;
        }
        voyager_frame_done(link, &landed);
    }
}

MouseButton buttonOf(int button)
{
    switch (button) {
    case 272: return MouseButton::Left;
    case 273: return MouseButton::Right;
    case 274: return MouseButton::Middle;
    default: return MouseButton::None;
    }
}

// The wheel's steps sent before the next press (or key) are the page's when
// it comes, whichever thread scrolls them: the input thread has given them
// to the page's compositor (it is behind by a moment at most), the main
// thread's own are taken, what the page is asked about is answered (its
// steps are queued to this thread's loop: a turn or two takes them), and
// what the scrolling thread has scrolled is the page's now, not at its next
// update. Waited for a tenth of a second at most, and only after a step of
// the wheel. (What the page itself computes in those turns does not count:
// they run what was due before the press as well, and cut short by it a page
// that prevents the wheel heard a step after the press that came after it.
// So a few turns, whatever they take: a step needs two, one for the page's
// answer and one for the steps that waited for it.)
static void settleWheels(Engine* engine)
{
    static constexpr unsigned mostTurns = 6;
    auto deadline = MonotonicTime::now() + 100_ms;
    if (uintptr_t link = engine->link.load()) {
        uint64_t sent = voyager_inputs_sent(link);
        Locker locker { engine->wheelsLock };
        while (engine->inputsTaken < sent && engine->wheelsSettled.waitUntil(engine->wheelsLock, deadline)) { }
    }
    takeWheels(engine);
    // (A turn of the loop may close the tab.)
    auto host = [&]() -> MlxLayerTreeHost* {
        return engine->shown ? engine->shown->host.get() : nullptr;
    };
    for (unsigned turns = 0; turns < mostTurns && host() && host()->wheelsUnderway() && MonotonicTime::now() < deadline; ++turns) {
        MlxLayerTreeHost::waitForScrollingThread();
        auto turned = MonotonicTime::now();
        turnLoop(engine);
        deadline += MonotonicTime::now() - turned;
    }
    if (host())
        host()->takeOverScrolls();
}

// The pointer's next press or release has come to the main thread, for the
// tab TAB. Where the wheel scrolled its page further since it was made
// (scrollPastPresses), INTO is what was where then.
static bool pressTaken(Engine* engine, int tab, ScrolledPast& into)
{
    Locker locker { engine->wheelsLock };
    uint32_t press = ++engine->pressesTaken;
    engine->scrolledPast.removeAllMatching([&](auto& each) {
        return isBefore(each.presses, press);
    });
    auto found = engine->scrolledPast.findIf([&](auto& each) { return each.tab == tab; });
    if (found == notFound)
        return false;
    into = engine->scrolledPast[found];
    return true;
}

static void pointerOnPage(Engine*, Tab&, int kind, const IntPoint&, int button, unsigned modifiers);

void enginePointer(Engine* engine, int kind, int x, int y, int button, unsigned modifiers)
{
    ScrolledPast past;
    bool passed = false;
    if (kind != pointerMotion) {
        settleWheels(engine);
        passed = pressTaken(engine, engine->shown ? engine->shown->id : 0, past);
    }
    Tab* tab = engine->shown;
    if (!tab)
        return;
    Function<void()> pointer = [&] {
        pointerOnPage(engine, *tab, kind, IntPoint(x, y), button, modifiers);
    };
    if (passed && tab->host)
        tab->host->asScrolled(past.places, pointer);
    else
        pointer();
}

static void pointerOnPage(Engine* engine, Tab& onTab, int kind, const IntPoint& position, int button, unsigned modifiers)
{
    Tab* tab = &onTab;
    // (event.screenX: the page's place in the window added.)
    IntPoint onScreen = tab->chrome->rootViewToScreen(position);
    MlxLayerTreeHost::somebodyWaits();
    if (engine->trace && kind != pointerMotion)
        fprintf(stderr, "voyager: pointer %s %d at %d,%d\n", kind == pointerPress ? "press" : "release", button, position.x(), position.y());
    auto& handler = tab->frame->eventHandler();
    auto now = MonotonicTime::now();
    // A link pressed with the middle button, or with Ctrl: a tab behind
    // for it once the button is let go (the page sees neither).
    if (kind == pointerPress && (buttonOf(button) == MouseButton::Middle || (buttonOf(button) == MouseButton::Left && (modifiers & modifierControl)))) {
        auto result = handler.hitTestResultAtPoint(LayoutPoint(position), { HitTestRequest::Type::ReadOnly, HitTestRequest::Type::Active, HitTestRequest::Type::DisallowUserAgentShadowContent });
        URL link = result.absoluteLinkURL();
        if (!link.isEmpty()) {
            tab->heldLink = link;
            tab->heldLinkButton = buttonOf(button);
            return;
        }
    }
    if (kind == pointerRelease && tab->heldLinkButton != MouseButton::None && buttonOf(button) == tab->heldLinkButton) {
        URL link = std::exchange(tab->heldLink, URL { });
        tab->heldLinkButton = MouseButton::None;
        if (Tab* behind = openTab(*engine, false)) {
            // (As the page's own link would be asked for: with where it is,
            // and not as the other site's own request.)
            ResourceRequest request { URL { link } };
            if (RefPtr document = tab->frame->document()) {
                behind->openedFrom = document->url();
                FrameLoader::addSameSiteInfoToRequestIfNeeded(request, document.get());
                request.setHTTPReferrer(SecurityPolicy::generateReferrerHeader(document->referrerPolicy(), link, tab->frame->loader().outgoingReferrerURL(), OriginAccessPatternsForWebProcess::singleton()));
            }
            behind->frame->loader().load(FrameLoadRequest(*behind->frame, WTF::move(request)));
            if (engine->trace)
                fprintf(stderr, "voyager: link %s in tab %d behind\n", link.string().utf8().data(), behind->id);
        }
        return;
    }
    if (kind == pointerPress) {
        auto pressed = buttonOf(button);
        // A press near the last one, soon after: a double (triple) click.
        if (pressed == tab->pressedButton && now - tab->lastPress < 400_ms && (position - tab->lastPressPosition).diagonalLengthSquared() <= 25)
            tab->clickCount++;
        else
            tab->clickCount = 1;
        tab->lastPress = now;
        tab->lastPressPosition = position;
        tab->pressedButton = pressed;
        handler.handleMousePressEvent(PlatformMouseEvent(position, onScreen, pressed, PlatformEvent::Type::MousePressed, tab->clickCount, modifiersOf(modifiers), now, 0, SyntheticClickType::NoTap, MouseEventInputSource::UserDriven));
    } else if (kind == pointerRelease)
        handler.handleMouseReleaseEvent(PlatformMouseEvent(position, onScreen, buttonOf(button), PlatformEvent::Type::MouseReleased, tab->clickCount, modifiersOf(modifiers), now, 0, SyntheticClickType::NoTap, MouseEventInputSource::UserDriven));
    if (engine->trace && kind == pointerRelease) {
        auto& selection = tab->frame->selection().selection();
        auto result = tab->frame->eventHandler().hitTestResultAtPoint(LayoutPoint(position), { HitTestRequest::Type::ReadOnly, HitTestRequest::Type::Active });
        RefPtr node = result.innerNode();
        fprintf(stderr, "voyager: selection none %d caret %d editable %d; hit %s\n", selection.isNone(), selection.isCaret(), !!selection.rootEditableElement(), node ? node->nodeName().utf8().data() : "nothing");
    }
    if (kind == pointerMotion)
        handler.handleMouseMoveEvent(PlatformMouseEvent(position, onScreen, button ? buttonOf(button) : MouseButton::None, PlatformEvent::Type::MouseMoved, 0, modifiersOf(modifiers), now, 0, SyntheticClickType::NoTap, MouseEventInputSource::UserDriven));
    tab->dirty = true;
}

// The wheel step of a message, built from its numbers alone (the page's
// place on the screen came with it): any thread's.
static PlatformWheelEvent wheelOf(const VoyagerInput& input)
{
    // (WebCore's wheel deltas point the other way: positive scrolls up. The
    // held keys are the page's to know: a map zooms on Ctrl and the wheel.)
    return PlatformWheelEvent(IntPoint(input.x, input.y), IntPoint(input.screenX, input.screenY), -input.dx, -input.dy, -input.dx / 40.0f, -input.dy / 40.0f, PlatformWheelEventGranularity::ScrollByPixelWheelEvent,
        input.modifiers & modifierShift, input.modifiers & modifierControl, input.modifiers & modifierAlt, input.modifiers & modifierMeta);
}

static void traceWheel(const VoyagerInput& input)
{
    fprintf(stderr, "voyager: wheel %d,%d at %d,%d\n", input.dx, input.dy, input.x, input.y);
}

// A wheel step of the window's on the main thread (takeWheels): of a tab
// without a compositor (--no-compositing), or of one the window had opened
// and this thread had not made when the step came. The tab is the one the
// window had under the pointer, which the engine may not show yet, or not
// any more.
static void wheelOnMain(Engine* engine, const VoyagerInput& input)
{
    Tab* tab = tabOf(engine, input.tab);
    if (!tab) {
        if (engine->trace)
            fprintf(stderr, "voyager: wheel for tab %d, which is gone\n", input.tab);
        return;
    }
    if (engine->trace)
        traceWheel(input);
    if (tab->host)
        tab->host->handleWheelEvent(*tab->frame, wheelOf(input));
    else
        tab->frame->eventHandler().handleWheelEvent(wheelOf(input), { WheelEventProcessingSteps::SynchronousScrolling, WheelEventProcessingSteps::BlockingDOMEventDispatch });
    tab->dirty = true;
}

// Those steps, before whatever the main thread does next: a turn of the
// loop, or a press of the pointer.
static void takeWheels(Engine* engine)
{
    Vector<VoyagerInput> wheels;
    {
        // (Not those sent after a press this thread has not come to.)
        Locker locker { engine->wheelsLock };
        size_t count = 0;
        while (count < engine->wheels.size() && !isBefore(engine->pressesTaken, engine->wheels[count].presses))
            ++count;
        wheels = engine->wheels.subspan(0, count);
        engine->wheels.removeAt(0, count);
    }
    for (auto& wheel : wheels)
        wheelOnMain(engine, wheel);
}

// The wheel's step INPUT was sent after a press or release that the main
// thread has not come to yet (its page computes), and scrolls now, without
// that thread: where all is scrolled to before it is noted, once for such a
// press, so that it hits what was seen (enginePointer).
static void scrollPastPresses(Engine& engine, const VoyagerInput& input, MlxLayerTreeHost& host)
{
    {
        Locker locker { engine.wheelsLock };
        if (!isBefore(engine.pressesTaken, input.presses) || engine.scrolledPast.containsIf([&](auto& each) { return each.presses == input.presses && each.tab == input.tab; }))
            return;
    }
    auto places = host.scrolledFromAnyThread();
    Locker locker { engine.wheelsLock };
    engine.scrolledPast.append({ input.presses, input.tab, WTF::move(places) });
}

// Whether the wheel's step INPUT is the main thread's, in its order among
// the presses and the steps before it that are: the page may prevent it, or
// only that thread scrolls it, and it was sent after a press that thread has
// not come to; or steps like it are waiting there.
static bool waitsForPresses(Engine& engine, const VoyagerInput& input, MlxLayerTreeHost& host)
{
    bool open;
    {
        Locker locker { engine.wheelsLock };
        if (!engine.wheels.isEmpty())
            return true;
        open = isBefore(engine.pressesTaken, input.presses);
    }
    return open && !host.scrollsWithoutPage(wheelOf(input));
}

// ---------------------------------------------------------------------
// The input thread: what of the window's input must not wait behind a
// page's script (link.mlx's Input). A wheel step goes through the tab's
// door to its compositor (MlxLayerTreeHost::wheelFromAnyThread), whose
// scrolling thread moves the layers and has their frame composed; the main
// thread is told afterwards, and asked first, for a moment, where a
// listener of the page's may prevent it. "End the script" is asked of
// JavaScriptCore at once, from here: the window was closed and the page
// does not answer.
static void serveInput(Engine& engine, uintptr_t link)
{
    for (VoyagerInput input; voyager_input_next(link, &input);) {
        bool forMain = false;
        if (input.kind == InputWheel) {
            RefPtr<Door> door = doorOf(engine, input.tab);
            if (auto* host = door ? door->enter() : nullptr) {
                forMain = waitsForPresses(engine, input, *host);
                if (!forMain) {
                    scrollPastPresses(engine, input, *host);
                    if (engine.trace)
                        traceWheel(input);
                    host->wheelFromAnyThread(wheelOf(input));
                }
                door->leave();
            } else
                forMain = true;
        } else if (input.kind == InputEndScript) {
            // (No other script of the pages' runs after it either: an
            // unload handler, the next timer, would hold the end again.)
            if (engine.trace)
                fprintf(stderr, "voyager: the script that runs is ended\n");
            commonVM().forbidExecutionOnTermination();
            commonVM().notifyNeedTermination();
        } else if (input.kind == InputLeave) {
            // (The window is closed, and the page's script did not end
            // when asked: nothing of the process is seen any more.)
            fprintf(stderr, "voyager: the page did not end; Voyager leaves it\n");
            _exit(70);
        }
        {
            Locker locker { engine.wheelsLock };
            if (forMain)
                engine.wheels.append(input);
            ++engine.inputsTaken;
            engine.wheelsSettled.notifyAll();
        }
        if (forMain && !engine.wakeAsked.exchange(true))
            voyager_wake_engine(link);
    }
}

void engineAttach(Engine* engine, uintptr_t link)
{
    engine->link = link;
    {
        // What a script that is ended ends with (serveInput's "end the
        // script"): made here, on the pages' thread. A VM without it takes
        // the asking and runs the script on.
        JSC::JSLockHolder lock { commonVM() };
        commonVM().ensureTerminationException();
    }
    engine->framesThread = Thread::create("Voyager frames"_s, [engine, link] {
        serveFrames(*engine, link);
        engine->framesEnded.signal();
    });
    engine->inputThread = Thread::create("Voyager input"_s, [engine, link] {
        serveInput(*engine, link);
    });
}

// How long the frames thread has to end.
static constexpr Seconds framesEndWithin = 4_s;

// The window is gone and the tabs are let go: the two threads leave their
// waits and end. (The link itself stays for as long as the process: the
// compositors' threads and the loop's wake-up call the window's library
// until the end.)
void engineDetach(Engine* engine)
{
    uintptr_t link = engine->link.load();
    if (!link)
        return;
    engine->leaving = true;
    voyager_link_close(link);
    if (RefPtr thread = std::exchange(engine->framesThread, nullptr)) {
        // (It may be in a copy that a hanging graphics card does not end, or
        // wait for this thread's loop, --no-compositing: turned for it, and
        // the program ends without it after a time.)
        auto until = MonotonicTime::now() + framesEndWithin;
        while (!engine->framesEnded.waitFor(10_ms)) {
            if (MonotonicTime::now() >= until) {
                fprintf(stderr, "voyager: the graphics card does not end its copy; Voyager leaves it\n");
                MlxProfile::close();
                _exit(70);
            }
            if (!engine->compositing)
                RunLoop::cycle();
        }
        thread->waitForCompletion();
    }
    if (RefPtr thread = std::exchange(engine->inputThread, nullptr))
        thread->waitForCompletion();
}

// A key pressed (DOWN 1) or released (0): CODE is its Linux key code, TEXT
// what it types (UTF-8, empty for none). The page sees it first (keydown,
// keypress, keyup); what it leaves undone, the engine does: the text
// typed into the focused editable element, an editing key's command.
void engineKey(Engine* engine, int down, unsigned code, const char* text, unsigned modifiers)
{
    Tab* tab = engine->shown;
    if (!tab)
        return;
    String typed = text ? String::fromUTF8(text) : String();
    MlxLayerTreeHost::somebodyWaits();
    // (Page Down goes on from where the wheel left the page.)
    if (down) {
        settleWheels(engine);
        tab = engine->shown;
        if (!tab)
            return;
    }
    if (engine->trace)
        fprintf(stderr, "voyager: key %u %s \"%s\" modifiers %u\n", code, down ? "down" : "up", text ? text : "", modifiers);
    const EditingKey* editing = nullptr;
    for (auto& candidate : editingKeys) {
        if (candidate.code == code)
            editing = &candidate;
    }
    if (editing)
        typed = code == 28 ? "\r"_s : code == 15 ? "\t"_s : code == 14 ? "\b"_s : String();
    String key = editing ? String(editing->key) : typed;
    String keyIdentifier = editing ? String(editing->keyIdentifier) : typed;
    int windowsKeyCode = editing ? editing->windowsKeyCode : 0;
    if (!editing && typed.length() == 1 && isASCIIAlphanumeric(typed[0]))
        windowsKeyCode = toASCIIUpper(typed[0]);
    auto type = down ? PlatformEvent::Type::KeyDown : PlatformEvent::Type::KeyUp;
    PlatformKeyboardEvent event(type, down ? typed : String(), down ? typed : String(), key, key, keyIdentifier, windowsKeyCode, false, false, false, modifiersOf(modifiers), MonotonicTime::now());
    // (The keys are the focused frame's: a field in an iframe is typed into,
    // and the arrows scroll the frame that was clicked.)
    RefPtr keyed = tab->page->focusController().focusedOrMainFrame();
    bool handled = keyed && keyed->eventHandler().keyEvent(event);
    tab->dirty = true;
    if (engine->trace && down) {
        RefPtr focusedFrame = tab->page->focusController().focusedOrMainFrame();
        RefPtr document = focusedFrame ? focusedFrame->document() : nullptr;
        RefPtr element = document ? document->focusedElement() : nullptr;
        fprintf(stderr, "voyager: key handled %d, focus %s, editable %d\n", handled, element ? element->localName().string().utf8().data() : "none", focusedFrame ? focusedFrame->editor().canEdit() : -1);
    }
    if (!down || handled)
        return;
    RefPtr focused = tab->page->focusController().focusedOrMainFrame();
    if (!focused)
        return;
    auto& editor = focused->editor();
    if (editing) {
        if (!editing->pageCommand.isEmpty() && !editor.canEdit()) {
            if (!(modifiers & (modifierShift | modifierAlt | modifierMeta)))
                editor.command(String(editing->pageCommand)).execute();
        } else if (!editing->command.isEmpty())
            editor.command(String(editing->command)).execute();
        return;
    }
    if (!typed.isEmpty() && !(modifiers & (modifierControl | modifierAlt | modifierMeta)) && editor.canEdit())
        editor.insertText(typed, nullptr);
}

char* engineSelectedText(Engine* engine)
{
    Tab* tab = engine->shown;
    RefPtr focused = tab ? tab->page->focusController().focusedOrMainFrame() : nullptr;
    String text = focused ? focused->editor().selectedText() : String();
    return text.isEmpty() ? nullptr : copied(text);
}

void engineInsertText(Engine* engine, const char* text)
{
    Tab* tab = engine->shown;
    RefPtr focused = tab ? tab->page->focusController().focusedOrMainFrame() : nullptr;
    if (!focused || !text)
        return;
    MlxLayerTreeHost::somebodyWaits();
    auto& editor = focused->editor();
    if (editor.canEdit())
        editor.insertText(String::fromUTF8(text), nullptr);
    tab->dirty = true;
}

char* engineTitle(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    RefPtr document = tab ? tab->frame->document() : nullptr;
    return copied(document ? document->title() : String());
}

char* engineUrl(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    RefPtr document = tab ? tab->frame->document() : nullptr;
    String url = document ? document->url().string() : String();
    if (tab && url != tab->landedURL) {
        tab->landedURL = url;
        tab->landedLoad = 0;
        size_t found = tab->askedLoads.findIf([&](auto& asked) { return asked.first == url; });
        if (found == notFound && !tab->askedLoads.isEmpty() && !url.isEmpty() && url != "about:blank"_s)
            found = 0;
        if (found != notFound) {
            tab->landedLoad = tab->askedLoads[found].second;
            tab->askedLoads.removeAt(0, found + 1);
        }
    }
    return copied(url);
}

void engineRelease(char* string)
{
    free(string);
}

void engineReload(Engine* engine, int id)
{
    if (Tab* tab = tabOf(engine, id)) {
        MlxLayerTreeHost::somebodyWaits();
        tab->frame->loader().reload();
        tab->dirty = true;
    }
}

void engineStop(Engine* engine, int id)
{
    if (Tab* tab = tabOf(engine, id)) {
        tab->frame->loader().stopAllLoaders();
        tab->dirty = true;
    }
}

// 1 while the tab's page (or what it loads) is loading.
int engineLoading(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    return tab && tab->frame->loader().isLoading() ? 1 : 0;
}

// The desktop's scheme (bit 0: dark) and whether forced dark is allowed
// (bit 1), by rules that may be others now: every page's appearance
// follows the scheme at once (its media queries evaluated again, its
// styles and the view's background resolved again), and what it is painted
// like, no reload.
void engineSetDark(Engine* engine, int scheme)
{
    bool dark = scheme & 1;
    bool forceDark = scheme & 2;
    if (engine->trace) {
        if (dark != engine->dark)
            fprintf(stderr, "voyager: appearance %s\n", dark ? "dark" : "light");
        if (forceDark != engine->forceDark)
            fprintf(stderr, "voyager: forced dark %s\n", forceDark ? "allowed" : "off");
    }
    bool schemeChanged = dark != engine->dark;
    engine->dark = dark;
    engine->forceDark = forceDark;
    ++engine->darkRules;
    if (!dark)
        mlxDarkImagesForget();
    for (auto& tab : engine->tabs.values()) {
        if (schemeChanged)
            tab->page->setUseColorAppearance(dark, false);
        keepDark(*engine, *tab);
        tab->dirty = true;
    }
}

int engineForcedDark(Engine* engine, int id)
{
    Tab* tab = tabOf(engine, id);
    if (!tab)
        return 0;
    auto darkness = mayDarken(*engine, *tab);
    // (The share is of the whole page, long as it is: a card on a dark page
    // is reason enough for a moon, a white hairline is none.)
    if (darkness == Darkness::Darkened && tab->host && tab->host->darkPage().darkened() < 0.002f)
        darkness = Darkness::Unchanged;
    return static_cast<int>(darkness);
}

char* engineChooser(Engine* engine, int* multiple)
{
    if (!engine->chooser)
        return nullptr;
    auto& settings = engine->chooser->settings();
    *multiple = settings.allowsMultipleFiles ? 1 : 0;
    StringBuilder accept;
    for (auto& type : settings.acceptMIMETypes)
        accept.append(accept.isEmpty() ? ""_s : ","_s, type);
    for (auto& extension : settings.acceptFileExtensions)
        accept.append(accept.isEmpty() ? ""_s : ","_s, extension);
    return copied(accept.toString());
}

void engineChoose(Engine* engine, const char* paths)
{
    RefPtr chooser = std::exchange(engine->chooser, nullptr);
    if (!chooser)
        return;
    if (!paths) {
        if (engine->trace)
            fprintf(stderr, "voyager: file chooser cancelled\n");
        chooser->cancelFileChoosing();
        return;
    }
    Vector<String> chosen;
    for (auto line : String::fromUTF8(paths).split('\n')) {
        if (!line.isEmpty())
            chosen.append(line);
    }
    fprintf(stderr, "voyager: chose %zu files\n", chosen.size());
    chooser->chooseFiles(chosen);
    if (engine->shown)
        engine->shown->dirty = true;
}

void engineSetDownloads(Engine*, const char* directory)
{
    MlxDownloads::setDirectory(String::fromUTF8(directory));
}

int engineDownloadCount(Engine*)
{
    return MlxDownloads::list().size();
}

static const MlxDownloads::Download* downloadAt(int index)
{
    auto& list = MlxDownloads::list();
    if (index < 0 || static_cast<size_t>(index) >= list.size())
        return nullptr;
    return &list[index];
}

char* engineDownload(Engine*, int index, VoyagerDownload* facts)
{
    auto* download = downloadAt(index);
    if (!download)
        return nullptr;
    using State = MlxDownloads::State;
    facts->received = download->received;
    facts->expected = download->expected;
    facts->rate = static_cast<uint64_t>(download->rate);
    facts->id = download->id;
    facts->state = download->state == State::Running ? 0 : download->state == State::Done ? 1 : download->state == State::Failed ? 2 : download->state == State::Paused ? 3 : 4;
    facts->resumable = download->resumable;
    facts->reserved = 0;
    return copied(download->name);
}

char* engineDownloadPath(Engine*, int index)
{
    auto* download = downloadAt(index);
    return download ? copied(download->path) : nullptr;
}

char* engineDownloadType(Engine*, int index)
{
    auto* download = downloadAt(index);
    return download ? copied(download->mimeType) : nullptr;
}

void engineDownloadAction(Engine*, unsigned id, int action)
{
    if (action == DownloadPause)
        MlxDownloads::pause(id);
    else if (action == DownloadResume)
        MlxDownloads::resume(id);
    else if (action == DownloadCancel)
        MlxDownloads::cancel(id);
    else if (action == DownloadClear)
        MlxDownloads::clearFinished();
}

} // namespace

// ---------------------------------------------------------------------------
// The internal pages (voyager:)

// Voyager's MAJOR.MINOR (projects/voyager/VERSION) and window system, as
// its user agent has them: without the build number, which would tell
// one build from another (fingerprinting).
constexpr auto voyagerVersion = ASCIILiteral::fromLiteralUnsafe(VOYAGER_VERSION);
constexpr auto windowSystem = "Wayland"_s;
// Voyager's whole version, MAJOR.MINOR.BUILD ("0.1.1234"; "0.1.dev" built
// outside a git repository), as the about and version pages show it.
constexpr auto voyagerFullVersion = ASCIILiteral::fromLiteralUnsafe(VOYAGER_VERSION "." VOYAGER_BUILD);

// The facts voyager://version shows, label and value, in its order (the
// about page takes "Voyager" and "Engine" of them), but for those of the
// moment, which come last (addCompositingFacts).
Vector<std::pair<CString, CString>>& facts()
{
    static NeverDestroyed<Vector<std::pair<CString, CString>>> facts;
    return facts;
}

void addFact(ASCIILiteral label, const String& value)
{
    facts().append({ CString(label.characters()), value.utf8() });
}

// When the program's file was made (its link: the build's date), in UTC.
String buildDate()
{
    struct stat status;
    if (stat("/proc/self/exe", &status))
        return "unknown"_s;
    struct tm time;
    gmtime_r(&status.st_mtime, &time);
    char text[64];
    strftime(text, sizeof(text), "%Y-%m-%d %H:%M UTC", &time);
    return String::fromUTF8(text);
}

void gatherFacts(int argc, char** argv)
{
    String engineName = mlxEngine();
    String engineVersion = engineName.startsWith("WebKit "_s) ? engineName.substring(7) : engineName;
    addFact("Voyager"_s, voyagerFullVersion);
    String commit = String::fromUTF8(VOYAGER_GIT_COMMIT);
    addFact("Build"_s, makeString(voyagerFullVersion, " ("_s, commit.isEmpty() ? "no git commit recorded"_s : commit, ')'));
    addFact("Engine"_s, engineName);
    addFact("JavaScriptCore"_s, makeString(engineVersion, " (WebKit's, with the engine)"_s));
    addFact("Skia"_s, makeString("milestone "_s, SK_MILESTONE));
    addFact("mlx-unicode"_s, makeString("ICU "_s, unsafeSpan(U_ICU_VERSION), " API, in Mlx (std.unicode)"_s));
    addFact("mlx-harfbuzz"_s, makeString("HarfBuzz "_s, unsafeSpan(HB_VERSION_STRING), " API, in Mlx (std.shaping)"_s));
    addFact("mlx-zlib"_s, makeString("zlib "_s, unsafeSpan(ZLIB_VERSION), " API, in Mlx (std.flate)"_s));
    addFact("mlx-sqlite3"_s, makeString("SQLite "_s, unsafeSpan(SQLITE_VERSION), " API, in Mlx (std.sql)"_s));
    addFact("mlx-xml2"_s, makeString("libxml2 "_s, unsafeSpan(LIBXML_DOTTED_VERSION), " API, in Mlx (std.xml)"_s));
    String epoch = String::fromUTF8(VOYAGER_CODEGEN_EPOCH);
    addFact("Toolchain"_s, makeString("mlx4 (Mlx), mlx-cc (C and C++"_s, epoch.isEmpty() ? ""_s : ", code generation epoch "_s, epoch, "), mlx-ld; mlxlibc, mlxlibcpp"_s));
    addFact("Built"_s, buildDate());
    addFact("User agent"_s, mlxUserAgent("Voyager"_s, voyagerVersion, windowSystem));
    struct utsname name;
    if (!uname(&name)) {
        addFact("OS"_s, makeString(unsafeSpan(name.sysname), ' ', unsafeSpan(name.release)));
        addFact("Architecture"_s, String::fromUTF8(name.machine));
    }
    addFact("Window system"_s, makeString(windowSystem, " (std.ui.host)"_s));
    StringBuilder line;
    for (int i = 0; i < argc; ++i)
        line.append(i ? " "_s : ""_s, String::fromUTF8(argv[i]));
    addFact("Command line"_s, line.toString());
    char executable[4096];
    ssize_t length = readlink("/proc/self/exe", executable, sizeof(executable) - 1);
    if (length > 0)
        executable[length] = 0;
    addFact("Executable"_s, length > 0 ? String::fromUTF8(executable) : "unknown"_s);
    const char* configHome = getenv("XDG_CONFIG_HOME");
    const char* home = getenv("HOME");
    String settings = configHome && *configHome ? String::fromUTF8(configHome) : makeString(String::fromUTF8(home ? home : ""), "/.config"_s);
    addFact("Settings"_s, makeString(settings, "/mlx/appearance.conf (the desktop's colour scheme)"_s));
    addFact("Blocking"_s, VoyagerFilter::singleton().facts());
    addFact("Profile"_s, makeString(MlxProfile::dataDirectory(), " (local storage, IndexedDB, cookies)"_s));
    addFact("Cache"_s, makeString(MlxProfile::cacheDirectory(), " (the HTTP cache)"_s));
}

// Voyager's directory of a user's XDG directory (VARIABLE, else
// $HOME/FALLBACK, as the XDG Base Directory Specification has it: a
// relative path is ignored).
static String userDirectory(const char* variable, ASCIILiteral fallback)
{
    const char* value = getenv(variable);
    if (value && value[0] == '/')
        return makeString(String::fromUTF8(value), "/voyager"_s);
    const char* home = getenv("HOME");
    if (!home || home[0] != '/')
        return String();
    return makeString(String::fromUTF8(home), fallback, "/voyager"_s);
}

extern "C" void voyager_page(const char* url, const char* const* facts, size_t count, void (*deliver)(void*, uint32_t, const uint8_t*, size_t), void* context);
// Opens a file with its application (SHOW: its folder in Files, the file
// selected), voyager.mlx's over std.xdg.open; 0 when nothing could be.
extern "C" uint32_t voyager_open_file(const char* path, uint32_t show);

// How pages are composed as the page asks: by the graphics card or by the
// processor, why, and who paints their tiles (of the tab shown; any, while
// none is).
void addCompositingFacts(const Engine& engine, Vector<std::pair<CString, CString>>& facts)
{
    const Tab* tab = engine.shown;
    if (!tab && !engine.tabs.isEmpty())
        tab = engine.tabs.begin()->value.get();
    if (!tab)
        return;
    String way = "by the processor, as one picture (--no-compositing)"_s;
    String tiles = "none"_s;
    if (tab->host) {
        way = tab->host->wayInWords();
        tiles = tab->host->tilesInWords();
        if (auto again = tab->host->gpuTriedAgainIn())
            way = makeString(way, "; the graphics card is tried again in "_s, static_cast<int>(again->seconds()) + 1, " s"_s);
    }
    facts.append({ CString("Pages composed"), way.utf8() });
    facts.append({ CString("Tiles painted"), tiles.utf8() });
}

// A request of voyager:: the icon from the build, every other page made by
// pages.mlx.
void answerInternal(const Engine& engine, MlxSchemeTask& task)
{
    const URL& url = task.url();
    if (equalLettersIgnoringASCIICase(url.host(), "about"_s) && url.path() == "/icon.png"_s) {
        task.respond(200, "image/png"_s, String(), Vector<uint8_t>(std::span<const uint8_t>(voyagerIcon, sizeof(voyagerIcon))));
        return;
    }
    // (voyager://downloads: the downloads, each its name and what it is:
    // its state, bytes, expected bytes, path or error, URL, id and whether
    // it can be resumed. voyager://downloads/ACTION?ID does ACTION to
    // one (pause, resume, cancel, open, show; clear: the finished ones
    // off the list), then shows the list.)
    Vector<std::pair<CString, CString>> downloadFacts;
    bool downloadsPage = equalLettersIgnoringASCIICase(url.host(), "downloads"_s);
    if (downloadsPage) {
        auto action = url.path();
        unsigned id = parseInteger<unsigned>(url.query()).value_or(0);
        if (action == "/pause"_s)
            MlxDownloads::pause(id);
        else if (action == "/resume"_s)
            MlxDownloads::resume(id);
        else if (action == "/cancel"_s)
            MlxDownloads::cancel(id);
        else if (action == "/clear"_s)
            MlxDownloads::clearFinished();
        else if ((action == "/open"_s || action == "/show"_s) && MlxDownloads::find(id) && MlxDownloads::find(id)->state == MlxDownloads::State::Done) {
            auto path = MlxDownloads::find(id)->path.utf8();
            voyager_open_file(path.data(), action == "/show"_s);
        }
        downloadFacts.append({ CString("Directory"), MlxDownloads::directory().utf8() });
        for (auto& download : MlxDownloads::list()) {
            using State = MlxDownloads::State;
            ASCIILiteral state = download.state == State::Done ? "done"_s : download.state == State::Failed ? "failed"_s : download.state == State::Paused ? "paused"_s : download.state == State::Cancelled ? "cancelled"_s : "running"_s;
            String what = makeString(state, '\t', download.received, '\t', download.expected, '\t', download.state == State::Failed ? download.error : download.path, '\t', download.url, '\t', download.id, '\t', download.resumable ? "1"_s : "0"_s);
            downloadFacts.append({ download.name.utf8(), what.utf8() });
        }
    }
    auto ownFacts = facts();
    addCompositingFacts(engine, ownFacts);
    Vector<std::pair<CString, CString>> gpuFacts;
    bool gpuPage = equalLettersIgnoringASCIICase(url.host(), "gpu"_s);
    if (gpuPage) {
        addCompositingFacts(engine, gpuFacts);
        addGPUFacts(gpuFacts);
    }
    auto& shownFacts = downloadsPage ? downloadFacts : gpuPage ? gpuFacts : ownFacts;
    Vector<const char*> pairs;
    for (auto& fact : shownFacts) {
        pairs.append(fact.first.data());
        pairs.append(fact.second.data());
    }
    auto target = url.string().utf8();
    voyager_page(target.data(), pairs.span().data(), shownFacts.size(), [](void* context, uint32_t status, const uint8_t* bytes, size_t length) {
        static_cast<MlxSchemeTask*>(context)->respond(status, "text/html"_s, "utf-8"_s, Vector<uint8_t>(std::span<const uint8_t>(bytes, length)));
    }, &task);
    if (!task.answered())
        task.fail("No memory for the page"_s);
}

// (Its result is the tag of voyager.mlx's error union: 0 when the window
// was closed, another value when there was none or its connection failed.)
extern "C" long voyager_run(const VoyagerEngine*, int argc, char** arguments);
extern char** environ;

// The page Voyager opens when it is given none (as the desktop starts it:
// its Exec's %u is dropped when there is no file or address to open).
static const char* const startPage = "voyager://about";

static int usage()
{
    fprintf(stderr, "usage: voyager [--font FILE]... [--size WIDTHxHEIGHT] [--profile DIR] [--no-compositing] [--no-gpu-compositing] [--compositing=card|gpu|cpu] [FILE|URL]\n"
                    "(with no FILE or URL, %s)\n", startPage);
    return 2;
}

int main(int argc, char** argv)
{
    // (Before the first block of WebKit's heap.)
    MlxMemory::watchBlocks();
    IntSize size(800, 600);
    Vector<const char*> fonts;
    const char* target = nullptr;
    const char* profile = nullptr;
    bool compositing = true;
    for (int i = 1; i < argc; ++i) {
        if (!strcmp(argv[i], "--font") && i + 1 < argc)
            fonts.append(argv[++i]);
        else if (!strcmp(argv[i], "--profile") && i + 1 < argc)
            profile = argv[++i];
        else if (!strcmp(argv[i], "--no-compositing"))
            compositing = false;
        else if (!strcmp(argv[i], "--no-gpu-compositing"))
            MlxLayerTreeHost::setGPUCompositingAllowed(false);
        else if (!strcmp(argv[i], "--compositing=card") || !strcmp(argv[i], "--compositing=gpu") || !strcmp(argv[i], "--compositing=cpu")) {
            // (The card's compute kernels, OpenGL ES through ANGLE, the
            // processor; without it the best that there is: PORT.md.)
            setenv("MLX_COMPOSITING", argv[i] + strlen("--compositing="), 1);
        }
        else if (!strcmp(argv[i], "--size") && i + 1 < argc) {
            int width = 0;
            int height = 0;
            if (sscanf(argv[++i], "%dx%d", &width, &height) != 2 || width <= 0 || height <= 0)
                return usage();
            size = IntSize(width, height);
        } else if (argv[i][0] == '-' || target)
            return usage();
        else
            target = argv[i];
    }
    if (!target)
        target = startPage;

    JSC::initialize();
    WTF::initializeMainThread();
    initializeCommonAtomStrings();
    MlxPlatformStrategies::initialize();
    for (auto* font : fonts) {
        if (!mlxweb_font_add_file(font)) {
            fprintf(stderr, "voyager: no font in %s\n", font);
            return 2;
        }
    }

    readFontsAhead();

    static Engine engine;
    engine.size = size;
    engine.trace = getenv("VOYAGER_TRACE");
    engine.compositing = compositing;
    // The media controls' Raise: the window shows the tab that plays.
    MediaSessionMlx::singleton().setRaiseHandler([](Page& page) {
        for (auto& tab : engine.tabs.values()) {
            if (tab->page.get() == &page) {
                engine.raised.append(tab->id);
                signalWindow(engine);
                return;
            }
        }
    });
    // The pilot (pilot.mlx, in voyager_run) turns WebCore's loop when its
    // wake is raised: the run loop's wake-up (a task dispatched to it from
    // another thread: the frame clock's rendering update, the network's
    // data, a wheel step) raises it through the window's library, once
    // until the loop has turned.
    RunLoop::setWakeUpCallback([] {
        if (auto link = engine.link.load(); link && !engine.wakeAsked.exchange(true))
            voyager_wake_engine(link);
    });
    // The user agent: WebKit's compatibility string, then Voyager's name
    // and version with the engine and the window system (std.ui's Linux
    // host shows windows on Wayland).
    MlxFrameLoaderClient::setApplicationNameForUserAgent("Voyager"_s, voyagerVersion, windowSystem);
    if (engine.trace)
        fprintf(stderr, "voyager: user agent %s\n", mlxUserAgent("Voyager"_s, voyagerVersion, windowSystem).utf8().data());
    // The profile: --profile's directory (the cache in DIR/cache), else
    // the XDG directories' voyager/ (MlxProfile.h).
    if (profile) {
        String directory = String::fromUTF8(profile);
        char cwd[4096];
        if (!directory.startsWith('/') && getcwd(cwd, sizeof(cwd)))
            directory = FileSystem::pathByAppendingComponent(String::fromUTF8(cwd), directory);
        MlxProfile::open(directory, FileSystem::pathByAppendingComponent(directory, "cache"_s));
    } else
        MlxProfile::open(userDirectory("XDG_DATA_HOME", "/.local/share"_s), userDirectory("XDG_CACHE_HOME", "/.cache"_s));
    if (engine.trace)
        fprintf(stderr, "voyager: profile %s, cache %s\n", MlxProfile::dataDirectory().utf8().data(), MlxProfile::cacheDirectory().utf8().data());
    // The internal pages.
    gatherFacts(argc, argv);
    MlxSchemeHandler::registerScheme("voyager"_s, [](MlxSchemeTask& task) { answerInternal(engine, task); });
    // Each download's end, on standard error (tools/check_voyager.sh).
    MlxDownloads::setObserver([](const MlxDownloads::Download* changed) {
        if (!changed)
            return;
        auto& download = *changed;
        if (download.state == MlxDownloads::State::Done)
            fprintf(stderr, "voyager: download done %s (%llu bytes)\n", download.path.utf8().data(), static_cast<unsigned long long>(download.received));
        else if (download.state == MlxDownloads::State::Failed)
            fprintf(stderr, "voyager: download failed %s: %s\n", download.name.utf8().data(), download.error.utf8().data());
        else if (!download.received && download.path.isEmpty())
            fprintf(stderr, "voyager: download of %s as %s\n", download.url.utf8().data(), download.name.utf8().data());
    });
    VoyagerFilter::singleton().start([](Page& page) -> FilteredPage* {
        for (auto& tab : engine.tabs.values()) {
            if (tab->page == &page)
                return &tab->filtered;
        }
        return nullptr;
    }, mlxUserAgent("Voyager"_s, voyagerVersion, windowSystem), engine.trace);
    // (What was given is checked now, before a tab is made and a window
    // opens.)
    if (!urlOf(target).isValid()) {
        fprintf(stderr, "voyager: %s is no URL\n", target);
        return 2;
    }
    connectAhead(urlOf(target));
    // The first tab, opened by the engine (the window shows it). Its page
    // is loaded when the window has its first size (engineBegin: a page's
    // first script asks how wide the window is).
    Tab* first = openTab(engine, true);
    if (!first) {
        fprintf(stderr, "voyager: the page has no main frame\n");
        return 1;
    }
    engine.firstTarget = CString(target);
    engine.firstTab = first->id;

    VoyagerEngine table {
        &engine, engineOpen, engineClose, engineSelect, engineOpened, engineLoad, engineResize, engineCycle,
        enginePointer, engineKey, engineSelectedText, engineInsertText, engineTitle, engineUrl, engineRelease,
        engineReload, engineStop, engineLoading, engineSetDark, engineForcedDark,
        engineChooser, engineChoose, engineSetDownloads, engineDownloadCount, engineDownload,
        engineDownloadPath, engineDownloadType, engineDownloadAction, engineRaised,
        enginePlace, engineBegin, engineLoadNumber, engineAttach, engineDetach,
        engineFullscreen, engineSetFullscreen, engineSettingsCame, engineBlocking, engineTracking
    };
    // main's arguments, then the environment with MLX_CANVAS=cpu (the
    // window drawn into wl_shm buffers on the CPU, which the engine
    // paints), as voyager_run reads them.
    Vector<char*> arguments;
    for (int i = 0; i < argc; ++i)
        arguments.append(argv[i]);
    arguments.append(nullptr);
    for (char** entry = environ; *entry; ++entry) {
        if (strncmp(*entry, "MLX_CANVAS=", 11))
            arguments.append(*entry);
    }
    static char canvas[] = "MLX_CANVAS=cpu";
    arguments.append(canvas);
    arguments.append(nullptr);
    long failed = voyager_run(&table, argc, arguments.mutableSpan().data());
    VoyagerFilter::singleton().end();
    // (What the profile has pending written: local storage's changes.)
    MlxProfile::close();
    if (failed)
        fprintf(stderr, "voyager: no window, or its connection ended (is a Wayland compositor running? WAYLAND_DISPLAY)\n");
    // The process ends here, not in exit(): its handlers and the static
    // objects' destructors (the engine's pages, the graphics library's and
    // the driver's own) would take apart what other threads still use,
    // which run on until the process ends (a player's two, the decoders',
    // the painting's, the driver's and its shader compiler's). Nothing is
    // left to be written: the profile is, and std.ui's window said its last
    // (the leak check's report, the diagnostics' files) as it closed.
    fflush(nullptr);
    _exit(failed ? 1 : 0);
}

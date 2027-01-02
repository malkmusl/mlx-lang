// The Mlx port's chrome client: what a page asks of the window it is shown
// in. WebCore's EmptyChromeClient answers every question with nothing and
// forbids another answer (its functions are final: a window of 0 x 0, a
// device without a pointer); this one answers every pure function of
// ChromeClient as a desktop browser's window does, and an embedder
// (Voyager's VoyagerChromeClient) derives from it for what is its own:
// new windows, the file chooser, its compositor.
//
// What a page reads of these:
// - the window (setWindow): window.outerWidth and outerHeight, screenX
//   and screenY, an event's screenX and screenY (the page's place in the
//   window added), window.open's sizes. A window on Wayland does not know
//   where on the screen it is: its origin is (0, 0);
// - the screen (PlatformScreenMlx.h's, which screen.width and the
//   device-width media queries read): screenSize and availableScreenSize
//   say the same;
// - the pointer: a mouse, which hovers and points finely (the media
//   queries hover, any-hover, pointer, any-pointer; EmptyChromeClient's
//   "none" is a television's or a phone's answer);
// - Tab goes to links as well as to form controls (as WebKitGTK's
//   default);
// - a page with this client is no utility page (Page::isUtilityPage is
//   EmptyChromeClient's and SVG images'): it counts for the memory
//   pressure handler and has the idle work between rendering updates.
//
// Not shown by anyone yet, answered as a window that cannot: alert (goes
// on), confirm and prompt (cancelled), the colour, date and data list
// pickers, a <select>'s popup menu, printing.
#pragma once

#include "ChromeClient.h"
#include "FloatRect.h"

namespace WebCore {

class Settings;

class MlxChromeClient : public ChromeClient {
    WTF_MAKE_TZONE_ALLOCATED(MlxChromeClient);
public:
    MlxChromeClient();
    ~MlxChromeClient() override;

    // The window (its size; its origin, where the window system says one)
    // and the page's part of it, in CSS pixels.
    void setWindow(const FloatRect& window, const FloatRect& page);

    // What WebKit's own browsers switch on for every page and WebCore
    // leaves off for an embedder to decide (WebKit2's defaults in
    // UnifiedWebPreferences.yaml where they differ from WebCore's), as far
    // as it needs nothing of the embedder: PORT.md, "What a page is told
    // of its window".
    static void configure(Settings&);

    void chromeDestroyed() override { }

    // (A page does not move or size the window.)
    void setWindowRect(const FloatRect&) override { }
    FloatRect windowRect() const override { return m_window; }
    FloatRect pageRect() const override { return m_page; }
    FloatSize screenSize() const override;
    FloatSize availableScreenSize() const override;
    FloatSize overrideScreenSize() const override { return screenSize(); }
    FloatSize overrideAvailableScreenSize() const override { return availableScreenSize(); }
    // (A page whose scripts are not told of the real screen, MlxPrivacy.h:
    // one as large as the page, in its frames too.)
    FloatSize screenSizeForFingerprintingProtections(const LocalFrame&, FloatSize) const override;

    void focus() override { }
    void unfocus() override { }
    bool canTakeFocus(FocusDirection) const override { return false; }
    void takeFocus(FocusDirection) override { }
    void focusedElementChanged(Element*, LocalFrame*, FocusOptions, BroadcastFocusedElement) override { }
    void focusedFrameChanged(Frame*) override { }

    RefPtr<Page> createWindow(LocalFrame&, const String&, const WindowFeatures&, const NavigationAction&) override;
    void show() override { }
    bool canRunModal() const override { return false; }
    void runModal() override { }
    bool isPopup() const override { return false; }
    void setResizable(bool) override { }

    void addMessageToConsole(JSC::MessageSource, JSC::MessageLevel, const String&, unsigned, unsigned, const String&) override { }

    bool canRunBeforeUnloadConfirmPanel() override { return false; }
    bool runBeforeUnloadConfirmPanel(String&&, LocalFrame&) override { return true; }
    void closeWindow() override { }

    void rootFrameAdded(const LocalFrame&) override { }
    void rootFrameRemoved(const LocalFrame&) override { }

    void runJavaScriptAlert(LocalFrame&, const String&) override { }
    bool runJavaScriptConfirm(LocalFrame&, const String&) override { return false; }
    bool runJavaScriptPrompt(LocalFrame&, const String&, const String&, String&) override { return false; }

    RefPtr<PopupMenu> createPopupMenu(PopupMenuClient&) const override;
    RefPtr<SearchPopupMenu> createSearchPopupMenu(PopupMenuClient&) const override;

    KeyboardUIMode keyboardUIMode() override { return KeyboardAccessTabsToLinks; }

    bool hasAccessoryMousePointingDevice() const override { return true; }
    bool hoverSupportedByPrimaryPointingDevice() const override { return true; }
    bool hoverSupportedByAnyAvailablePointingDevice() const override { return true; }
    std::optional<PointerCharacteristics> pointerCharacteristicsOfPrimaryPointingDevice() const override { return PointerCharacteristics::Fine; }
    OptionSet<PointerCharacteristics> pointerCharacteristicsOfAllAvailablePointingDevices() const override { return PointerCharacteristics::Fine; }

    void invalidateRootView(const IntRect&) override { }
    void invalidateContentsAndRootView(const IntRect&) override { }
    void invalidateContentsForSlowScroll(const IntRect&) override { }
    void scroll(const IntSize&, const IntRect&, const IntRect&) override { }

    // The root view is the page's part of the window.
    IntPoint screenToRootView(const IntPoint&) const override;
    IntPoint rootViewToScreen(const IntPoint&) const override;
    IntRect rootViewToScreen(const IntRect&) const override;
    IntPoint accessibilityScreenToRootView(const IntPoint& point) const override { return screenToRootView(point); }
    IntRect rootViewToAccessibilityScreen(const IntRect& rect) const override { return rootViewToScreen(rect); }
#if PLATFORM(IOS_FAMILY)
    void relayAccessibilityNotification(String&&, RetainPtr<NSData>&&) const override { }
    void relayAriaNotifyNotification(AriaNotifyData&&) const override { }
    void relayLiveRegionNotification(LiveRegionAnnouncementData&&) const override { }
#endif

    void didFinishLoadingImageForElement(HTMLImageElement&) override { }

    PlatformPageClient platformPageClient() const override { return nullptr; }
    void setCursor(const Cursor&) override { }
    void setCursorHiddenUntilMouseMoves(bool) override { }
    void contentsSizeChanged(LocalFrame&, const IntSize&) const override { }
    void intrinsicContentsSizeChanged(const IntSize&) const override { }

    void mouseDidMoveOverElement(const HitTestResult&, OptionSet<PlatformEventModifier>, const String&, TextDirection) override { }

    void print(LocalFrame&, const StringWithDirection&) override { }

    void exceededDatabaseQuota(LocalFrame&, const String&, DatabaseDetails) override { }

#if ENABLE(IOS_TOUCH_EVENTS)
    void didPreventDefaultForEvent() override { }
#endif

#if PLATFORM(IOS_FAMILY)
    void didReceiveMobileDocType(bool) override { }
    void setNeedsScrollNotifications(LocalFrame&, bool) override { }
    void notifyRevealedSelectionByScrollingFrame(LocalFrame&) override { }
    void didLayout(LayoutType) override { }
    void didStartOverflowScroll() override { }
    void didEndOverflowScroll() override { }
    void suppressFormNotifications() override { }
    void restoreFormNotifications() override { }
    void addOrUpdateScrollingLayer(Node*, PlatformLayer*, PlatformLayer*, const IntSize&, bool, bool) override { }
    void removeScrollingLayer(Node*, PlatformLayer*, PlatformLayer*) override { }
    void webAppOrientationsUpdated() override { }
    void showPlaybackTargetPicker(bool, RouteSharingPolicy, const String&) override { }
    bool showDataDetectorsUIForElement(const Element&, const Event&) override { return false; }
    bool isStopping() override { return false; }
#endif

#if ENABLE(CONTENT_CHANGE_OBSERVER)
    void didFinishContentChangeObserving(LocalFrame&, ContentChange) override { }
#endif

#if ENABLE(ORIENTATION_EVENTS)
    IntDegrees deviceOrientation() const override { return 0; }
#endif

    RefPtr<ColorChooser> createColorChooser(ColorChooserClient&, const Color&) override;
    RefPtr<DataListSuggestionPicker> createDataListSuggestionPicker(DataListSuggestionsClient&) override;
    bool canShowDataListSuggestionLabels() const override { return false; }
    RefPtr<DateTimeChooser> createDateTimeChooser(DateTimeChooserClient&) override;

    void setTextIndicator(RefPtr<TextIndicator>&&) const override;
    void updateTextIndicator(RefPtr<TextIndicator>&&) const override;

    void runOpenPanel(LocalFrame&, FileChooser&) override { }
    void loadIconForFiles(const Vector<String>&, FileIconLoader&) override { }

    void attachRootGraphicsLayer(LocalFrame&, GraphicsLayer*) override { }
    void attachViewOverlayGraphicsLayer(GraphicsLayer*) override { }
    void setNeedsOneShotDrawingSynchronization() override { }
    void triggerRenderingUpdate() override { }

#if PLATFORM(WIN)
    void AXStartFrameLoad() override { }
    void AXFinishFrameLoad() override { }
#endif

#if PLATFORM(PLAYSTATION) || PLATFORM(HAIKU)
    void postAccessibilityNotification(AccessibilityObject&, AXNotification) override { }
    void postAccessibilityNodeTextChangeNotification(AccessibilityObject*, AXTextChange, unsigned, const String&) override { }
    void postAccessibilityFrameLoadingEventNotification(AccessibilityObject*, AXLoadingEvent) override { }
#endif

    void wheelEventHandlersChanged(bool) override { }

    RefPtr<Icon> createIconForFiles(const Vector<String>&) override;

private:
    FloatRect m_window;
    FloatRect m_page;
};

} // namespace WebCore

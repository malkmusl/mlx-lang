// The Mlx port's chrome client (MlxChromeClient.h).
#include "config.h"
#include "MlxChromeClient.h"

#include "ColorChooser.h"
#include "DataListSuggestionPicker.h"
#include "DateTimeChooser.h"
#include "Icon.h"
#include "LocalFrame.h"
#include "LocalFrameView.h"
#include "Page.h"
#include "PopupMenu.h"
#include "SearchPopupMenu.h"
#include "Settings.h"
#include "StorageBlockingPolicy.h"
#include "TextIndicator.h"
#include "port/platform/mlx/PlatformScreenMlx.h"
#include <wtf/TZoneMallocInlines.h>

namespace WebCore {

WTF_MAKE_TZONE_ALLOCATED_IMPL(MlxChromeClient);

namespace {

// A <select>'s and a search field's popup menus, which no window shows
// yet (as EmptyClients.cpp's, which are its own).
class NoPopupMenu final : public PopupMenu {
private:
    void show(const IntRect&, LocalFrameView&, int) final { }
    void hide() final { }
    void updateFromElement() final { }
    void disconnectClient() final { }
};

class NoSearchPopupMenu final : public SearchPopupMenu {
public:
    NoSearchPopupMenu()
        : m_popup(adoptRef(*new NoPopupMenu))
    {
    }

private:
    PopupMenu* popupMenu() final { return m_popup.ptr(); }
    void saveRecentSearches(const AtomString&, const Vector<RecentSearch>&) final { }
    void loadRecentSearches(const AtomString&, Vector<RecentSearch>&) final { }
    bool enabled() final { return false; }

    const Ref<NoPopupMenu> m_popup;
};

} // namespace

MlxChromeClient::MlxChromeClient() = default;
MlxChromeClient::~MlxChromeClient() = default;

void MlxChromeClient::setWindow(const FloatRect& window, const FloatRect& page)
{
    m_window = window;
    m_page = page;
}

void MlxChromeClient::configure(Settings& settings)
{
    // Pictures and frames with loading=lazy are fetched when they come
    // near the window, not all with the page (a news site's two hundred).
    settings.setLazyImageLoadingEnabled(true);
    settings.setLazyIframeLoadingEnabled(true);
    // window.visualViewport, navigator.sendBeacon, navigator.userActivation,
    // navigator.permissions (WebCore's own controller: everything asked
    // for is still to be asked), DataTransfer.items, CompressionStream.
    settings.setVisualViewportAPIEnabled(true);
    settings.setBeaconAPIEnabled(true);
    settings.setUserActivationAPIEnabled(true);
    settings.setPermissionsAPIEnabled(true);
    settings.setDataTransferItemsEnabled(true);
    settings.setCompressionStreamEnabled(true);
    // The stores of a site embedded in another's page are asked for as such:
    // the caches keep them apart for every page, MlxStorage.cpp where the
    // page is protected (MlxPrivacy.h). None is refused.
    settings.setStorageBlockingPolicy(StorageBlockingPolicy::BlockThirdParty);
    // (window.cookieStore would be there and refuse everything: pages then do
    // without document.cookie, which works.)
    settings.setCookieStoreAPIEnabled(false);
    // WebKit's quirks for the sites it knows (Quirks.cpp), as its browsers
    // have them.
    settings.setNeedsSiteSpecificQuirks(true);
    settings.setTextAreasAreResizable(true);
    // element.requestFullscreen (document.fullscreenEnabled), where the
    // embedder's client shows an element so (supportsFullScreenForElement;
    // this one does not).
    settings.setFullScreenEnabled(true);
    // A page nobody sees: its timers at most once a second, its CSS
    // animations at rest.
    settings.setHiddenPageDOMTimerThrottlingEnabled(true);
    settings.setHiddenPageCSSAnimationSuspensionEnabled(true);
}

// The screen as the embedder described it; without a description the
// window's size (a page then sees a screen as large as its window, never
// a smaller one).
FloatSize MlxChromeClient::screenSize() const
{
    const auto& screen = mlxScreen();
    return screen.rect.isEmpty() ? m_window.size() : screen.rect.size();
}

FloatSize MlxChromeClient::screenSizeForFingerprintingProtections(const LocalFrame& frame, FloatSize real) const
{
    RefPtr main = dynamicDowncast<LocalFrame>(frame.mainFrame());
    RefPtr view = main ? main->view() : nullptr;
    return view ? FloatSize { view->unobscuredContentRectIncludingScrollbars().size() } : real;
}

FloatSize MlxChromeClient::availableScreenSize() const
{
    const auto& screen = mlxScreen();
    return screen.availableRect.isEmpty() ? screenSize() : screen.availableRect.size();
}

IntPoint MlxChromeClient::screenToRootView(const IntPoint& point) const
{
    return point - toIntSize(roundedIntPoint(m_window.location() + toFloatSize(m_page.location())));
}

IntPoint MlxChromeClient::rootViewToScreen(const IntPoint& point) const
{
    return point + toIntSize(roundedIntPoint(m_window.location() + toFloatSize(m_page.location())));
}

IntRect MlxChromeClient::rootViewToScreen(const IntRect& rect) const
{
    return { rootViewToScreen(rect.location()), rect.size() };
}

RefPtr<Page> MlxChromeClient::createWindow(LocalFrame&, const String&, const WindowFeatures&, const NavigationAction&)
{
    return nullptr;
}

RefPtr<PopupMenu> MlxChromeClient::createPopupMenu(PopupMenuClient&) const
{
    return adoptRef(*new NoPopupMenu);
}

RefPtr<SearchPopupMenu> MlxChromeClient::createSearchPopupMenu(PopupMenuClient&) const
{
    return adoptRef(*new NoSearchPopupMenu);
}

RefPtr<ColorChooser> MlxChromeClient::createColorChooser(ColorChooserClient&, const Color&)
{
    return nullptr;
}

RefPtr<DataListSuggestionPicker> MlxChromeClient::createDataListSuggestionPicker(DataListSuggestionsClient&)
{
    return nullptr;
}

RefPtr<DateTimeChooser> MlxChromeClient::createDateTimeChooser(DateTimeChooserClient&)
{
    return nullptr;
}

void MlxChromeClient::setTextIndicator(RefPtr<TextIndicator>&&) const
{
}

void MlxChromeClient::updateTextIndicator(RefPtr<TextIndicator>&&) const
{
}

RefPtr<Icon> MlxChromeClient::createIconForFiles(const Vector<String>&)
{
    return nullptr;
}

} // namespace WebCore

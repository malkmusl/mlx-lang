#include "config.h"
#include "port/embed/MlxPrivacy.h"

#include "AdvancedPrivacyProtections.h"
#include "Document.h"
#include "DocumentLoader.h"
#include "FrameLoader.h"
#include "HistoryController.h"
#include "HistoryItem.h"
#include "LocalFrame.h"
#include "Page.h"
#include "RegistrableDomain.h"
#include "ResourceRequest.h"
#include "SecurityPolicy.h"
#include "Settings.h"
#include <wtf/Function.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/URL.h>

namespace WebCore {

namespace MlxPrivacy {

static Function<bool(const URL&)>& question()
{
    static NeverDestroyed<Function<bool(const URL&)>> question;
    return question;
}

static Plain& plainer()
{
    static NeverDestroyed<Plain> plainer;
    return plainer;
}

void setPlain(Plain&& plain) { plainer() = WTF::move(plain); }

URL plain(LocalFrame& frame, const URL& url, const URL& from) { return url.protocolIsInHTTPFamily() && plainer() ? plainer()(frame, url, from) : url; }

void willGo(LocalFrame& frame, ResourceRequest& request)
{
    URL url = request.url();
    if (!url.protocolIsInHTTPFamily() || !plainer())
        return;
    // (Back to a page, or forward: it is the one that was there.)
    if (RefPtr item = frame.loader().history().provisionalItem(); item && item->url() == url)
        return;
    URL from;
    for (RefPtr<Frame> around = &frame; around && from.isNull(); around = around->tree().parent()) {
        RefPtr local = dynamicDowncast<LocalFrame>(*around);
        if (RefPtr document = local ? local->document() : nullptr; document && document->url().protocolIsInHTTPFamily())
            from = document->url();
    }
    URL target = plain(frame, url, from);
    if (target == url)
        return;
    // (WebCore asked whose request it is for the address as it was.)
    if (!areRegistrableDomainsEqual(url, target))
        request.setIsSameSite(false);
    if (request.isTopSite())
        request.setFirstPartyForCookies(target);
    request.setURL(WTF::move(target), true);
}

void set(Function<bool(const URL&)>&& asked) { question() = WTF::move(asked); }

bool isProtected(const URL& top) { return top.protocolIsInHTTPFamily() && question() && question()(top); }

bool isApart(const URL& top, const URL& url) { return url.protocolIsInHTTPFamily() && !areRegistrableDomainsEqual(top, url) && isProtected(top); }

// (Google's own programs, its documents and maps among them, draw in
// canvases and read them back: Firefox leaves their pixels alone, too.)
static bool needsItsPixels(const URL& top)
{
    return RegistrableDomain { top }.string().startsWith("google."_s);
}

void committed(LocalFrame& frame)
{
    RefPtr page = frame.page();
    RefPtr document = frame.document();
    RefPtr loader = frame.loader().documentLoader();
    if (!frame.isMainFrame() || !page || !document || !loader)
        return;
    bool is = isProtected(document->url());
    page->settings().setGlobalPrivacyControlEnabled(is);
    // (The frames' and the workers' documents ask the page's loader.)
    OptionSet<AdvancedPrivacyProtections> protections;
    if (is && !needsItsPixels(document->url()))
        protections.add(AdvancedPrivacyProtections::FingerprintingProtections);
    loader->setAdvancedPrivacyProtections(protections);
}

String referrerFor(const URL& top, const URL& url, const String& referrer)
{
    if (referrer.isEmpty())
        return referrer;
    URL from { referrer };
    if (areRegistrableDomainsEqual(from, url) || !isProtected(top))
        return referrer;
    return SecurityPolicy::referrerToOriginString(from);
}

void willSend(ResourceRequest& request)
{
    // (A page that is gone to is told of the one it was linked from, which
    // is the protected one.)
    String referrer = request.httpReferrer();
    bool isPage = request.isTopSite();
    if (!referrer.isEmpty()) {
        String told = referrerFor(isPage ? URL { referrer } : request.firstPartyForCookies(), request.url(), referrer);
        if (told != referrer)
            request.setHTTPReferrer(told);
    }
}

} // namespace MlxPrivacy

} // namespace WebCore

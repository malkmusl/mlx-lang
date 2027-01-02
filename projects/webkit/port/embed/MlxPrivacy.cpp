#include "config.h"
#include "port/embed/MlxPrivacy.h"

#include "AdvancedPrivacyProtections.h"
#include "Document.h"
#include "DocumentLoader.h"
#include "FrameLoader.h"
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

void willSend(const LocalFrame* frame, ResourceRequest& request)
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
    // A link made plain may lead to another site than WebCore asked about
    // (FrameLoader: the address is changed after): it is no site's own
    // request then.
    RefPtr loader = frame && isPage ? frame->loader().provisionalDocumentLoader() : nullptr;
    if (!loader || loader->isRequestFromClientOrUserInput())
        return;
    auto& requester = loader->triggeringAction().requester();
    if (requester && !RegistrableDomain { requester->topOrigin->data() }.matches(request.url()))
        request.setIsSameSite(false);
}

} // namespace MlxPrivacy

} // namespace WebCore

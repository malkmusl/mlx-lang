// What a page that is protected from being followed gets (Voyager's tracking
// blocker asks for it: projects/voyager/filter.h). The embedder says which
// pages are; what that means is the port's:
//
//   - other sites embedded in it keep what they store there apart from what
//     they store elsewhere: their cookies (isApart: port/mlx/cookies.mlx's
//     jar of the page's site) and their local storage (MlxStorage.cpp).
//     (Connections, both caches, session storage and databases are apart for
//     every page.);
//   - they are told the page's site, never its whole address (the Referer,
//     document.referrer), and that the user does not want to be followed
//     (Sec-GPC, navigator.globalPrivacyControl); an <a ping> is not sent;
//   - scripts see a screen as large as the page, and a canvas read back has a
//     little noise, the same for one site until Voyager ends.
//
// Asked on the main thread.
#pragma once

#include <wtf/Forward.h>

namespace WebCore {

class LocalFrame;
class ResourceRequest;

namespace MlxPrivacy {

// Whether the page at the address is protected (asked for http: and https:
// ones). Without an embedder's word none is.
WEBCORE_EXPORT void set(Function<bool(const URL& top)>&&);
bool isProtected(const URL& top);
// Whether the address is another site's than the page's, and the page
// protected: what it stores there is its own.
bool isApart(const URL& top, const URL&);

// A frame committed a document: the page's settings, when it is the main
// one.
void committed(LocalFrame&);
// A frame's request is sent, or sent on: what it says of where it comes from.
void willSend(const LocalFrame*, ResourceRequest&);
// The Referer for a request to the address on the page: REFERRER, or its
// site only.
String referrerFor(const URL& top, const URL&, const String& referrer);

} // namespace MlxPrivacy

} // namespace WebCore

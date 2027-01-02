// The network of the Mlx port's embedding (PORT.md, M6): http: and https:
// loads for the loader strategy (MlxPlatformStrategies.cpp), run by the
// Mlx side (port/mlx/http.mlx: std.http.engine, std.tls, the cookie jar,
// the HTTP cache), as many at once as WebCore asks for, over a few threads
// of the network's (the profile's work on a queue of its own, queue()),
// and delivered to WebCore's ResourceLoader on the main thread as
// WebKit2's WebResourceLoader delivers the network process's: redirects
// through ResourceLoader::willSendRequest (WebCore's policy, then the next
// request), then the response, the data and the end.
//
// The main thread takes what came in steps of some milliseconds, the most
// urgent load first, with its other work between them (MlxNetwork.cpp's
// Pump): scripts and style sheets when they are whole, images a few times
// a second, the rest as it comes. What it has not taken yet the server is
// not told to be read: a page that is busy holds its loads up, and not the
// other way round.
//
// Once a load is diverted (a frame's load turned into a download), its
// body goes to the download's receiver on a queue of the receiver's: the
// bytes are those of the one request WebCore made, POSTs and URLs good
// once included.
//
// The cookie jar is the Mlx side's: the client sends from it and takes
// Set-Cookie into it; document.cookie reaches it through the port's
// NetworkStorageSession, which the page's CookieJar gets from
// MlxNetwork::cookieJar() (PageConfiguration::cookieJar).
#pragma once

#include <span>
#include <wtf/CompletionHandler.h>
#include <wtf/Forward.h>
#include <wtf/Ref.h>
#include <wtf/ThreadSafeRefCounted.h>

namespace WTF {
class WorkQueue;
}

namespace WebCore {

class CookieJar;
class ResourceError;
class ResourceLoader;
class ResourceRequest;
class ResourceResponse;

class MlxNetwork {
public:
    // The thread the calls for the profile and the cookies run on.
    WEBCORE_EXPORT static WTF::WorkQueue& queue();

    // Whether the loader strategy loads the URL's scheme here (http:, https:).
    static bool handles(const URL&);

    // An http: or https: load of the loader, started now.
    static void load(ResourceLoader&);

    // A load run to its end on the calling thread (synchronous XHR):
    // redirects followed, the response and the data, or the error.
    // (BLOCKS is asked of each address it is sent on to.)
    static void loadSynchronously(const ResourceRequest&, ResourceError&, ResourceResponse&, Vector<uint8_t>& data, NOESCAPE const Function<bool(const URL&)>& blocks);

    // Where a body goes once a load is diverted, or a fetch's response
    // taken: each piece on a queue of the receiver's (false: stop, no more
    // is asked for), then its end on the main thread (all of it came: a
    // null error; STOPPED: receive asked to stop).
    class BodyReceiver : public ThreadSafeRefCounted<BodyReceiver> {
    public:
        virtual ~BodyReceiver() = default;
        virtual bool receive(std::span<const uint8_t>) = 0;
        virtual void finished(const ResourceError&, bool stopped) = 0;
    };

    // The body of the loader's response from now on goes to the receiver
    // (WebCore's convertMainResourceLoadToDownload: the frame's load turned
    // into a download, its bytes not asked for again); false when the
    // loader's body is no network one or was taken already.
    static bool divert(ResourceLoader&, Ref<BodyReceiver>&&);
    // The loader is gone (the loader strategy's remove): its request,
    // unless diverted, is taken back, wherever it is.
    static void loaderGone(ResourceLoader&);

    // The loader's is something the page shows now: it comes before what is
    // not (the loader strategy's prioritizeResourceLoads).
    static void prioritize(ResourceLoader&);

    // A connection for the requests to come to the URL's host, made for the
    // request's first party (<link rel=preconnect>).
    static void preconnect(const ResourceRequest&);

    // A request run with no loader (a download, a download resumed):
    // redirects followed (those the redirect handler, when there is one,
    // says yes to: another is an error), the response (or the error) given
    // to the handler on the main thread, then, when it answers true, the
    // body to the receiver.
    using ResponseHandler = Function<bool(const ResourceError&, const ResourceResponse&)>;
    using RedirectHandler = Function<bool(const ResourceRequest& next)>;
    static void fetch(const ResourceRequest&, ResponseHandler&&, Ref<BodyReceiver>&&, RedirectHandler&& = { });

    // The page's cookie jar over the Mlx side's (document.cookie).
    WEBCORE_EXPORT static Ref<CookieJar> cookieJar();
};

} // namespace WebCore

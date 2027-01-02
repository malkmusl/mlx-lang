// The network of the Mlx port's embedding (MlxNetwork.h).
#include "config.h"
#include "MlxNetwork.h"

#include "MlxContentFilter.h"
#include "MlxPrivacy.h"

#include "BlobRegistry.h"
#include "BlobRegistryImpl.h"
#include "CachedResource.h"
#include "CookieJar.h"
#include "DocumentLoader.h"
#include "FormData.h"
#include "HTTPHeaderMap.h"
#include "HTTPParsers.h"
#include "MIMESniffer.h"
#include "MIMETypeRegistry.h"
#include "NetworkLoadMetrics.h"
#include "NetworkStorageSession.h"
#include "RegistrableDomain.h"
#include "ResourceError.h"
#include "ResourceLoader.h"
#include "ResourceRequest.h"
#include "ResourceResponse.h"
#include "SharedBuffer.h"
#include "StorageSessionProvider.h"
#include "SubresourceLoader.h"
#include "port/MlxWebPort.h"
#include <algorithm>
#include <atomic>
#include <mutex>
#include <pal/SessionID.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wtf/Deque.h>
#include <wtf/FileSystem.h>
#include <wtf/HashMap.h>
#include <wtf/Lock.h>
#include <wtf/MonotonicTime.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RunLoop.h>
#include <wtf/SetForScope.h>
#include <wtf/Threading.h>
#include <wtf/WorkQueue.h>
#include <wtf/threads/BinarySemaphore.h>
#include <wtf/text/CString.h>
#include <wtf/text/MakeString.h>
#include <wtf/text/StringToIntegerConversion.h>

namespace WebCore {

// The errors of a load that has no response, in a domain of the port's.
static constexpr ASCIILiteral errorDomain = "org.mlx.network"_s;
// The most redirects a load follows (Fetch's limit).
static constexpr unsigned maximumRedirects = 20;
// So many of them have their addresses made plain (MlxPrivacy).
static constexpr unsigned redirectsMadePlain = 8;
// What the main thread takes of a body at once.
static constexpr size_t pieceSize = 256 * 1024;
// How long the main thread goes on with what the network gave before the
// rest of its work (input, timers, painting) has its turn.
static constexpr Seconds mainThreadTurn = 5_ms;
// How long an image's bytes are gathered before the page is given them.
static constexpr Seconds imageGathering = 500_ms;
// Up to here a body wanted whole is gathered; a longer one goes in pieces.
static constexpr size_t mostGathered = 16 * 1024 * 1024;
// A redirect's body is let come to its end, for its connection's sake,
// when it is no longer than this.
static constexpr size_t mostDiscarded = 64 * 1024;
// The urgency of what the page shows now (an image on the screen).
static constexpr uint32_t visibleUrgency = 2;

WorkQueue& MlxNetwork::queue()
{
    static NeverDestroyed<Ref<WorkQueue>> queue = WorkQueue::create("org.mlx.network"_s);
    return queue.get();
}

// The threads of the Mlx side's network (http.mlx): one that moves the
// bytes of every connection, and a few for names, handshakes and files,
// made by the Mlx side as it needs them.
static uint32_t makeNetworkThread(uint32_t kind)
{
    Thread::create(kind ? "org.mlx.network.work"_s : "org.mlx.network.wire"_s, [kind] {
        mlxweb_network_thread(kind);
    })->detach();
    return 1;
}

static void prepareThreads()
{
    static std::once_flag once;
    std::call_once(once, [] {
        mlxweb_network_threads(reinterpret_cast<const void*>(&makeNetworkThread));
    });
}

bool MlxNetwork::handles(const URL& url)
{
    return url.protocolIsInHTTPFamily();
}

namespace {

// What a request is, made on the thread that asks. (The Mlx side copies
// the texts, and reads the body till the end is told.)
struct Outgoing {
    CString method;
    CString url;
    CString headers;
    CString partition;
    // Whose cookies are meant ("": everybody's), and who asks.
    CString jar;
    uint32_t standing { 0 };
    Vector<uint8_t> body;
    bool hasBody { false };
    bool withCookies { true };
    uint32_t cacheMode { MLXWEB_CACHE_DEFAULT };
    // RFC 9218's: 0 comes first, 7 last; incremental ones share.
    uint32_t urgency { 3 };
    bool incremental { false };
};

// What the Mlx side answered.
struct Answer {
    uint32_t error { 0 };
    unsigned status { 0 };
    Vector<uint8_t> head;
    // The body's length (-1: not known).
    int64_t length { -1 };
    uint32_t source { MLXWEB_SOURCE_NETWORK };
    bool isHTTP2 { false };
    // Why there is no response, in the Mlx side's words (UTF-8:
    // "certificate: unknown authority (GTS Root R1)", "the host refused the
    // connection"), empty when it says no more.
    Vector<uint8_t> reason;

    void take(const mlxweb_http_head& from)
    {
        status = from.status;
        head = Vector<uint8_t>(std::span<const uint8_t>(reinterpret_cast<const uint8_t*>(from.text), from.textLength));
        length = from.length;
        source = from.source;
        isHTTP2 = from.http2;
    }

    void end(uint32_t why, const char* words)
    {
        error = why;
        if (words)
            reason = Vector<uint8_t>(std::span<const uint8_t>(reinterpret_cast<const uint8_t*>(words), strlen(words)));
    }
};

}

// The headers WebCore's request has that the client writes itself (the
// connection's, the body's length, the cookies of the jar). WebCore's
// User-Agent is sent: the Mlx side then leaves out its own.
static bool clientWritesHeader(const String& name)
{
    return equalLettersIgnoringASCIICase(name, "host"_s)
        || equalLettersIgnoringASCIICase(name, "connection"_s)
        || equalLettersIgnoringASCIICase(name, "content-length"_s)
        || equalLettersIgnoringASCIICase(name, "accept-encoding"_s)
        || equalLettersIgnoringASCIICase(name, "cookie"_s);
}

// The HTTP cache's mode of a request (the profile's cache on disk,
// port/mlx/httpcache.mlx), from WebCore's cache policy.
static uint32_t cacheModeFor(const ResourceRequest& request)
{
    switch (request.cachePolicy()) {
    case ResourceRequestCachePolicy::UseProtocolCachePolicy:
        return MLXWEB_CACHE_DEFAULT;
    case ResourceRequestCachePolicy::ReloadIgnoringCacheData:
        return MLXWEB_CACHE_RELOAD;
    case ResourceRequestCachePolicy::ReturnCacheDataElseLoad:
        return MLXWEB_CACHE_PREFER;
    case ResourceRequestCachePolicy::ReturnCacheDataDontLoad:
        return MLXWEB_CACHE_ONLY;
    case ResourceRequestCachePolicy::DoNotUseAnyCache:
        return MLXWEB_CACHE_BYPASS;
    case ResourceRequestCachePolicy::RefreshAnyCacheData:
        return MLXWEB_CACHE_REVALIDATE;
    }
    return MLXWEB_CACHE_DEFAULT;
}

// A request's body as it is sent: its bytes, the files' contents (a
// form's <input type=file>, a File in a FormData) read in, blobs resolved
// to theirs (BlobRegistryImpl).
static Vector<uint8_t> bodyBytes(FormData& formData)
{
    Ref resolved = formData.resolveBlobReferences(blobRegistry()->blobRegistryImpl());
    Vector<uint8_t> bytes;
    for (auto& element : resolved->elements()) {
        WTF::switchOn(element.data,
            [&](const Vector<uint8_t>& data) {
                bytes.append(data.span());
            },
            [&](const FormDataElement::EncodedFileData& file) {
                auto contents = FileSystem::readEntireFile(file.filename);
                if (!contents)
                    return;
                size_t start = std::min<size_t>(std::max<int64_t>(file.fileStart, 0), contents->size());
                size_t length = file.fileLength < 0 ? contents->size() - start : std::min<size_t>(file.fileLength, contents->size() - start);
                bytes.append(contents->subspan(start, length));
            },
            [&](const FormDataElement::EncodedBlobData&) { });
    }
    return bytes;
}

static Outgoing outgoingFor(const ResourceRequest& request)
{
    Outgoing outgoing;
    // (A load that is no page's, a download's for one, is its own.)
    const URL& top = request.firstPartyForCookies().isNull() ? request.url() : request.firstPartyForCookies();
    outgoing.cacheMode = cacheModeFor(request);
    String method = request.httpMethod();
    outgoing.method = (method.isEmpty() ? "GET"_s : method).utf8();
    outgoing.url = request.url().string().utf8();
    StringBuilder headers;
    for (auto& field : request.httpHeaderFields()) {
        if (clientWritesHeader(field.key))
            continue;
        // (A page that is gone to was told where from: MlxPrivacy::willSend.)
        if (!request.isTopSite() && equalLettersIgnoringASCIICase(field.key, "referer"_s))
            headers.append(field.key, ": "_s, MlxPrivacy::referrerFor(top, request.url(), field.value), "\r\n"_s);
        else
            headers.append(field.key, ": "_s, field.value, "\r\n"_s);
    }
    // (Here and not among the request's own, which a server of another site
    // would be asked about first.)
    if (MlxPrivacy::isProtected(top))
        headers.append("Sec-GPC: 1\r\n"_s);
    outgoing.headers = headers.toString().utf8();
    // (Requests made for two sites share no connection, by which a server
    // could tell that they come from one browser.)
    outgoing.partition = RegistrableDomain { top }.string().utf8();
    outgoing.withCookies = request.allowCookies();
    if (MlxPrivacy::isApart(top, request.url()))
        outgoing.jar = outgoing.partition;
    if (!request.isSameSiteUnspecified() && !request.isSameSite())
        outgoing.standing |= MLXWEB_CROSS_SITE;
    if (request.isTopSite())
        outgoing.standing |= MLXWEB_NAVIGATION;
    switch (request.priority()) {
    case ResourceLoadPriority::VeryHigh:
        outgoing.urgency = 0;
        break;
    case ResourceLoadPriority::High:
        outgoing.urgency = 1;
        break;
    case ResourceLoadPriority::Medium:
        outgoing.urgency = 3;
        break;
    case ResourceLoadPriority::Low:
        outgoing.urgency = 4;
        break;
    case ResourceLoadPriority::VeryLow:
        outgoing.urgency = 6;
        break;
    }
    if (RefPtr body = request.httpBody()) {
        outgoing.body = bodyBytes(*body);
        outgoing.hasBody = true;
    } else
        outgoing.hasBody = method == "POST"_s || method == "PUT"_s;
    return outgoing;
}

// Starts OUTGOING (its owner's, till the end is told) for a client, which
// hears on the network's threads, one call at a time: tookHead (false: no
// more is wanted), tookData, tookEnd. It is kept till tookEnd returned.
// The Mlx side's load, or 0 when none was started (nothing is told then).
template<typename Client> static size_t startExchange(Client& client, const Outgoing& outgoing)
{
    prepareThreads();
    auto onHead = +[](uintptr_t context, const mlxweb_http_head* head) -> uint32_t {
        return reinterpret_cast<Client*>(context)->tookHead(*head) ? 1 : 0;
    };
    auto onData = +[](uintptr_t context, const uint8_t* bytes, size_t length) {
        reinterpret_cast<Client*>(context)->tookData(std::span<const uint8_t>(bytes, length));
    };
    auto onEnd = +[](uintptr_t context, uint32_t error, const char* reason) {
        Ref client = adoptRef(*reinterpret_cast<Client*>(context));
        client->tookEnd(error, reason);
    };
    mlxweb_http_request request { };
    request.method = outgoing.method.data();
    request.url = outgoing.url.data();
    request.headers = outgoing.headers.data();
    request.partition = outgoing.partition.data();
    request.body = outgoing.body.span().data();
    request.bodyLength = outgoing.body.size();
    request.hasBody = outgoing.hasBody;
    request.cacheMode = outgoing.cacheMode;
    request.withCookies = outgoing.withCookies;
    request.urgency = outgoing.urgency;
    request.incremental = outgoing.incremental;
    request.standing = outgoing.standing;
    request.jar = outgoing.jar.data();
    request.context = reinterpret_cast<uintptr_t>(&client);
    request.onHead = reinterpret_cast<const void*>(onHead);
    request.onData = reinterpret_cast<const void*>(onData);
    request.onEnd = reinterpret_cast<const void*>(onEnd);
    client.ref();
    size_t load = mlxweb_http_start(&request);
    if (!load)
        client.deref();
    return load;
}

// The error of a load the Mlx side answered with ERROR: its words for it,
// then, after a colon, the Mlx side's reason when it gave one ("The secure
// connection failed: certificate: unknown authority (GTS Root R1)").
static ResourceError errorFor(const URL& url, uint32_t error, std::span<const uint8_t> reason = { })
{
    ASCIILiteral words = "The load failed"_s;
    switch (error) {
    case MLXWEB_HTTP_BAD_URL:
        words = "The URL is not one the network loads"_s;
        break;
    case MLXWEB_HTTP_CONNECT:
        words = "Could not connect to the server"_s;
        break;
    case MLXWEB_HTTP_TLS:
        words = reason.empty() ? "The secure connection failed (the server's certificate did not verify)"_s : "The secure connection failed"_s;
        break;
    case MLXWEB_HTTP_RECEIVE:
        words = "The connection ended before the response was whole"_s;
        break;
    case MLXWEB_HTTP_NOT_CACHED:
        words = "The response is not in the cache"_s;
        break;
    default:
        break;
    }
    if (reason.empty())
        return ResourceError(String(errorDomain), static_cast<int>(error), url, String(words));
    return ResourceError(String(errorDomain), static_cast<int>(error), url, makeString(words, ": "_s, String::fromUTF8(reason)));
}

// MLX_NETWORK_TRACE in the environment: each request and what came back,
// on standard error.
static bool networkTracing()
{
    static bool trace = getenv("MLX_NETWORK_TRACE");
    return trace;
}

// Bytes of a head as a string (a header's bytes are Latin-1).
static String latin1(std::span<const uint8_t> bytes)
{
    return String(std::span<const char>(reinterpret_cast<const char*>(bytes.data()), bytes.size()));
}

// A page's type from its first bytes, where the server names none or one
// that says nothing: the MIME Sniffing standard's rules for identifying
// an unknown MIME type (mimesniff.spec.whatwg.org, 7.1). SCRIPTABLE false
// (X-Content-Type-Options: nosniff): what could run a script is not
// guessed.
static constexpr size_t sniffLength = 1445;

static bool isWhitespaceByte(uint8_t byte) { return byte == '\t' || byte == '\n' || byte == '\f' || byte == '\r' || byte == ' '; }

static bool startsWithTag(std::span<const uint8_t> bytes, ASCIILiteral tag)
{
    if (bytes.size() <= tag.length())
        return false;
    for (size_t i = 0; i < tag.length(); ++i) {
        if (toASCIIUpper(bytes[i]) != static_cast<uint8_t>(tag.span()[i]))
            return false;
    }
    auto after = bytes[tag.length()];
    return after == ' ' || after == '>';
}

static bool startsWithBytes(std::span<const uint8_t> bytes, std::span<const char> pattern)
{
    if (bytes.size() < pattern.size())
        return false;
    for (size_t i = 0; i < pattern.size(); ++i) {
        if (bytes[i] != static_cast<uint8_t>(pattern[i]))
            return false;
    }
    return true;
}

static String sniffedType(std::span<const uint8_t> bytes, bool scriptable)
{
    if (bytes.size() > sniffLength)
        bytes = bytes.first(sniffLength);
    if (scriptable) {
        auto text = bytes;
        while (!text.empty() && isWhitespaceByte(text[0]))
            text = text.subspan(1);
        for (auto tag : { "<!DOCTYPE HTML"_s, "<HTML"_s, "<HEAD"_s, "<SCRIPT"_s, "<IFRAME"_s, "<H1"_s, "<DIV"_s, "<FONT"_s, "<TABLE"_s, "<A"_s, "<STYLE"_s, "<TITLE"_s, "<B"_s, "<BODY"_s, "<BR"_s, "<P"_s, "<!--"_s }) {
            if (startsWithTag(text, tag))
                return "text/html"_s;
        }
        if (startsWithBytes(text, std::span("<?xml", 5)))
            return "text/xml"_s;
        if (startsWithBytes(bytes, std::span("%PDF-", 5)))
            return "application/pdf"_s;
    }
    struct Pattern {
        std::span<const char> bytes;
        ASCIILiteral type;
    };
    static const Pattern patterns[] = {
        { std::span("%!PS-Adobe-", 11), "application/postscript"_s },
        { std::span("\xFE\xFF", 2), "text/plain"_s },
        { std::span("\xFF\xFE", 2), "text/plain"_s },
        { std::span("\xEF\xBB\xBF", 3), "text/plain"_s },
        { std::span("\0\0\1\0", 4), "image/x-icon"_s },
        { std::span("\0\0\2\0", 4), "image/x-icon"_s },
        { std::span("BM", 2), "image/bmp"_s },
        { std::span("GIF87a", 6), "image/gif"_s },
        { std::span("GIF89a", 6), "image/gif"_s },
        { std::span("\x89PNG\r\n\x1A\n", 8), "image/png"_s },
        { std::span("\xFF\xD8\xFF", 3), "image/jpeg"_s },
    };
    for (auto& pattern : patterns) {
        if (startsWithBytes(bytes, pattern.bytes))
            return pattern.type;
    }
    if (startsWithBytes(bytes, std::span("RIFF", 4)) && bytes.size() >= 14 && startsWithBytes(bytes.subspan(8), std::span("WEBPVP", 6)))
        return "image/webp"_s;
    if (auto media = MIMESniffer::getMIMETypeFromContent(bytes); !media.isEmpty())
        return media;
    if (startsWithBytes(bytes, std::span("\x1F\x8B\x08", 3)))
        return "application/gzip"_s;
    if (startsWithBytes(bytes, std::span("PK\3\4", 4)))
        return "application/zip"_s;
    if (startsWithBytes(bytes, std::span("Rar!\x1A\7\0", 7)))
        return "application/x-rar-compressed"_s;
    for (auto byte : bytes) {
        if (byte <= 0x08 || byte == 0x0B || (byte >= 0x0E && byte <= 0x1A) || (byte >= 0x1C && byte <= 0x1F))
            return "application/octet-stream"_s;
    }
    return "text/plain"_s;
}

// Whether the response's type is to be read from its bytes: the server
// gave none, or one of the three that say as much.
static bool hasUnknownType(const ResourceResponse& response)
{
    String type = extractMIMETypeFromMediaType(response.httpHeaderField(HTTPHeaderName::ContentType));
    return type.isEmpty() || equalLettersIgnoringASCIICase(type, "unknown/unknown"_s) || equalLettersIgnoringASCIICase(type, "application/unknown"_s) || type == "*/*"_s;
}

// The response of the answer's head, from URL.
static ResourceResponse responseFor(const URL& url, const Answer& answer)
{
    // The head's lines, "\r\n" apart: the status line ("HTTP/1.1 200 OK":
    // the phrase after the code), then "Name: value".
    auto bytes = answer.head.span();
    String statusText;
    String contentType;
    Vector<std::pair<String, String>> fields;
    size_t start = 0;
    bool first = true;
    while (start < bytes.size()) {
        size_t end = start;
        while (end < bytes.size() && bytes[end] != '\n')
            ++end;
        size_t lineEnd = end > start && bytes[end - 1] == '\r' ? end - 1 : end;
        auto line = bytes.subspan(start, lineEnd - start);
        start = end + 1;
        if (first) {
            first = false;
            size_t spaces = 0;
            for (size_t i = 0; i < line.size(); ++i) {
                if (line[i] == ' ' && ++spaces == 2) {
                    statusText = latin1(line.subspan(i + 1));
                    break;
                }
            }
            continue;
        }
        size_t colon = 0;
        while (colon < line.size() && line[colon] != ':')
            ++colon;
        if (colon == line.size())
            continue;
        size_t valueStart = colon + 1;
        while (valueStart < line.size() && (line[valueStart] == ' ' || line[valueStart] == '\t'))
            ++valueStart;
        size_t valueEnd = line.size();
        while (valueEnd > valueStart && (line[valueEnd - 1] == ' ' || line[valueEnd - 1] == '\t'))
            --valueEnd;
        String name = latin1(line.first(colon));
        String value = latin1(line.subspan(valueStart, valueEnd - valueStart));
        if (equalLettersIgnoringASCIICase(name, "content-type"_s))
            contentType = value;
        fields.append({ WTF::move(name), WTF::move(value) });
    }
    String mimeType = extractMIMETypeFromMediaType(contentType);
    if (mimeType.isEmpty())
        mimeType = MIMETypeRegistry::mimeTypeForPath(url.path().toString());
    if (mimeType.isEmpty())
        mimeType = "text/plain"_s;
    ResourceResponse response(URL { url }, WTF::move(mimeType), static_cast<long long>(answer.length), extractCharsetFromMediaType(contentType).toString());
    response.setHTTPStatusCode(answer.status);
    response.setHTTPStatusText(AtomString { statusText });
    response.setHTTPVersion(answer.isHTTP2 ? "HTTP/2"_s : "HTTP/1.1"_s);
    for (auto& field : fields)
        response.addHTTPHeaderField(field.first, field.second);
    if (networkTracing())
        fprintf(stderr, "network: %zu header fields, type %s, status text %s\n", fields.size(), contentType.utf8().data(), statusText.utf8().data());
    return response;
}

// Whether the loader's is a frame's page.
static bool isMainResource(ResourceLoader& loader)
{
    RefPtr documentLoader = loader.documentLoader();
    return documentLoader && documentLoader->mainResourceLoader() == &loader;
}

// The request a redirect leads to, or a null one when the response is no
// redirect. FRAME is the one whose page is asked for, when it is one.
static ResourceRequest redirected(const ResourceRequest& request, const ResourceResponse& response, LocalFrame* frame = nullptr)
{
    auto status = response.httpStatusCode();
    if (status != 301 && status != 302 && status != 303 && status != 307 && status != 308)
        return { };
    String location = response.httpHeaderField(HTTPHeaderName::Location);
    if (location.isEmpty())
        return { };
    URL next(request.url(), location);
    if (!next.isValid())
        return { };
    // (Before anybody is asked about the address: what is blocked, and whose
    // request it is, is the one's that is gone to.)
    if (frame)
        next = MlxPrivacy::plain(*frame, next, request.url());
    ResourceRequest nextRequest = request;
    nextRequest.setURL(WTF::move(next));
    // (A page of its own, and a download of a link's: its first party is
    // itself, wherever it is sent on to.)
    if (request.isTopSite())
        nextRequest.setFirstPartyForCookies(nextRequest.url());
    // 303 (and 301 and 302 after a POST) are followed by a GET without
    // the body.
    if ((status == 303 && request.httpMethod() != "HEAD"_s) || ((status == 301 || status == 302) && request.httpMethod() == "POST"_s)) {
        nextRequest.setHTTPMethod("GET"_s);
        nextRequest.setHTTPBody(nullptr);
        nextRequest.clearHTTPContentType();
    }
    // What was meant for one origin is not told another (the loaders set
    // the Origin and the Referer that are due then, as they do after
    // ResourceRequestBase::redirectedRequest, which drops the same).
    if (!protocolHostAndPortAreEqual(request.url(), nextRequest.url())) {
        nextRequest.clearHTTPAuthorization();
        nextRequest.clearHTTPOrigin();
    }
    // (Sent on to another site once, it is no site's own request any more:
    // as CachedResourceLoader has it for the loads it makes.)
    if (!areRegistrableDomainsEqual(request.url(), nextRequest.url()))
        nextRequest.setIsSameSite(false);
    if (!nextRequest.url().protocolIs("https"_s) && WTF::protocolIs(nextRequest.httpReferrer(), "https"_s))
        nextRequest.clearHTTPReferrer();
    return nextRequest;
}

// How a body is given to the page (WebKit2's network process gathers by
// the same kinds, its maximumBufferingTime): what the page can use only
// when it is whole goes when it is whole, an image twice a second at most,
// anything else as it comes.
enum class Gathering : uint8_t { None, Image, Whole };

static Gathering gatheringFor(ResourceLoader& loader)
{
    RefPtr subresourceLoader = dynamicDowncast<SubresourceLoader>(loader);
    auto* resource = subresourceLoader ? subresourceLoader->cachedResource() : nullptr;
    if (!resource)
        return Gathering::None;
    switch (resource->type()) {
    case CachedResource::Type::CSSStyleSheet:
    case CachedResource::Type::JSON:
    case CachedResource::Type::Script:
    case CachedResource::Type::FontResource:
    case CachedResource::Type::SVGFontResource:
#if ENABLE(APPLICATION_MANIFEST)
    case CachedResource::Type::ApplicationManifest:
#endif
        return Gathering::Whole;
    case CachedResource::Type::ImageResource:
        return Gathering::Image;
    default:
        return Gathering::None;
    }
}

class Transfer;

// The main thread's work with what the network gave: transfers that have
// something for it, the most urgent first, each a step at a time (a
// response, a piece of a body, an end), and after some milliseconds the
// rest of the main thread's work has its turn. However much comes at once,
// the page still answers and paints.
class Pump {
public:
    static Pump& singleton()
    {
        static NeverDestroyed<Pump> pump;
        return pump;
    }

    // Any thread: the transfer has something for the main thread.
    void ring(Transfer&);

private:
    static constexpr unsigned urgencies = 8;

    void run();
    void goOn();
    RefPtr<Transfer> takeFirst();

    Lock m_lock;
    Deque<Ref<Transfer>> m_waiting[urgencies] WTF_GUARDED_BY_LOCK(m_lock);
    bool m_isDispatched WTF_GUARDED_BY_LOCK(m_lock) { false };
};

// A request and its answer on their way. The answer comes on the network's
// threads (tookHead, tookData, tookEnd) and is kept here; the main thread
// (turn, called by the pump) gives it on: the response to the loader, or
// to a fetch's handler, then the body to the loader once it has taken the
// response (didReceiveResponse's completion), or to a receiver once the
// load is diverted (a download: convertMainResourceLoadToDownload), which
// has a queue of its own. What is not given on yet is not told the Mlx
// side as used, and so the server stops sending when much of it waits.
class Transfer final : public ThreadSafeRefCounted<Transfer, WTF::DestructionThread::Main> {
public:
    static void start(Ref<ResourceLoader>&&, const ResourceRequest&, unsigned redirects);
    static void start(MlxNetwork::ResponseHandler&&, Ref<MlxNetwork::BodyReceiver>&&, MlxNetwork::RedirectHandler&&, const ResourceRequest&, unsigned redirects);

    ~Transfer()
    {
        if (m_load)
            mlxweb_http_release(m_load);
    }

    // The network's threads.

    bool tookHead(const mlxweb_http_head& head)
    {
        {
            Locker locker { m_lock };
            if (m_isGivenUp)
                return false;
            m_answer.take(head);
            m_hasHead = true;
        }
        Pump::singleton().ring(*this);
        return true;
    }

    void tookData(std::span<const uint8_t> bytes)
    {
        bool isReady = false;
        {
            Locker locker { m_lock };
            if (m_isGivenUp) {
                mlxweb_http_consumed(m_load, bytes.size());
                return;
            }
            if (m_discards) {
                discard(bytes.size());
                return;
            }
            if (m_pieces.isEmpty() || m_pieces.last().size() + bytes.size() > pieceSize)
                m_pieces.append({ });
            m_pieces.last().append(bytes);
            m_waitingBytes += bytes.size();
            if (m_gathering == Gathering::Whole) {
                // (It is given at the end, and the end does not come when
                // the server waits for this side.)
                mlxweb_http_consumed(m_load, bytes.size());
                m_consumedAhead += bytes.size();
                if (m_waitingBytes > mostGathered)
                    m_gathering = Gathering::None;
            }
            if (m_receiver)
                drainSoon();
            else if (m_gathering == Gathering::Image && !m_isGatheringTimed && m_flows) {
                m_isGatheringTimed = true;
                RunLoop::mainSingleton().dispatchAfter(imageGathering, [transfer = Ref { *this }] {
                    transfer->gathered();
                });
            }
            isReady = isReadyLocked();
        }
        if (isReady)
            Pump::singleton().ring(*this);
    }

    void tookEnd(uint32_t error, const char* reason)
    {
        {
            Locker locker { m_lock };
            m_answer.end(error, reason);
            m_hasEnded = true;
            if (m_receiver)
                drainSoon();
        }
        Pump::singleton().ring(*this);
    }

    // The main thread.

    bool isReady()
    {
        Locker locker { m_lock };
        return isReadyLocked();
    }

    // Gives the next step on; false from a run loop inside of a step (a
    // script's alert()): the page is in the middle of taking it, and the
    // step's end looks whether there is more.
    bool turn()
    {
        if (m_isInTurn)
            return false;
        SetForScope isInTurn { m_isInTurn, true };
        bool hasHead;
        bool sniffs;
        bool isEnd = false;
        Vector<Vector<uint8_t>> pieces;
        {
            Locker locker { m_lock };
            if (!isReadyLocked())
                return true;
            hasHead = m_isHeadGiven;
            sniffs = m_sniffs;
            if (hasHead && !sniffs) {
                isEnd = m_pieces.isEmpty();
                if (!isEnd)
                    pieces = takePieces();
                else
                    m_isEndGiven = true;
            } else
                m_isHeadGiven = true;
        }
        if (!hasHead)
            giveHead();
        else if (sniffs)
            sniff();
        else if (isEnd)
            giveEnd();
        else
            givePieces(WTF::move(pieces));
        return true;
    }

    // The receiver takes the bytes from now on (those that came before
    // first); false when the loader took some already.
    bool divert(Ref<MlxNetwork::BodyReceiver>&& receiver)
    {
        Locker locker { m_lock };
        if (m_flows || m_receiver || m_isGivenUp)
            return false;
        m_receiver = WTF::move(receiver);
        m_receiverQueue = WorkQueue::create("org.mlx.network.body"_s);
        m_gathering = Gathering::None;
        m_sniffs = false;
        m_loader = nullptr;
        if (!m_pieces.isEmpty() || m_hasEnded)
            drainSoon();
        return true;
    }

    // The loader is gone (cancelled, finished): what is not diverted is
    // asked for no longer.
    void loaderGone()
    {
        m_loader = nullptr;
        Locker locker { m_lock };
        if (!m_receiver)
            giveUp();
    }

    void prioritize(uint32_t urgency)
    {
        if (urgency >= m_urgency)
            return;
        m_urgency = urgency;
        Locker locker { m_lock };
        if (m_load)
            mlxweb_http_prioritize(m_load, urgency, m_outgoing.incremental);
    }

    // (The pump's.)
    uint32_t urgency() const { return m_urgency; }
    bool m_isQueued { false };

private:
    Transfer(const ResourceRequest& request, unsigned redirects, Gathering gathering)
        : m_request(request)
        , m_redirects(redirects)
        , m_outgoing(outgoingFor(request))
        , m_urgency(m_outgoing.urgency)
        , m_gathering(gathering)
    {
        // (Of what is given in pieces, several may as well come together.)
        m_outgoing.incremental = gathering != Gathering::Whole;
    }

    void begin()
    {
        m_started = MonotonicTime::now();
        // (The Mlx side's threads ask for the load's handle under the lock.)
        Locker locker { m_lock };
        m_load = startExchange(*this, m_outgoing);
        if (m_load)
            return;
        m_answer.error = MLXWEB_HTTP_OTHER;
        m_hasEnded = true;
        Pump::singleton().ring(*this);
    }

    bool isReadyLocked() const WTF_REQUIRES_LOCK(m_lock)
    {
        if (m_isGivenUp || m_discards || m_receiver)
            return false;
        if (!m_isHeadGiven)
            return m_hasHead || m_hasEnded;
        if (m_sniffs)
            return m_hasEnded || m_waitingBytes >= sniffLength;
        if (!m_flows || m_isEndGiven)
            return false;
        if (m_hasEnded)
            return true;
        if (m_pieces.isEmpty() || m_gathering == Gathering::Whole)
            return false;
        return m_gathering == Gathering::None || m_isGathered || m_waitingBytes >= pieceSize;
    }

    // What of the body goes to the loader now: a piece, or, of one that is
    // gathered, all there is.
    Vector<Vector<uint8_t>> takePieces() WTF_REQUIRES_LOCK(m_lock)
    {
        Vector<Vector<uint8_t>> pieces;
        size_t size = 0;
        do {
            size += m_pieces.first().size();
            pieces.append(m_pieces.takeFirst());
        } while (m_gathering != Gathering::None && !m_pieces.isEmpty());
        m_waitingBytes -= size;
        m_isGathered = false;
        used(size);
        return pieces;
    }

    // (What was told as used when it came is not told again.)
    void used(size_t size) WTF_REQUIRES_LOCK(m_lock)
    {
        size_t ahead = std::min(m_consumedAhead, size);
        m_consumedAhead -= ahead;
        if (size > ahead && m_load)
            mlxweb_http_consumed(m_load, size - ahead);
    }

    void giveUp() WTF_REQUIRES_LOCK(m_lock)
    {
        m_isGivenUp = true;
        m_pieces.clear();
        m_waitingBytes = 0;
        if (m_load && !m_hasEnded)
            mlxweb_http_cancel(m_load);
    }

    // SIZE bytes of a redirect's body.
    void discard(size_t size) WTF_REQUIRES_LOCK(m_lock)
    {
        used(size);
        m_discardedBytes += size;
        if (m_discardedBytes > mostDiscarded)
            giveUp();
    }

    void discardBody()
    {
        Locker locker { m_lock };
        if (m_answer.length > static_cast<int64_t>(mostDiscarded)) {
            giveUp();
            return;
        }
        m_discards = true;
        size_t waiting = std::exchange(m_waitingBytes, 0);
        m_pieces.clear();
        discard(waiting);
    }

    // An image's bytes were gathered for long enough.
    void gathered()
    {
        {
            Locker locker { m_lock };
            m_isGatheringTimed = false;
            m_isGathered = !m_pieces.isEmpty();
            if (!m_isGathered)
                return;
        }
        Pump::singleton().ring(*this);
    }

    void giveHead()
    {
        // (The lock is free again: nothing changes the head once it is there.)
        Answer answer;
        {
            Locker locker { m_lock };
            answer = m_answer;
            // (An end that came after a head is its body's.)
            if (m_hasHead)
                answer.error = 0;
            else if (!answer.error)
                answer.error = MLXWEB_HTTP_OTHER;
            m_isHTTP2 = answer.isHTTP2;
        }
        RefPtr loader = m_loader;
        if (networkTracing())
            fprintf(stderr, "network: %s %s: %s %u (%lld bytes, %s, after %.0f ms)%s%s\n", m_request.httpMethod().utf8().data(), m_request.url().string().utf8().data(), answer.error ? "error" : "status", answer.error ? answer.error : answer.status, static_cast<long long>(answer.length), answer.isHTTP2 ? "HTTP/2" : "HTTP/1.1", (MonotonicTime::now() - m_started).milliseconds(), answer.source == MLXWEB_SOURCE_CACHE ? ", from the cache" : answer.source == MLXWEB_SOURCE_REVALIDATED ? ", from the cache after a 304" : "", loader && loader->reachedTerminalState() ? ", the load ended already" : "");
        if (!m_handler && (!loader || loader->reachedTerminalState())) {
            loaderGone();
            return;
        }
        if (answer.error) {
            fail(errorFor(m_request.url(), answer.error, answer.reason.span()));
            return;
        }
        auto response = responseFor(m_request.url(), answer);
        // (A page that is sent on and on may want back what was taken out of
        // its address: it gets it then.)
        RefPtr frame = loader && isMainResource(*loader) && m_redirects < redirectsMadePlain ? loader->frame() : nullptr;
        if (auto next = redirected(m_request, response, frame.get()); !next.isNull()) {
            discardBody();
            redirect(WTF::move(next), WTF::move(response));
            return;
        }
        if (m_handler) {
            auto handler = std::exchange(m_handler, nullptr);
            Ref receiver = m_handlerReceiver.releaseNonNull();
            if (!handler({ }, response) || !divert(WTF::move(receiver))) {
                Locker locker { m_lock };
                giveUp();
            }
            return;
        }
        if (isMainResource(*loader)) {
            // A type of the page's own waits for its first bytes, and so does a
            // body of no known length that would be downloaded for its type: a
            // page with nothing in it is an empty one, not a file of 0 bytes.
            bool unknown = hasUnknownType(response);
            bool shown = response.isAttachment() || MIMETypeRegistry::canShowMIMEType(response.mimeType());
            auto length = response.expectedContentLength();
            if (!length && !response.isAttachment())
                response.setMimeType("text/plain"_s);
            else if (unknown || (length < 0 && !shown)) {
                m_response = WTF::move(response);
                m_hasUnknownType = unknown;
                Locker locker { m_lock };
                m_sniffs = true;
                return;
            }
        }
        respond(WTF::move(response));
    }

    // The body's first bytes are there (or all of it): its type by them.
    void sniff()
    {
        Vector<uint8_t> head;
        {
            Locker locker { m_lock };
            m_sniffs = false;
            for (auto& piece : m_pieces) {
                head.append(piece.span().first(std::min(piece.size(), sniffLength - head.size())));
                if (head.size() == sniffLength)
                    break;
            }
        }
        auto response = std::exchange(m_response, { });
        if (!m_loader || m_loader->reachedTerminalState())
            return;
        bool scriptable = parseContentTypeOptionsHeader(response.httpHeaderField(HTTPHeaderName::XContentTypeOptions)) != ContentTypeOptionsDisposition::Nosniff;
        if (m_hasUnknownType || head.isEmpty())
            response.setMimeType(sniffedType(head.span(), scriptable));
        if (networkTracing())
            fprintf(stderr, "network: %s: %s by its first %zu bytes\n", response.url().string().utf8().data(), response.mimeType().utf8().data(), head.size());
        respond(WTF::move(response));
    }

    // The response to the loader, its body as the loader takes it, or a
    // download diverts it (MlxNetwork::divert) while the response's policy
    // is decided.
    void respond(ResourceResponse&& response)
    {
        Ref loader = *m_loader;
        loader->didReceiveResponse(WTF::move(response), [transfer = Ref { *this }, loader]() mutable {
            if (!loader->reachedTerminalState())
                transfer->flow();
        });
    }

    // The loader takes the bytes from now on.
    void flow()
    {
        {
            Locker locker { m_lock };
            if (m_receiver || m_isGivenUp)
                return;
            m_flows = true;
            // (What came while the response was looked at waited enough.)
            m_isGathered = !m_pieces.isEmpty();
        }
        Pump::singleton().ring(*this);
    }

    void redirect(ResourceRequest&& next, ResourceResponse&& response)
    {
        if (m_redirects >= maximumRedirects) {
            fail(ResourceError(String(errorDomain), 6, m_request.url(), "Too many redirects"_s));
            return;
        }
        if (m_handler) {
            if (m_redirectHandler && !m_redirectHandler(next)) {
                fail(ResourceError(String(errorDomain), 6, m_request.url(), "The redirect may not be followed"_s));
                return;
            }
            start(std::exchange(m_handler, nullptr), m_handlerReceiver.releaseNonNull(), std::exchange(m_redirectHandler, nullptr), next, m_redirects + 1);
            return;
        }
        Ref loader = *m_loader;
        if (MlxContentFilter::blocks(loader, next.url())) {
            m_loader = nullptr;
            MlxContentFilter::fail(loader, next.url());
            return;
        }
        // (WebCore has a site's http: and https: pages for two sites, where
        // cookies have them for one, as redirected does: a page asked for by
        // http: and sent on to https: would not get its strict ones.)
        bool isSameSite = !next.isSameSiteUnspecified() && next.isSameSite();
        loader->willSendRequest(WTF::move(next), response, [loader, isSameSite, redirects = m_redirects](ResourceRequest&& request) mutable {
            if (request.isNull() || loader->reachedTerminalState())
                return;
            if (isSameSite && !request.isSameSite()) {
                request.setIsSameSite(true);
                // (Loaded again, it is asked for as its loader has it.)
                if (isMainResource(loader))
                    protect(loader->documentLoader())->request().setIsSameSite(true);
            }
            start(WTF::move(loader), request, redirects + 1);
        });
    }

    void givePieces(Vector<Vector<uint8_t>>&& pieces)
    {
        RefPtr loader = m_loader;
        if (!loader || loader->reachedTerminalState()) {
            loaderGone();
            return;
        }
        if (m_request.httpMethod() == "HEAD"_s)
            return;
        if (pieces.size() == 1) {
            Ref data = SharedBuffer::create(WTF::move(pieces.first()));
            loader->didReceiveBuffer(data, data->size(), DataPayloadBytes);
            return;
        }
        SharedBufferBuilder builder;
        for (auto& piece : pieces)
            builder.append(WTF::move(piece));
        Ref data = builder.takeBuffer();
        loader->didReceiveBuffer(data, data->size(), DataPayloadBytes);
    }

    void giveEnd()
    {
        RefPtr loader = m_loader;
        if (!loader || loader->reachedTerminalState())
            return;
        uint32_t error;
        {
            Locker locker { m_lock };
            error = m_answer.error;
        }
        if (error) {
            fail(ResourceError(String(errorDomain), MLXWEB_HTTP_RECEIVE, m_request.url(), "The connection ended before the response was whole"_s));
            return;
        }
        NetworkLoadMetrics metrics;
        metrics.protocol = m_isHTTP2 ? "h2"_s : "http/1.1"_s;
        loader->didFinishLoading(metrics);
    }

    void fail(ResourceError&& error)
    {
        if (m_handler) {
            m_handlerReceiver = nullptr;
            std::exchange(m_handler, nullptr)(error, { });
        } else if (RefPtr loader = m_loader)
            loader->didFail(error);
    }

    // The receiver's queue takes what waits, one piece after the other.
    void drainSoon() WTF_REQUIRES_LOCK(m_lock)
    {
        if (m_isDraining)
            return;
        m_isDraining = true;
        m_receiverQueue->dispatch([transfer = Ref { *this }] {
            transfer->drain();
        });
    }

    void drain()
    {
        while (true) {
            RefPtr<MlxNetwork::BodyReceiver> receiver;
            Vector<uint8_t> piece;
            {
                Locker locker { m_lock };
                if (m_isEndGiven || (m_pieces.isEmpty() && !m_hasEnded)) {
                    m_isDraining = false;
                    return;
                }
                if (m_pieces.isEmpty()) {
                    m_isEndGiven = true;
                    break;
                }
                receiver = m_receiver;
                piece = m_pieces.takeFirst();
                m_waitingBytes -= piece.size();
            }
            bool goesOn = receiver->receive(piece.span());
            Locker locker { m_lock };
            used(piece.size());
            if (!goesOn) {
                m_isStopped = true;
                m_isEndGiven = true;
                giveUp();
                break;
            }
        }
        RunLoop::mainSingleton().dispatch([transfer = Ref { *this }] {
            transfer->finishReceiver();
        });
    }

    void finishReceiver()
    {
        RefPtr<MlxNetwork::BodyReceiver> receiver;
        bool failed;
        bool stopped;
        {
            Locker locker { m_lock };
            receiver = std::exchange(m_receiver, nullptr);
            m_receiverQueue = nullptr;
            stopped = m_isStopped;
            failed = !stopped && m_answer.error;
            m_isGivenUp = true;
        }
        if (failed)
            receiver->finished(ResourceError(String(errorDomain), MLXWEB_HTTP_RECEIVE, m_request.url(), "The connection ended before the download was whole"_s), false);
        else
            receiver->finished({ }, stopped);
    }

    // The main thread's.
    const ResourceRequest m_request;
    const unsigned m_redirects;
    RefPtr<ResourceLoader> m_loader;
    // (Of a fetch, till its response is there.)
    MlxNetwork::ResponseHandler m_handler;
    MlxNetwork::RedirectHandler m_redirectHandler;
    RefPtr<MlxNetwork::BodyReceiver> m_handlerReceiver;
    ResourceResponse m_response;
    MonotonicTime m_started;
    bool m_hasUnknownType { false };
    bool m_isHTTP2 { false };
    bool m_isInTurn { false };

    Outgoing m_outgoing;
    std::atomic<uint32_t> m_urgency;

    Lock m_lock;
    // The Mlx side's load, the transfer's to release.
    size_t m_load WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    // What came, and what of it was given on.
    Answer m_answer WTF_GUARDED_BY_LOCK(m_lock);
    Deque<Vector<uint8_t>> m_pieces WTF_GUARDED_BY_LOCK(m_lock);
    size_t m_waitingBytes WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    size_t m_consumedAhead WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    size_t m_discardedBytes WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    RefPtr<MlxNetwork::BodyReceiver> m_receiver WTF_GUARDED_BY_LOCK(m_lock);
    RefPtr<WorkQueue> m_receiverQueue WTF_GUARDED_BY_LOCK(m_lock);
    Gathering m_gathering WTF_GUARDED_BY_LOCK(m_lock) { Gathering::None };
    bool m_isGatheringTimed WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_isGathered WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_hasHead WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_isHeadGiven WTF_GUARDED_BY_LOCK(m_lock) { false };
    // The response waits for the body's first bytes.
    bool m_sniffs WTF_GUARDED_BY_LOCK(m_lock) { false };
    // The loader took the response: the body flows to it.
    bool m_flows WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_hasEnded WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_isEndGiven WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_discards WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_isDraining WTF_GUARDED_BY_LOCK(m_lock) { false };
    // The receiver asked to stop.
    bool m_isStopped WTF_GUARDED_BY_LOCK(m_lock) { false };
    // Nobody wants more of it.
    bool m_isGivenUp WTF_GUARDED_BY_LOCK(m_lock) { false };
};

void Pump::ring(Transfer& transfer)
{
    {
        Locker locker { m_lock };
        if (transfer.m_isQueued)
            return;
        transfer.m_isQueued = true;
        m_waiting[std::min(transfer.urgency(), urgencies - 1)].append(transfer);
    }
    goOn();
}

// A run comes, if one is wanted and none is on its way.
void Pump::goOn()
{
    {
        Locker locker { m_lock };
        if (m_isDispatched || std::ranges::all_of(m_waiting, [](auto& waiting) { return waiting.isEmpty(); }))
            return;
        m_isDispatched = true;
    }
    RunLoop::mainSingleton().dispatch([] {
        singleton().run();
    });
}

RefPtr<Transfer> Pump::takeFirst()
{
    Locker locker { m_lock };
    for (auto& waiting : m_waiting) {
        if (waiting.isEmpty())
            continue;
        Ref transfer = waiting.takeFirst();
        transfer->m_isQueued = false;
        return transfer;
    }
    return nullptr;
}

void Pump::run()
{
    auto until = MonotonicTime::now() + mainThreadTurn;
    // (What rings from now on has a run of its own coming, one a run loop
    // inside of a step gets to, too; the loop below may take it first.)
    {
        Locker locker { m_lock };
        m_isDispatched = false;
    }
    do {
        auto transfer = takeFirst();
        if (!transfer)
            return;
        if (transfer->turn() && transfer->isReady())
            ring(*transfer);
    } while (MonotonicTime::now() < until);
    // (Those that still wait may be the last there are: nothing else rings.)
    goOn();
}

// The loads on their way, by loader (the main thread's).
static HashMap<ResourceLoader*, Ref<Transfer>>& transfers()
{
    static NeverDestroyed<HashMap<ResourceLoader*, Ref<Transfer>>> transfers;
    return transfers;
}

void Transfer::start(Ref<ResourceLoader>&& loader, const ResourceRequest& request, unsigned redirects)
{
    Ref transfer = adoptRef(*new Transfer(request, redirects, gatheringFor(loader)));
    transfers().set(loader.ptr(), transfer.copyRef());
    transfer->m_loader = WTF::move(loader);
    transfer->begin();
}

void Transfer::start(MlxNetwork::ResponseHandler&& handler, Ref<MlxNetwork::BodyReceiver>&& receiver, MlxNetwork::RedirectHandler&& redirectHandler, const ResourceRequest& request, unsigned redirects)
{
    Ref transfer = adoptRef(*new Transfer(request, redirects, Gathering::None));
    transfer->m_handler = WTF::move(handler);
    transfer->m_redirectHandler = WTF::move(redirectHandler);
    transfer->m_handlerReceiver = WTF::move(receiver);
    transfer->begin();
}

void MlxNetwork::load(ResourceLoader& loader)
{
    Transfer::start(Ref { loader }, loader.request(), 0);
}

bool MlxNetwork::divert(ResourceLoader& loader, Ref<BodyReceiver>&& receiver)
{
    auto transfer = transfers().take(&loader);
    if (!transfer)
        return false;
    return transfer->divert(WTF::move(receiver));
}

void MlxNetwork::loaderGone(ResourceLoader& loader)
{
    if (auto transfer = transfers().take(&loader))
        transfer->loaderGone();
}

void MlxNetwork::prioritize(ResourceLoader& loader)
{
    if (auto transfer = transfers().get(&loader))
        transfer->prioritize(visibleUrgency);
}

void MlxNetwork::preconnect(const ResourceRequest& request)
{
    prepareThreads();
    mlxweb_http_preconnect(request.url().string().utf8().data(), RegistrableDomain { request.firstPartyForCookies() }.string().utf8().data());
}

void MlxNetwork::fetch(const ResourceRequest& request, ResponseHandler&& handler, Ref<BodyReceiver>&& receiver, RedirectHandler&& redirectHandler)
{
    Transfer::start(WTF::move(handler), WTF::move(receiver), WTF::move(redirectHandler), request, 0);
}

namespace {

// An answer a thread waits for (a synchronous load), whole.
class Awaited final : public ThreadSafeRefCounted<Awaited> {
public:
    static Ref<Awaited> create() { return adoptRef(*new Awaited); }

    ~Awaited()
    {
        if (m_load)
            mlxweb_http_release(m_load);
    }

    // Waits for all of it.
    void run(const Outgoing& outgoing)
    {
        {
            Locker locker { m_lock };
            m_load = startExchange(*this, outgoing);
            if (!m_load) {
                answer.error = MLXWEB_HTTP_OTHER;
                return;
            }
        }
        m_ended.wait();
    }

    bool tookHead(const mlxweb_http_head& head)
    {
        answer.take(head);
        return true;
    }

    void tookData(std::span<const uint8_t> bytes)
    {
        body.append(bytes);
        Locker locker { m_lock };
        mlxweb_http_consumed(m_load, bytes.size());
    }

    void tookEnd(uint32_t error, const char* reason)
    {
        answer.end(error, reason);
        m_ended.signal();
    }

    // (The waiting thread's once run returned.)
    Answer answer;
    Vector<uint8_t> body;

private:
    Awaited() = default;

    Lock m_lock;
    size_t m_load WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    BinarySemaphore m_ended;
};

}

void MlxNetwork::loadSynchronously(const ResourceRequest& original, ResourceError& error, ResourceResponse& response, Vector<uint8_t>& data, NOESCAPE const Function<bool(const URL&)>& blocks)
{
    ResourceRequest request = original;
    for (unsigned redirects = 0; ; ++redirects) {
        auto outgoing = outgoingFor(request);
        // (The page's thread waits for it.)
        outgoing.urgency = 0;
        Ref awaited = Awaited::create();
        awaited->run(outgoing);
        auto& answer = awaited->answer;
        if (answer.error) {
            error = errorFor(request.url(), answer.error, answer.reason.span());
            return;
        }
        if (answer.length < 0)
            answer.length = awaited->body.size();
        response = responseFor(request.url(), answer);
        auto next = redirected(request, response);
        if (next.isNull()) {
            data = WTF::move(awaited->body);
            return;
        }
        if (redirects >= maximumRedirects) {
            error = ResourceError(String(errorDomain), 6, request.url(), "Too many redirects"_s);
            return;
        }
        if (blocks(next.url())) {
            error = MlxContentFilter::blockedError(next.url());
            return;
        }
        request = WTF::move(next);
    }
}

namespace {

// The page's storage session: the port's NetworkStorageSession (cookies
// over the Mlx side's jar, NetworkStorageSessionMlx.cpp).
class MlxStorageSessionProvider final : public StorageSessionProvider {
public:
    NetworkStorageSession* storageSession() const final
    {
        static NeverDestroyed<std::unique_ptr<NetworkStorageSession>> session = makeUnique<NetworkStorageSession>(PAL::SessionID::defaultSessionID(), nullptr);
        return session.get().get();
    }
};

}

Ref<CookieJar> MlxNetwork::cookieJar()
{
    return CookieJar::create(adoptRef(*new MlxStorageSessionProvider));
}

} // namespace WebCore

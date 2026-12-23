// The network of the Mlx port's embedding (MlxNetwork.h).
#include "config.h"
#include "MlxNetwork.h"

#include "BlobRegistry.h"
#include "BlobRegistryImpl.h"
#include "CookieJar.h"
#include "DocumentLoader.h"
#include "FormData.h"
#include "HTTPHeaderMap.h"
#include "HTTPParsers.h"
#include "MIMESniffer.h"
#include "MIMETypeRegistry.h"
#include "NetworkLoadMetrics.h"
#include "NetworkStorageSession.h"
#include "ResourceError.h"
#include "ResourceLoader.h"
#include "ResourceRequest.h"
#include "ResourceResponse.h"
#include "SharedBuffer.h"
#include "StorageSessionProvider.h"
#include "SubresourceLoader.h"
#include "port/MlxWebPort.h"
#include <pal/SessionID.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wtf/FileSystem.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/HashMap.h>
#include <wtf/Lock.h>
#include <wtf/RunLoop.h>
#include <wtf/Threading.h>
#include <wtf/WorkQueue.h>
#include <wtf/threads/BinarySemaphore.h>
#include <atomic>
#include <wtf/text/CString.h>
#include <wtf/text/MakeString.h>
#include <wtf/text/StringToIntegerConversion.h>

namespace WebCore {

// The errors of a load that has no response, in a domain of the port's.
static constexpr ASCIILiteral errorDomain = "org.mlx.network"_s;
// The most redirects a load follows (Fetch's limit).
static constexpr unsigned maximumRedirects = 20;

WorkQueue& MlxNetwork::queue()
{
    static NeverDestroyed<Ref<WorkQueue>> queue = WorkQueue::create("org.mlx.network"_s);
    return queue.get();
}

// The queues requests run on, several at once (WTF's generic
// ConcurrentWorkQueue is one thread): as many as the Mlx side's sessions
// (http.mlx's SESSIONS), each request on the one with the fewest waiting.
// A request holds its queue's thread only till its head is in; a long
// body is read on a thread of its own.
static constexpr unsigned requestQueueCount = 6;

namespace {
struct RequestQueue {
    RefPtr<WorkQueue> queue;
    std::atomic<unsigned> pending { 0 };
};
}

static RequestQueue* requestQueues()
{
    static RequestQueue* queues = [] {
        static constexpr ASCIILiteral names[requestQueueCount] = { "org.mlx.network.1"_s, "org.mlx.network.2"_s, "org.mlx.network.3"_s, "org.mlx.network.4"_s, "org.mlx.network.5"_s, "org.mlx.network.6"_s };
        auto* made = new RequestQueue[requestQueueCount];
        for (unsigned i = 0; i < requestQueueCount; ++i)
            made[i].queue = WorkQueue::create(names[i]);
        return made;
    }();
    return queues;
}

static void dispatchRequest(Function<void()>&& function)
{
    auto* queues = requestQueues();
    unsigned chosen = 0;
    for (unsigned i = 1; i < requestQueueCount; ++i) {
        if (queues[i].pending.load() < queues[chosen].pending.load())
            chosen = i;
    }
    auto& entry = queues[chosen];
    ++entry.pending;
    entry.queue->dispatch([&entry, function = WTF::move(function)]() mutable {
        function();
        --entry.pending;
    });
}

static void dispatchRequestSync(Function<void()>&& function)
{
    BinarySemaphore semaphore;
    dispatchRequest([&semaphore, function = WTF::move(function)]() mutable {
        function();
        semaphore.signal();
    });
    semaphore.wait();
}

bool MlxNetwork::handles(const URL& url)
{
    return url.protocolIsInHTTPFamily();
}

namespace {

// What a request is, made on the main thread for the network queue.
struct Outgoing {
    CString method;
    CString url;
    CString headers;
    Vector<uint8_t> body;
    bool hasBody { false };
    uint32_t cacheMode { MLXWEB_CACHE_DEFAULT };
    // A request whose long body is read as it comes (the loads of
    // frames, downloads), on a thread of its own.
    bool streamed { false };
};

// What the Mlx side answered, for the main thread.
struct Answer {
    uint32_t error { MLXWEB_HTTP_OTHER };
    unsigned status { 0 };
    Vector<uint8_t> head;
    Vector<uint8_t> body;
    uint32_t source { MLXWEB_SOURCE_NETWORK };
    // The Mlx side's answer when its body is still on its connection
    // (streamed: read by a Transfer), and the length the head gave it
    // (-1: none).
    uintptr_t stream { 0 };
    int64_t streamLength { -1 };
    // Why there is no response, in the Mlx side's words (UTF-8;
    // mlxweb_http_reason: "certificate: unknown authority (GTS Root R1)",
    // "the host refused the connection"), empty when it says no more.
    Vector<uint8_t> reason;
};

}

// The headers WebCore's request has that the client writes itself (the
// connection's, the body's length, the cookies of the jar). WebCore's
// User-Agent is sent: std.http's client then leaves out its own.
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
    outgoing.cacheMode = cacheModeFor(request);
    String method = request.httpMethod();
    outgoing.method = (method.isEmpty() ? "GET"_s : method).utf8();
    outgoing.url = request.url().string().utf8();
    StringBuilder headers;
    for (auto& field : request.httpHeaderFields()) {
        if (clientWritesHeader(field.key))
            continue;
        headers.append(field.key, ": "_s, field.value, "\r\n"_s);
    }
    outgoing.headers = headers.toString().utf8();
    if (RefPtr body = request.httpBody()) {
        outgoing.body = bodyBytes(*body);
        outgoing.hasBody = true;
    } else
        outgoing.hasBody = method == "POST"_s || method == "PUT"_s;
    return outgoing;
}

// Runs a request on the calling thread (the network queue). A streamed
// one's long body stays with the Mlx side's answer (answer.stream).
static Answer run(const Outgoing& outgoing)
{
    Answer answer;
    auto request = outgoing.streamed ? mlxweb_http_request_streamed : mlxweb_http_request;
    size_t handle = request(outgoing.method.data(), outgoing.url.data(), outgoing.headers.data(), outgoing.body.span().data(), outgoing.body.size(), outgoing.hasBody ? 1 : 0, outgoing.cacheMode);
    if (!handle)
        return answer;
    answer.error = mlxweb_http_error(handle);
    if (auto* reason = mlxweb_http_reason(handle))
        answer.reason.append(std::span<const uint8_t>(reinterpret_cast<const uint8_t*>(reason), strlen(reason)));
    answer.status = mlxweb_http_status(handle);
    answer.source = mlxweb_http_source(handle);
    if (auto* head = mlxweb_http_head(handle))
        answer.head.append(std::span<const uint8_t>(reinterpret_cast<const uint8_t*>(head), mlxweb_http_head_length(handle)));
    if (auto* body = mlxweb_http_body(handle))
        answer.body.append(std::span<const uint8_t>(body, mlxweb_http_body_length(handle)));
    if (!answer.error && mlxweb_http_has_stream(handle)) {
        answer.stream = handle;
        answer.streamLength = mlxweb_http_stream_length(handle);
        return answer;
    }
    mlxweb_http_release(handle);
    return answer;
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
    long long length = answer.stream ? static_cast<long long>(answer.streamLength) : static_cast<long long>(answer.body.size());
    ResourceResponse response(URL { url }, WTF::move(mimeType), length, extractCharsetFromMediaType(contentType).toString());
    response.setHTTPStatusCode(answer.status);
    response.setHTTPStatusText(AtomString { statusText });
    response.setHTTPVersion("HTTP/1.1"_s);
    for (auto& field : fields)
        response.addHTTPHeaderField(field.first, field.second);
    if (networkTracing())
        fprintf(stderr, "network: %zu header fields, type %s, status text %s\n", fields.size(), contentType.utf8().data(), statusText.utf8().data());
    return response;
}

// The request a redirect leads to, or a null one when the response is no
// redirect.
static ResourceRequest redirected(const ResourceRequest& request, const ResourceResponse& response)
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
    ResourceRequest nextRequest = request;
    nextRequest.setURL(WTF::move(next));
    // 303 (and 301 and 302 after a POST) are followed by a GET without
    // the body.
    if ((status == 303 && request.httpMethod() != "HEAD"_s) || ((status == 301 || status == 302) && request.httpMethod() == "POST"_s)) {
        nextRequest.setHTTPMethod("GET"_s);
        nextRequest.setHTTPBody(nullptr);
        nextRequest.clearHTTPContentType();
    }
    return nextRequest;
}

// A response's body on its way: the bytes that came (a whole body, or
// the pieces a streamed one's thread has read) go to the loader once its
// response is taken (didReceiveResponse's completion), or to a receiver
// once the load is diverted (a download: convertMainResourceLoadToDownload),
// and the bytes that came before either wait. The thread reading a
// streamed body (readBody) gives each piece to take(); the end comes to
// the main thread (ended).
class Transfer : public ThreadSafeRefCounted<Transfer> {
public:
    static Ref<Transfer> create(ResourceLoader* loader) { return adoptRef(*new Transfer(loader)); }

    // The reading thread's (or a whole body's): false stops the read.
    // (A receiver gets its pieces under the lock: those that came before
    // it, which divert gives it, first.)
    bool take(std::span<const uint8_t> bytes)
    {
        Locker locker { m_lock };
        if (m_stopped)
            return false;
        if (m_receiver) {
            if (!m_receiver->receive(bytes)) {
                m_stopped = true;
                return false;
            }
            return true;
        }
        if (!m_toLoader) {
            m_pending.append(bytes);
            if (m_wantsHead && m_pending.size() >= sniffLength) {
                m_wantsHead = false;
                RunLoop::mainSingleton().dispatch([transfer = Ref { *this }] {
                    transfer->sniff();
                });
            }
            return true;
        }
        RunLoop::mainSingleton().dispatch([transfer = Ref { *this }, piece = Vector<uint8_t>(bytes)]() mutable {
            transfer->deliverToLoader(WTF::move(piece));
        });
        return true;
    }

    // Main thread, before the body is fed: SNIFFER hears the body's first
    // bytes once there are enough of them to tell a type by, or once the
    // body has ended, and takes the loader's response from there.
    using Sniffer = Function<void(Transfer&, std::span<const uint8_t>)>;
    void setSniffer(Sniffer&& sniffer)
    {
        m_sniffer = WTF::move(sniffer);
        Locker locker { m_lock };
        m_wantsHead = true;
    }

    // Main thread: the loader takes the bytes from now on.
    void startLoader()
    {
        Vector<uint8_t> pending;
        {
            Locker locker { m_lock };
            if (m_receiver || m_stopped)
                return;
            m_toLoader = true;
            pending = std::exchange(m_pending, { });
        }
        if (!pending.isEmpty())
            deliverToLoader(WTF::move(pending));
        if (m_ended)
            finishLoader();
    }

    // Main thread: the receiver takes the bytes from now on (those that
    // came before first); false when the loader took some already.
    bool divert(Ref<MlxNetwork::BodyReceiver>&& receiver)
    {
        {
            Locker locker { m_lock };
            if (m_toLoader || m_receiver || m_stopped)
                return false;
            m_receiver = receiver.copyRef();
            if (!m_pending.isEmpty() && !receiver->receive(m_pending.span()))
                m_stopped = true;
            m_pending = { };
        }
        m_loader = nullptr;
        if (m_ended)
            finishReceiver();
        return true;
    }

    // Main thread: the body's end (READ: what streamRead answered, 0 all
    // came, 1 stopped, 2 failed).
    void ended(uint32_t read)
    {
        m_ended = true;
        m_read = read;
        if (m_sniffer) {
            // (Its response first; what takes the body then sees that all
            // came.)
            sniff();
            return;
        }
        RefPtr<MlxNetwork::BodyReceiver> receiver;
        bool toLoader;
        {
            Locker locker { m_lock };
            receiver = m_receiver;
            toLoader = m_toLoader;
        }
        if (receiver)
            finishReceiver();
        else if (toLoader)
            finishLoader();
        // (Neither yet: whichever comes finishes.)
    }

    // Main thread: the loader is gone (cancelled, finished): a body not
    // diverted is read no further.
    void loaderGone()
    {
        m_loader = nullptr;
        m_sniffer = nullptr;
        Locker locker { m_lock };
        if (!m_receiver)
            m_stopped = true;
    }

    bool isEnded() const { return m_ended; }
    const URL& url() const { return m_url; }
    void setURL(const URL& url) { m_url = url; }

private:
    explicit Transfer(ResourceLoader* loader)
        : m_loader(loader)
    {
    }

    void sniff()
    {
        auto sniffer = std::exchange(m_sniffer, nullptr);
        if (!sniffer)
            return;
        Vector<uint8_t> head;
        {
            Locker locker { m_lock };
            m_wantsHead = false;
            head.append(m_pending.span().first(std::min(m_pending.size(), sniffLength)));
        }
        sniffer(*this, head.span());
    }

    void deliverToLoader(Vector<uint8_t>&& bytes)
    {
        RefPtr loader = m_loader;
        if (!loader || loader->reachedTerminalState()) {
            loaderGone();
            return;
        }
        if (loader->request().httpMethod() == "HEAD"_s)
            return;
        Ref data = SharedBuffer::create(WTF::move(bytes));
        loader->didReceiveBuffer(data, data->size(), DataPayloadBytes);
    }

    void finishLoader()
    {
        RefPtr loader = std::exchange(m_loader, nullptr);
        if (!loader || loader->reachedTerminalState())
            return;
        if (m_read == 2)
            loader->didFail(ResourceError(String(errorDomain), MLXWEB_HTTP_RECEIVE, m_url, "The connection ended before the response was whole"_s));
        else if (m_read == 0)
            loader->didFinishLoading(NetworkLoadMetrics { });
    }

    void finishReceiver()
    {
        RefPtr<MlxNetwork::BodyReceiver> receiver;
        bool stopped;
        {
            Locker locker { m_lock };
            receiver = std::exchange(m_receiver, nullptr);
            stopped = m_stopped;
            m_stopped = true;
        }
        if (!receiver)
            return;
        if (m_read == 2)
            receiver->finished(ResourceError(String(errorDomain), MLXWEB_HTTP_RECEIVE, m_url, "The connection ended before the download was whole"_s), false);
        else
            receiver->finished({ }, stopped || m_read == 1);
    }

    // The main thread's.
    RefPtr<ResourceLoader> m_loader;
    URL m_url;
    bool m_ended { false };
    uint32_t m_read { 0 };
    Sniffer m_sniffer;

    Lock m_lock;
    RefPtr<MlxNetwork::BodyReceiver> m_receiver WTF_GUARDED_BY_LOCK(m_lock);
    Vector<uint8_t> m_pending WTF_GUARDED_BY_LOCK(m_lock);
    bool m_toLoader WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_wantsHead WTF_GUARDED_BY_LOCK(m_lock) { false };
    bool m_stopped WTF_GUARDED_BY_LOCK(m_lock) { false };
};

// The loads whose bodies are on their way, by loader (the main thread's).
static HashMap<ResourceLoader*, Ref<Transfer>>& transfers()
{
    static NeverDestroyed<HashMap<ResourceLoader*, Ref<Transfer>>> transfers;
    return transfers;
}

static uint32_t takePiece(uintptr_t context, const uint8_t* bytes, size_t length)
{
    return reinterpret_cast<Transfer*>(context)->take(std::span<const uint8_t>(bytes, length)) ? 1 : 0;
}

// The body of the answer into the transfer: a whole one at once (its end
// noted now), a streamed one read on a thread of its own.
static void feed(Transfer& transfer, Answer&& answer)
{
    if (!answer.stream) {
        if (!answer.body.isEmpty())
            transfer.take(answer.body.span());
        transfer.ended(0);
        return;
    }
    Thread::create("org.mlx.network.body"_s, [transfer = Ref { transfer }, stream = answer.stream]() mutable {
        uint32_t read = mlxweb_http_stream_read(stream, reinterpret_cast<uintptr_t>(&takePiece), reinterpret_cast<uintptr_t>(transfer.ptr()));
        mlxweb_http_release(stream);
        RunLoop::mainSingleton().dispatch([transfer = WTF::move(transfer), read] {
            transfer->ended(read);
        });
    })->detach();
}

static void releaseStream(Answer& answer)
{
    if (answer.stream)
        mlxweb_http_release(std::exchange(answer.stream, 0));
}

static void start(Ref<ResourceLoader>&&, const ResourceRequest&, unsigned redirects);

// Whether the loader's is a frame's page.
static bool isMainResource(ResourceLoader& loader)
{
    RefPtr documentLoader = loader.documentLoader();
    return documentLoader && documentLoader->mainResourceLoader() == &loader;
}

// The response to the loader, its body as the loader takes it.
static void respond(Ref<ResourceLoader>&& loader, Ref<Transfer>&& transfer, ResourceResponse&& response)
{
    auto* raw = loader.ptr();
    raw->didReceiveResponse(WTF::move(response), [loader = WTF::move(loader), transfer = WTF::move(transfer)]() mutable {
        if (!loader->reachedTerminalState())
            transfer->startLoader();
    });
}

static void deliver(Ref<ResourceLoader>&& loader, const ResourceRequest& request, Answer&& answer, unsigned redirects)
{
    if (networkTracing())
        fprintf(stderr, "network: %s %s: %s %u (%zu bytes%s)%s%s\n", request.httpMethod().utf8().data(), request.url().string().utf8().data(), answer.error ? "error" : "status", answer.error ? answer.error : answer.status, answer.body.size(), answer.stream ? ", then streamed" : "", answer.source == MLXWEB_SOURCE_CACHE ? ", from the cache" : answer.source == MLXWEB_SOURCE_REVALIDATED ? ", from the cache after a 304" : "", loader->reachedTerminalState() ? ", the load ended already" : "");
    if (loader->reachedTerminalState()) {
        releaseStream(answer);
        return;
    }
    if (answer.error) {
        loader->didFail(errorFor(request.url(), answer.error, answer.reason.span()));
        return;
    }
    auto response = responseFor(request.url(), answer);
    auto next = redirected(request, response);
    if (!next.isNull()) {
        releaseStream(answer);
        if (redirects >= maximumRedirects) {
            loader->didFail(ResourceError(String(errorDomain), 6, request.url(), "Too many redirects"_s));
            return;
        }
        loader->willSendRequest(WTF::move(next), response, [loader, redirects](ResourceRequest&& request) mutable {
            if (request.isNull() || loader->reachedTerminalState())
                return;
            start(WTF::move(loader), request, redirects + 1);
        });
        return;
    }
    // The body comes as the loader takes it, or a download diverts it
    // (MlxNetwork::divert) while the response's policy is decided.
    Ref transfer = Transfer::create(loader.ptr());
    transfer->setURL(request.url());
    transfers().set(loader.ptr(), transfer.copyRef());
    if (isMainResource(loader)) {
        // A type of the page's own waits for its first bytes, and so does a
        // body of no known length that would be downloaded for its type: a
        // page with nothing in it is an empty one, not a file of 0 bytes.
        bool unknown = hasUnknownType(response);
        bool shown = response.isAttachment() || MIMETypeRegistry::canShowMIMEType(response.mimeType());
        auto length = response.expectedContentLength();
        if (!length && !response.isAttachment())
            response.setMimeType("text/plain"_s);
        else if (unknown || (length < 0 && !shown)) {
            transfer->setSniffer([loader = WTF::move(loader), response = WTF::move(response), unknown](Transfer& transfer, std::span<const uint8_t> head) mutable {
                if (loader->reachedTerminalState())
                    return;
                bool scriptable = parseContentTypeOptionsHeader(response.httpHeaderField(HTTPHeaderName::XContentTypeOptions)) != ContentTypeOptionsDisposition::Nosniff;
                if (unknown || head.empty())
                    response.setMimeType(sniffedType(head, scriptable));
                if (networkTracing())
                    fprintf(stderr, "network: %s: %s by its first %zu bytes\n", response.url().string().utf8().data(), response.mimeType().utf8().data(), head.size());
                respond(WTF::move(loader), Ref { transfer }, WTF::move(response));
            });
            feed(transfer, WTF::move(answer));
            return;
        }
    }
    feed(transfer, WTF::move(answer));
    respond(WTF::move(loader), WTF::move(transfer), WTF::move(response));
}

static void start(Ref<ResourceLoader>&& loader, const ResourceRequest& request, unsigned redirects)
{
    auto outgoing = outgoingFor(request);
    outgoing.streamed = true;
    dispatchRequest([loader = WTF::move(loader), request = request.isolatedCopy(), outgoing = WTF::move(outgoing), redirects]() mutable {
        auto answer = run(outgoing);
        RunLoop::mainSingleton().dispatch([loader = WTF::move(loader), request = WTF::move(request), answer = WTF::move(answer), redirects]() mutable {
            deliver(WTF::move(loader), request, WTF::move(answer), redirects);
        });
    });
}

void MlxNetwork::load(ResourceLoader& loader)
{
    start(Ref { loader }, loader.request(), 0);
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

void MlxNetwork::loadSynchronously(const ResourceRequest& original, ResourceError& error, ResourceResponse& response, Vector<uint8_t>& data)
{
    ResourceRequest request = original;
    for (unsigned redirects = 0; ; ++redirects) {
        auto outgoing = outgoingFor(request);
        Answer answer;
        dispatchRequestSync([&] {
            answer = run(outgoing);
        });
        if (answer.error) {
            error = errorFor(request.url(), answer.error, answer.reason.span());
            return;
        }
        response = responseFor(request.url(), answer);
        auto next = redirected(request, response);
        if (next.isNull()) {
            data = WTF::move(answer.body);
            return;
        }
        if (redirects >= maximumRedirects) {
            error = ResourceError(String(errorDomain), 6, request.url(), "Too many redirects"_s);
            return;
        }
        request = WTF::move(next);
    }
}

static void fetchFrom(ResourceRequest&& request, unsigned redirects, MlxNetwork::ResponseHandler&& handler, Ref<MlxNetwork::BodyReceiver>&& receiver)
{
    auto outgoing = outgoingFor(request);
    outgoing.streamed = true;
    dispatchRequest([request = request.isolatedCopy(), outgoing = WTF::move(outgoing), redirects, handler = WTF::move(handler), receiver = WTF::move(receiver)]() mutable {
        auto answer = run(outgoing);
        RunLoop::mainSingleton().dispatch([request = WTF::move(request), answer = WTF::move(answer), redirects, handler = WTF::move(handler), receiver = WTF::move(receiver)]() mutable {
            if (answer.error) {
                handler(errorFor(request.url(), answer.error, answer.reason.span()), { });
                return;
            }
            auto response = responseFor(request.url(), answer);
            auto next = redirected(request, response);
            if (next.isNull()) {
                if (!handler({ }, response)) {
                    releaseStream(answer);
                    return;
                }
                Ref transfer = Transfer::create(nullptr);
                transfer->setURL(request.url());
                transfer->divert(WTF::move(receiver));
                feed(transfer, WTF::move(answer));
                return;
            }
            releaseStream(answer);
            if (redirects >= maximumRedirects) {
                handler(ResourceError(String(errorDomain), 6, request.url(), "Too many redirects"_s), { });
                return;
            }
            fetchFrom(WTF::move(next), redirects + 1, WTF::move(handler), WTF::move(receiver));
        });
    });
}

void MlxNetwork::fetch(const ResourceRequest& request, ResponseHandler&& handler, Ref<BodyReceiver>&& receiver)
{
    fetchFrom(ResourceRequest { request }, 0, WTF::move(handler), WTF::move(receiver));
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

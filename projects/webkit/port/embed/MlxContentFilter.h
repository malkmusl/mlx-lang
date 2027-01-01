// What the embedder says of a page's loads before they are made (an ad
// blocker's question; Voyager's: projects/voyager/filter.h). WebKit's own
// content extensions are compiled lists of its UIProcess's, which this port
// does not have (ENABLE_CONTENT_EXTENSIONS is off).
//
// Asked on the main thread, once for each load a frame's loader makes (the
// loader strategy: documents of frames, subresources, fetch and XHR, pings,
// preconnections), for each address a load is redirected to (MlxNetwork) and
// for WebSockets. A load that is not to be made fails as one blocked by a
// content blocker; an <img> or an <iframe> it was for is not shown.
#pragma once

#include <cstdint>
#include <wtf/Forward.h>

namespace WebCore {

class Document;
class LocalFrame;
class ResourceError;
class ResourceLoader;

namespace MlxContentFilter {

// (The bits of projects/voyager/filters.mlx.)
enum Kind : uint32_t {
    Script = 1,
    Image = 2,
    Stylesheet = 4,
    Subdocument = 8,
    Request = 16,
    WebSocket = 32,
    Ping = 64,
    Media = 128,
    Font = 256,
    Object = 512,
    Other = 1024,
    Popup = 2048,
};

// Whether a load of the URL for the document (of the frame that asks for
// it: an <iframe>'s own load is its parent's) is not to be made.
using Question = Function<bool(Document&, const URL&, Kind)>;
WEBCORE_EXPORT void set(Question&&);
// Told of each document a frame commits, before anything of it is shown (a
// page without scripts never has its window object cleared).
WEBCORE_EXPORT void setCommitted(Function<void(LocalFrame&)>&&);
void committed(LocalFrame&);

bool blocks(Document*, const URL&, Kind);
// The loader's load, now of this URL. Never the page itself.
bool blocks(ResourceLoader&, const URL&);

ResourceError blockedError(const URL&);
// The loader's load fails so, and what it was for is not shown.
void fail(ResourceLoader&, const URL&);
// The document is read to its end: pictures not loaded before their elements
// were there are not shown either.
void parsed(Document&);

} // namespace MlxContentFilter

} // namespace WebCore

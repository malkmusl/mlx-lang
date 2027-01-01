// Voyager's ad blocker, the engine's half: what filters.mlx says of a load
// or a page is done here with WebCore (the port's MlxContentFilter.h asks,
// a page's style sheet and script go in before its own), and the lists
// (blocklists.mlx) are read, fetched and kept. Included by engine.cpp.
//
// The lists are read on a thread of their own, from when voyager.conf's
// text is there; the first page's first load waits for that (some 40 ms),
// a later change of the lists is taken when it is ready. What the engine
// asks it asks on the main thread.
#pragma once

#include "CSSParserContext.h"
#include "CSSStyleSheet.h"
#include "ExtensionStyleSheets.h"
#include "ScriptController.h"
#include "StyleSheetContents.h"
#include "port/embed/MlxContentFilter.h"
#include "port/embed/MlxFrameLoaderClient.h"
#include "port/embed/MlxNetwork.h"
#include "port/embed/MlxProfile.h"
#include <wtf/Condition.h>
#include <wtf/HashSet.h>
#include <wtf/Threading.h>
#include <wtf/WeakHashSet.h>

extern "C" {
uint32_t voyager_site_blocks(const char* url);
void voyager_filters_plan(const char* directory, uintptr_t deliver, uintptr_t context);
size_t voyager_filters_build(const char* planned, size_t length);
void voyager_filters_free(size_t set);
size_t voyager_filters_rules(size_t set, uint32_t hiding);
uint32_t voyager_filters_page_says(size_t set, const char* url, size_t length);
uint32_t voyager_filters_block(size_t set, const char* url, size_t length, const char* page, size_t pageLength, uint32_t kind, uint32_t says);
void voyager_filters_generic(size_t set, uintptr_t deliver, uintptr_t context);
uint32_t voyager_filters_hidden(size_t set, const char* url, size_t length, uint32_t says, uintptr_t deliver, uintptr_t context);
void voyager_filters_script(const char* url, size_t length, uintptr_t deliver, uintptr_t context);
int64_t voyager_filters_age(const char* path);
uint32_t voyager_filters_keep(const char* path, const char* text, size_t length);
}

namespace WebCore {

// A tab's page as the blocker has it (one of Tab's fields).
struct FilteredPage {
    std::optional<ScriptExecutionContextIdentifier> document;
    // When of the rules (VoyagerFilter's) the two below were asked.
    unsigned rules { 0 };
    bool blocks { false };
    uint32_t says { 0 };
    unsigned blocked { 0 };
};

class VoyagerFilter {
public:
    using PageOf = Function<FilteredPage*(Page&)>;

    static VoyagerFilter& singleton()
    {
        static NeverDestroyed<VoyagerFilter> filter;
        return filter;
    }

    void start(PageOf&& pageOf, const String& userAgent, bool trace)
    {
        m_userAgent = userAgent;
        m_pageOf = WTF::move(pageOf);
        m_trace = trace;
        // (The checks' way to a Voyager that asks no list's server.)
        if (auto* asked = getenv("VOYAGER_BLOCK_ADS"); asked && !strcmp(asked, "0")) {
            m_ended = true;
            return;
        }
        MlxContentFilter::set([this](Document& document, const URL& url, MlxContentFilter::Kind kind) { return blocks(document, url, kind); });
        MlxContentFilter::setCommitted([this](LocalFrame& frame) { begin(frame); });
        MlxFrameLoaderClient::setWindowObjectClearedCallback([this](LocalFrame& frame) {
            begin(frame);
            runScript(frame);
        });
    }

    // voyager.conf's text came, again or for the first time: the sites it
    // names, perhaps other lists.
    void settingsCame()
    {
        if (m_ended)
            return;
        ++m_rules;
        String directory = MlxProfile::dataDirectory();
        auto planned = text([&](auto deliver, auto context) { voyager_filters_plan(directory.isEmpty() ? "" : makeString(directory, "/filters"_s).utf8().data(), deliver, context); });
        bool others = !m_known || planned != m_planned;
        m_known = true;
        m_planned = WTF::move(planned);
        if (others && voyager_site_blocks(""))
            build();
    }

    // Whether a page's load is not to be made.
    bool blocks(Document& document, const URL& url, MlxContentFilter::Kind kind)
    {
        RefPtr page = document.page();
        RefPtr top = page ? topDocument(*page) : nullptr;
        auto* filtered = top ? of(*page, *top) : nullptr;
        if (!filtered || !filtered->blocks)
            return false;
        auto address = url.string().utf8();
        // (A frame without an address of its own is its page's.)
        const URL& own = document.url();
        auto from = (own.protocolIsInHTTPFamily() ? own : top->url()).string().utf8();
        if (!voyager_filters_block(m_set, address.data(), address.length(), from.data(), from.length(), kind, filtered->says))
            return false;
        ++filtered->blocked;
        if (m_trace)
            fprintf(stderr, "voyager: blocked %s\n", address.length() > 200 ? CString(address.span().first(200)).data() : address.data());
        return true;
    }

    // What the window shows of the tab's page: -1 where nothing is ever
    // blocked (Voyager's own pages), else how much was (twice that), one
    // more when its site is not left alone.
    int state(Page& page)
    {
        RefPtr top = topDocument(page);
        auto* filtered = top && top->url().protocolIsInHTTPFamily() ? of(page, *top) : nullptr;
        if (!filtered)
            return -1;
        return static_cast<int>(std::min(filtered->blocked, 1000000u) * 2 + (filtered->blocks ? 1 : 0));
    }

    String facts()
    {
        if (m_ended || !voyager_site_blocks(""))
            return "off (voyager.conf: block-ads)"_s;
        size_t set = ready();
        if (!set)
            return "on, its lists could not be read"_s;
        unsigned there = 0;
        for (auto& list : lists()) {
            if (voyager_filters_age(list.path.data()) >= 0)
                ++there;
        }
        return makeString("on, "_s, voyager_filters_rules(set, 0), " rules for what is loaded, "_s, voyager_filters_rules(set, 1), " for what is shown, of "_s, there, there == 1 ? " list and Voyager's own"_s : " lists and Voyager's own"_s);
    }

    // The process ends: no list is asked for any more.
    void end() { m_ended = true; }

private:
    friend class NeverDestroyed<VoyagerFilter>;
    VoyagerFilter() = default;

    struct List {
        String address;
        CString path;
    };

    static constexpr int64_t keptFor = 4 * 24 * 60 * 60;

    template<typename Call> static CString text(Call&& call)
    {
        CString result;
        void (*deliver)(uintptr_t, const char*, size_t) = [](uintptr_t context, const char* bytes, size_t length) {
            *reinterpret_cast<CString*>(context) = CString(unsafeMakeSpan(bytes, length));
        };
        call(reinterpret_cast<uintptr_t>(deliver), reinterpret_cast<uintptr_t>(&result));
        return result;
    }

    static RefPtr<Document> topDocument(Page& page)
    {
        RefPtr frame = dynamicDowncast<LocalFrame>(page.mainFrame());
        return frame ? frame->document() : nullptr;
    }

    // The tab's page with what the rules say of it whole.
    FilteredPage* of(Page& page, Document& top)
    {
        auto* filtered = m_ended ? nullptr : m_pageOf(page);
        if (!filtered)
            return nullptr;
        take();
        if (filtered->document == top.identifier() && filtered->rules == m_rules)
            return filtered;
        if (filtered->document != top.identifier())
            filtered->blocked = 0;
        filtered->document = top.identifier();
        auto address = top.url().string().utf8();
        filtered->blocks = !top.url().protocolIs("voyager"_s) && voyager_site_blocks(address.data()) && ready();
        filtered->says = filtered->blocks ? voyager_filters_page_says(m_set, address.data(), address.length()) : 0;
        filtered->rules = m_rules;
        return filtered;
    }

    // A document begins: its style sheets.
    void begin(LocalFrame& frame)
    {
        RefPtr document = frame.document();
        RefPtr page = frame.page();
        if (!document || !page || !(document->url().protocolIsInHTTPFamily() || document->url().protocolIsFile()))
            return;
        RefPtr top = topDocument(*page);
        auto* filtered = top ? of(*page, *top) : nullptr;
        if (!filtered || !filtered->blocks || !document->extensionStyleSheets().documentUserStyleSheets().isEmpty())
            return;
        auto address = document->url().string().utf8();
        uint32_t says = filtered->says;
        if (document != top)
            says |= voyager_filters_page_says(m_set, address.data(), address.length());
        uint32_t wide = 0;
        auto own = text([&](auto deliver, auto context) { wide = voyager_filters_hidden(m_set, address.data(), address.length(), says, deliver, context); });
        if (wide) {
            if (!m_generic) {
                auto before = MonotonicTime::now();
                m_generic = sheet(text([&](auto deliver, auto context) { voyager_filters_generic(m_set, deliver, context); }));
                if (m_trace)
                    fprintf(stderr, "voyager: the style sheet for all pages read in %.1f ms\n", (MonotonicTime::now() - before).milliseconds());
            }
            document->extensionStyleSheets().addUserStyleSheet(Ref { *m_generic });
        }
        if (own.length())
            document->extensionStyleSheets().addUserStyleSheet(sheet(own));
    }

    // What is run in a document before its own scripts.
    void runScript(LocalFrame& frame)
    {
        RefPtr document = frame.document();
        RefPtr page = frame.page();
        RefPtr top = page ? topDocument(*page) : nullptr;
        auto* filtered = top ? of(*page, *top) : nullptr;
        if (!document || !filtered || !filtered->blocks || !document->url().protocolIsInHTTPFamily())
            return;
        auto address = document->url().string().utf8();
        auto script = text([&](auto deliver, auto context) { voyager_filters_script(address.data(), address.length(), deliver, context); });
        // (Told of one document more than once.)
        if (script.length() && m_scripted.add(*document).isNewEntry)
            frame.script().executeScriptIgnoringException(String::fromUTF8(script.span()), JSC::SourceTaintedOrigin::Untainted);
    }

    static Ref<StyleSheetContents> sheet(const CString& css)
    {
        Ref contents = StyleSheetContents::create(String(), CSSParserContext(HTMLStandardMode));
        contents->setIsUserStyleSheet(true);
        // (A list may have been written in another way than UTF-8.)
        contents->parseString(String::fromUTF8ReplacingInvalidSequences(byteCast<char8_t>(css.span())));
        return contents;
    }

    // -----------------------------------------------------------------
    // The lists

    Vector<List> lists() const
    {
        Vector<List> lists;
        for (auto& line : String::fromUTF8(m_planned.span()).split('\n')) {
            size_t tab = line.find('\t');
            if (tab != notFound)
                lists.append({ line.left(tab), line.substring(tab + 1).utf8() });
        }
        return lists;
    }

    void build()
    {
        if (m_building) {
            m_again = true;
            return;
        }
        m_building = true;
        Thread::create("Voyager filters"_s, [this, planned = CString(m_planned.span())] {
            auto before = MonotonicTime::now();
            size_t set = voyager_filters_build(planned.data(), planned.length());
            if (m_trace && set)
                fprintf(stderr, "voyager: %zu rules block, %zu hide, read in %.1f ms\n", voyager_filters_rules(set, 0), voyager_filters_rules(set, 1), (MonotonicTime::now() - before).milliseconds());
            {
                Locker locker { m_lock };
                m_fresh = set;
                m_isBuilt = true;
                m_built.notifyAll();
            }
            RunLoop::mainSingleton().dispatch([this] {
                take();
                refresh();
            });
        })->detach();
    }

    // The set a build made, when there is one, in the old one's place.
    void take()
    {
        size_t fresh;
        {
            Locker locker { m_lock };
            if (!m_isBuilt)
                return;
            m_isBuilt = false;
            fresh = std::exchange(m_fresh, 0);
        }
        m_building = false;
        if (fresh) {
            if (m_set)
                voyager_filters_free(m_set);
            m_set = fresh;
            m_generic = nullptr;
            ++m_rules;
        }
        if (std::exchange(m_again, false))
            build();
    }

    // The set, waited for when there is none yet.
    size_t ready()
    {
        if (!m_set) {
            if (!m_building)
                build();
            {
                Locker locker { m_lock };
                while (!m_isBuilt)
                    m_built.wait(m_lock);
            }
            take();
        }
        return m_set;
    }

    class Body final : public MlxNetwork::BodyReceiver {
    public:
        static Ref<Body> create(Function<void(Vector<uint8_t>&&, bool)>&& done) { return adoptRef(*new Body(WTF::move(done))); }

    private:
        explicit Body(Function<void(Vector<uint8_t>&&, bool)>&& done)
            : m_done(WTF::move(done))
        {
        }
        bool receive(std::span<const uint8_t> piece) final
        {
            m_bytes.append(piece);
            return m_bytes.size() <= 64 * 1024 * 1024;
        }
        void finished(const ResourceError& error, bool stopped) final { m_done(WTF::move(m_bytes), error.isNull() && !stopped); }

        Function<void(Vector<uint8_t>&&, bool)> m_done;
        Vector<uint8_t> m_bytes;
    };

    // The next list that is not there or too old fetched, then the one
    // after it; the set made again once they are all there. Looked at again
    // every hour (one that does not come is asked for again then).
    void refresh()
    {
        if (m_fetching || m_ended || !voyager_site_blocks(""))
            return;
        for (auto& list : lists()) {
            if (!URL { list.address }.isValid() || m_tried.contains(list.address))
                continue;
            int64_t age = voyager_filters_age(list.path.data());
            if (age >= 0 && age < keptFor)
                continue;
            m_tried.add(list.address);
            fetch(list);
            return;
        }
        if (std::exchange(m_fetched, false))
            build();
        if (!m_waits) {
            m_waits = true;
            RunLoop::mainSingleton().dispatchAfter(1_h, [this] {
                m_waits = false;
                m_tried.clear();
                refresh();
            });
        }
    }

    void fetch(const List& list)
    {
        m_fetching = true;
        ResourceRequest request { URL { list.address } };
        request.setFirstPartyForCookies(request.url());
        request.setCachePolicy(ResourceRequestCachePolicy::ReloadIgnoringCacheData);
        request.setHTTPUserAgent(m_userAgent);
        auto done = [this](const List& list, Vector<uint8_t>&& bytes, bool whole) {
            bool kept = whole && voyager_filters_keep(list.path.data(), reinterpret_cast<const char*>(bytes.span().data()), bytes.size());
            if (m_trace)
                fprintf(stderr, "voyager: list %s %s (%zu bytes)\n", list.address.utf8().data(), kept ? "kept" : "did not come", bytes.size());
            m_fetched |= kept;
            m_fetching = false;
            refresh();
        };
        MlxNetwork::fetch(request, [list, done](const ResourceError& error, const ResourceResponse& response) {
            if (error.isNull() && response.httpStatusCode() == 200)
                return true;
            done(list, { }, false);
            return false;
        }, Body::create([list, done](Vector<uint8_t>&& bytes, bool whole) {
            done(list, WTF::move(bytes), whole);
        }));
    }

    PageOf m_pageOf;
    String m_userAgent;
    bool m_trace { false };
    bool m_ended { false };
    bool m_known { false };
    CString m_planned;
    // How often the rules changed (voyager.conf's or the lists').
    unsigned m_rules { 1 };
    size_t m_set { 0 };
    RefPtr<StyleSheetContents> m_generic;
    WeakHashSet<Document, WeakPtrImplWithEventTargetData> m_scripted;
    bool m_building { false };
    bool m_again { false };
    bool m_fetching { false };
    bool m_fetched { false };
    bool m_waits { false };
    HashSet<String> m_tried;
    Lock m_lock;
    Condition m_built;
    size_t m_fresh WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    bool m_isBuilt WTF_GUARDED_BY_LOCK(m_lock) { false };
};

} // namespace WebCore

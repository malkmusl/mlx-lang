// The browser's own memory (MlxMemory.h).
#include "config.h"
#include "MlxMemory.h"

#include "CommonVM.h"
#include "CoordinatedTileBuffer.h"
#include "DOMWrapperWorld.h"
#include "Document.h"
#include "JSDOMGlobalObject.h"
#include "JSWindowProxy.h"
#include "LocalFrame.h"
#include "MemoryCache.h"
#include "MemoryRelease.h"
#include "MlxPicture.h"
#include "Page.h"
#include "WindowProxy.h"
#include "port/MlxWebPort.h"
#include "port/platform/graphics/mlx/MlxDarkImages.h"
#include <JavaScriptCore/ExecutableAllocator.h>
#include <JavaScriptCore/HeapIterationScope.h>
#include <JavaScriptCore/JSLock.h>
#include <JavaScriptCore/RegExp.h>
#include <JavaScriptCore/SubspaceInlines.h>
#include <JavaScriptCore/VM.h>
#include <algorithm>
#include <atomic>
#include <bmalloc/pas_all_heaps.h>
#include <bmalloc/pas_heap.h>
#include <stdio.h>
#include <stdlib.h>
#include <wtf/FastMalloc.h>
#include <wtf/MemoryPressureHandler.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RAMSize.h>
#include <wtf/RunLoop.h>
#include <wtf/StdLibExtras.h>
#include <wtf/WorkQueue.h>
#include <wtf/text/CString.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkGraphics.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

// (The C library's: stdlib.h and malloc.h have them under names of their
// own.)
extern "C" int malloc_trim(size_t);
extern "C" void malloc_stats();
// (The C library's part of std.leaks: whether the process's memory is
// watched, and what a part of it is for.)
extern "C" int mlx_memory_watched();
extern "C" void mlx_memory_note(const char* purpose, size_t bytes, size_t reserved, int own);

namespace WebCore {

namespace MlxMemory {

static double megabytes(double bytes) { return bytes / MB; }

static bool isTraced()
{
    static bool traced = getenv("MLX_TRACE_MEMORY");
    return traced;
}

// ---------------------------------------------------------------------------
// Giving back

// Three heaps are in the process: WebKit's (libpas, whose own thread gives
// back what lies unused for a while), std's and the C library's, which keep
// what they once had until they are told: slabs without a block in use, and
// the pages inside larger blocks that are free. On a thread of its own, as
// that takes some milliseconds.
static void trimHeaps()
{
    static std::atomic<bool> isDue;
    if (isDue.exchange(true))
        return;
    static NeverDestroyed<Ref<WorkQueue>> queue(WorkQueue::create("MlxMemory"_s, WorkQueue::QOS::Utility));
    queue.get()->dispatch([] {
        isDue = false;
        WTF::releaseFastMallocFreeMemory();
        mlxweb_memory_trim();
        malloc_trim(0);
    });
}

// ---------------------------------------------------------------------------
// The watch

// What the process had before the first page: the program itself (its data,
// and where the system cannot tell the two apart its code), which no page
// can give back.
static uint64_t s_atStart;

// The pages' memory, 0 when it is not known.
static uint64_t ofPages()
{
    auto own = mlxweb_memory_own();
    return own > s_atStart ? own - s_atStart : 0;
}

// A size of the pages' memory from which on some of it is given back. A
// page that needs more than that would be asked again and again for what it
// just made anew: after a release the next one comes when the memory has
// grown by STEP beyond what that one left.
class Brake {
public:
    Brake(uint64_t limit, uint64_t step)
        : m_limit(limit)
        , m_step(step)
    {
    }

    bool isReached(uint64_t bytes)
    {
        m_left = std::min(m_left, bytes);
        if (bytes < m_limit || bytes < m_left + m_step)
            return false;
        // (What it leaves is seen at the next look.)
        m_left = std::numeric_limits<uint64_t>::max() - m_step;
        return true;
    }

private:
    uint64_t m_limit;
    uint64_t m_step;
    uint64_t m_left { 0 };
};

static void release(Critical critical)
{
    MlxPicture::letGoUnused();
    if (critical == Critical::Yes)
        mlxDarkImagesForget();
    releaseMemory(critical, Synchronous::No);
    trimHeaps();
}

// ---------------------------------------------------------------------------
// Under the leak check

void watchBlocks()
{
    if (!mlx_memory_watched())
        return;
    // WebKit's own heap hands blocks out of pages it maps itself, which no
    // watch sees into. Told so before it is first asked, it takes every
    // block from the C library's malloc, which under the check is the
    // watched heap: each block is then named by the functions that asked.
    setenv("Malloc", "1", 0);
    if (WTF::isFastMallocEnabled())
        fprintf(stderr, "memory: WebKit's heap was in use before the leak check could take its place: its blocks are not named (Malloc=1 in the environment does it)\n");
}

// What the parts say of themselves, for the memory file: views of memory
// that the blocks and mappings account for already, by what it is for.
static void noteParts()
{
    if (!mlx_memory_watched())
        return;
    {
        auto& vm = commonVM();
        JSC::JSLockHolder locker(vm);
        mlx_memory_note("JavaScript heap: objects in use, of its blocks", vm.heap.size(), vm.heap.capacity(), 0);
        mlx_memory_note("JavaScript heap: beside its blocks (buffers, strings, code)", vm.heap.extraMemorySize(), vm.heap.extraMemorySize(), 0);
    }
    auto code = JSC::ExecutableAllocator::committedByteCount();
    mlx_memory_note("JavaScript machine code", code, code, 0);
    size_t tiles = CoordinatedTileBuffer::getMemoryUsage();
    mlx_memory_note("layer tiles", tiles, tiles, 0);
    auto cache = MemoryCache::singleton().getStatistics();
    mlx_memory_note("cache: pictures, of that decoded", cache.images.decodedSize, cache.images.size, 0);
    mlx_memory_note("cache: scripts", cache.scripts.size, cache.scripts.size, 0);
    mlx_memory_note("cache: style sheets", cache.cssStyleSheets.size, cache.cssStyleSheets.size, 0);
    mlx_memory_note("cache: fonts", cache.fonts.size, cache.fonts.size, 0);
    size_t pixels = MlxPicture::keptBytes();
    mlx_memory_note("pictures' pixels kept", pixels, pixels, 0);
    size_t played = MlxAnimation::playedBytes();
    mlx_memory_note("what animations are played in", played, played, 0);
    mlx_memory_note("dark pictures remembered", mlxDarkImagesCount().rememberedBytes, mlxDarkImagesCount().rememberedBytes, 0);
    mlx_memory_note("Skia: glyphs", SkGraphics::GetFontCacheUsed(), SkGraphics::GetFontCacheLimit(), 0);
    mlx_memory_note("Skia: pictures and paths", SkGraphics::GetResourceCacheTotalBytesUsed(), SkGraphics::GetResourceCacheTotalByteLimit(), 0);
    size_t documents = Document::allDocuments().size();
    mlx_memory_note("documents alive (a count, not bytes)", documents, documents, 0);
}

// Every look (five seconds): the machine's own shortage, whoever takes the memory
// (WebKit2's MemoryPressureMonitor: from 90 of 100 in use, from 95 all that
// can go), and how large this process has grown.
static void look()
{
    noteParts();
    auto left = mlxweb_memory_left();
    if (left < 10)
        MemoryPressureHandler::singleton().triggerMemoryPressureEvent(left < 5);

    auto bytes = ofPages();
    if (!bytes)
        return;
    // (In megabytes: 384 of the pages' own are what a large page needs, a
    // site of a dozen layers and as many pictures or a few tabs; 1024 more
    // than any one page should. On a small machine, an eighth and a quarter
    // of what it has.)
    static NeverDestroyed<std::pair<Brake, Brake>> brakes([] {
        uint64_t gentle = std::min<uint64_t>(384 * MB, ramSize() / 8);
        uint64_t firm = std::min<uint64_t>(1024 * MB, ramSize() / 4);
        if (const char* given = getenv("MLX_MEMORY_BRAKES")) {
            unsigned first = 0;
            unsigned second = 0;
            if (sscanf(given, "%u,%u", &first, &second) == 2) {
                gentle = static_cast<uint64_t>(first) * MB;
                firm = static_cast<uint64_t>(second) * MB;
            }
        }
        return std::pair { Brake(gentle, gentle / 4), Brake(firm, firm / 4) };
    }());
    auto& [gentle, firm] = brakes.get();
    bool isFirm = firm.isReached(bytes);
    bool isGentle = gentle.isReached(bytes);
    if (isFirm || isGentle) {
        if (isTraced())
            fprintf(stderr, "memory: the pages have %.1f MiB: %s\n", megabytes(bytes), isFirm ? "all that can be made again goes" : "what is not in use goes");
        release(isFirm ? Critical::Yes : Critical::No);
        return;
    }

    // What grew and shrank again leaves holes.
    static uint64_t trimmedAt;
    if (bytes > trimmedAt + 16 * MB || bytes + 16 * MB < trimmedAt) {
        trimmedAt = bytes;
        trimHeaps();
    }
}

static RunLoop::Timer& looks()
{
    static NeverDestroyed<RunLoop::Timer> timer(RunLoop::mainSingleton(), "MlxMemory::Look"_s, look);
    return timer.get();
}

void setLengthOfLook(Seconds length)
{
    looks().startRepeating(length);
}

void watch()
{
    static bool done;
    if (std::exchange(done, true))
        return;
    s_atStart = mlxweb_memory_own();

    // How much of the pages' files and of what was made of them is kept in
    // memory, as WebKit2 has it for a browser (Shared/CacheModel.cpp);
    // WebCore's own 8 MB are less than one large picture. Beyond it, what
    // is not on the screen goes first.
    uint64_t memory = ramSize() / MB;
    unsigned capacity = 16 * MB;
    if (memory >= 2048)
        capacity = 128 * MB;
    else if (memory >= 1536)
        capacity = 96 * MB;
    else if (memory >= 1024)
        capacity = 64 * MB;
    else if (memory >= 512)
        capacity = 32 * MB;
    auto& cache = MemoryCache::singleton();
    cache.setCapacities(capacity / 4, capacity / 2, capacity);
    cache.setDeadDecodedDataDeletionInterval(60_s);

    // The process never ends itself for its size, as WebKit2's processes of
    // one tab do: it is the whole browser. (Its handler's own monitor is
    // not used: it asks /proc, which only Linux has, counts the program's
    // code in, and gives back at every look above a limit, however much is
    // needed.)
    auto& pressure = MemoryPressureHandler::singleton();
    pressure.setLowMemoryHandler([](Critical critical, Synchronous) {
        release(critical);
    });
    pressure.install();

    setLengthOfLook(5_s);

    if (isTraced()) {
        static NeverDestroyed<RunLoop::Timer> trace(RunLoop::mainSingleton(), "MlxMemory::Trace"_s, [] {
            report("now"_s);
        });
        trace->startRepeating(Seconds(std::max(1, atoi(getenv("MLX_TRACE_MEMORY")))));
    }
}

// A page that went is given back when nothing holds its document any more.
// Four things held one past its time, github's whole page (its document,
// 5000 nodes, 20 MB of JavaScript's objects) for as long as the program ran:
//
// - a pattern with named groups remembers the form of its results, which
//   is one page's (JSC::RegExp's cached groups structure, a strong
//   reference to a Structure of the page's global object), and patterns
//   outlive pages: the VM keeps the last ones used, and the parsed code of
//   every script, with its patterns, for the next page of the same site.
//   Each is made to remember the form for a page that is there instead;
// - a function being compiled anew is a root of the collection while its
//   plan waits in the compilers' list. What the compilers have ready is
//   put in place first;
// - an object that is dead still holds what it refers to, a node and so its
//   document, until its block is swept. A collection beside the page (the
//   collector's thread marks, the page's finishes and sweeps bit by bit)
//   does not come to its end while the page rests: asked for so, the page
//   that went was all there a minute later. So it is collected and swept
//   here and now, whenever the last collection was: some 20 to 40 ms of
//   the main thread for github's heap, two seconds after the next page
//   began;
// - a document remembers what its scripts asked it by a selector, the list
//   of elements found (Document's querySelectorAll results), until its tree
//   changes, which a document that left never does again: the lists held
//   their elements, and those the document's memory. (WebKit forgets them
//   only when memory is short.) The documents that are in no frame forget
//   them.
static void forgetPagesOfPatterns(JSC::VM& vm)
{
    JSC::JSGlobalObject* shown = nullptr;
    Page::forEachPage([&](Page& page) {
        if (shown)
            return;
        if (auto* frame = dynamicDowncast<LocalFrame>(page.mainFrame())) {
            if (auto* proxy = frame->windowProxy().existingJSWindowProxy(mainThreadNormalWorldSingleton()))
                shown = proxy->window();
        }
    });
    if (!shown)
        return;
    JSC::DeferGC deferGC(vm);
    Vector<JSC::RegExp*> patterns;
    {
        JSC::HeapIterationScope iterationScope(vm.heap);
        vm.heap.regExpSpace.forEachLiveCell([&](JSC::HeapCell* cell, JSC::HeapCell::Kind) {
            auto* pattern = static_cast<JSC::RegExp*>(cell);
            if (pattern->hasNamedCaptures())
                patterns.append(pattern);
        });
    }
    for (auto* pattern : patterns)
        pattern->ensureGroupsStructure(vm, shown);
}

static void forgetAnswersOfDocumentsThatLeft()
{
    // (Held meanwhile: the last element let go may be the last thing that
    // kept a document's memory.)
    Vector<Ref<Document>> left;
    for (auto& document : Document::allDocuments()) {
        if (!document->frame())
            left.append(document.get());
    }
    for (auto& document : left)
        document->clearQuerySelectorAllResults();
}

void pageGone()
{
    // (Another page may follow at once, a redirection's: the last counts.)
    static NeverDestroyed<RunLoop::Timer> collect(RunLoop::mainSingleton(), "MlxMemory::PageGone"_s, [] {
        auto& vm = commonVM();
        JSC::JSLockHolder locker(vm);
        if (vm.heap.currentThreadIsDoingGCWork())
            return;
        auto start = MonotonicTime::now();
        forgetPagesOfPatterns(vm);
        forgetAnswersOfDocumentsThatLeft();
        vm.heap.completeAllJITPlans();
        vm.heap.collectNow(JSC::Sync, JSC::CollectionScope::Full);
        if (isTraced())
            fprintf(stderr, "memory: a page went: JavaScript's heap collected in %.1f ms, %u documents stay\n", (MonotonicTime::now() - start).milliseconds(), static_cast<unsigned>(Document::allDocuments().size()));
        static NeverDestroyed<RunLoop::Timer> trim(RunLoop::mainSingleton(), "MlxMemory::Trim"_s, trimHeaps);
        trim->startOneShot(1_s);
    });
    collect->startOneShot(2_s);
}

// ---------------------------------------------------------------------------
// What it is made of

// The blocks out of libpas's heaps by their sizes: which sizes hold how
// much says what holds it.
struct Sizes {
    size_t bytes[64] { };
    size_t count[64] { };
};

static bool countBlock(pas_heap*, uintptr_t, size_t size, void* sizes)
{
    auto& all = *static_cast<Sizes*>(sizes);
    unsigned log = 63 - __builtin_clzll(size | 1);
    all.bytes[log] += size;
    ++all.count[log];
    return true;
}

static bool countHeap(pas_heap* heap, void* sizes)
{
    return pas_heap_for_each_live_object(heap, countBlock, sizes, pas_lock_is_held);
}

void report(ASCIILiteral when)
{
    static Sizes sizes;
    zeroSpan(std::span { sizes.bytes });
    zeroSpan(std::span { sizes.count });
    pas_heap_lock_lock();
    pas_all_heaps_for_each_heap(countHeap, &sizes);
    pas_heap_lock_unlock();
    double out = 0;
    for (auto bytes : sizes.bytes)
        out += bytes;
    fprintf(stderr, "memory: %s: own %.1f MiB, the pages' %.1f\n", when.characters(), megabytes(mlxweb_memory_own()), megabytes(ofPages()));
    fprintf(stderr, "memory:   WebKit's heap: %.1f out\n", megabytes(out));
    uint64_t heap[4];
    mlxweb_memory_heap(heap);
    fprintf(stderr, "memory:   std's heap: %.1f of %.1f in its slabs, %.1f large, %.1f kept\n", megabytes(heap[1]), megabytes(heap[0]), megabytes(heap[2]), megabytes(heap[3]));
    fprintf(stderr, "memory:   the C library's heap:\n");
    malloc_stats();
    fprintf(stderr, "memory:   the layers' tiles: %.1f\n", CoordinatedTileBuffer::getMemoryUsage() / MB);
    {
        auto& vm = commonVM();
        JSC::JSLockHolder locker(vm);
        fprintf(stderr, "memory:   JavaScript: %.1f of %.1f in use, %.1f beside it\n", megabytes(vm.heap.size()), megabytes(vm.heap.capacity()), megabytes(vm.heap.extraMemorySize()));
    }
    auto cache = MemoryCache::singleton().getStatistics();
    auto part = [](const char* name, const MemoryCache::TypeStatistic& type) {
        fprintf(stderr, "memory:   %s: %d of %.1f, %.1f in use, %.1f decoded\n", name, type.count, megabytes(type.size), megabytes(type.liveSize), megabytes(type.decodedSize));
    };
    part("pictures in the cache", cache.images);
    part("scripts", cache.scripts);
    part("style sheets", cache.cssStyleSheets);
    part("fonts", cache.fonts);
    auto dark = mlxDarkImagesCount();
    fprintf(stderr, "memory:   pictures' pixels: %.1f, animations %.1f, %u dark ones of %.1f\n", megabytes(MlxPicture::keptBytes()), megabytes(MlxAnimation::playedBytes()), dark.remembered, megabytes(dark.rememberedBytes));
    fprintf(stderr, "memory:   Skia: %.1f glyphs, %.1f pictures\n", megabytes(SkGraphics::GetFontCacheUsed()), megabytes(SkGraphics::GetResourceCacheTotalBytesUsed()));
    fprintf(stderr, "memory:   %u documents\n", static_cast<unsigned>(Document::allDocuments().size()));
    // (One that has left its frame and stays is held by somebody: how
    // often, and by how many of its nodes.)
    for (auto& document : Document::allDocuments())
        fprintf(stderr, "memory:     %s: %s, held %u times and by %u nodes\n", document->url().string().left(80).utf8().data(), document->frame() ? "shown" : "left", document->refCount(), document->referencingNodeCount());
    for (unsigned log = 0; log < 64; ++log) {
        if (sizes.bytes[log] >= 1 * MB)
            fprintf(stderr, "memory:     blocks from %zu bytes: %zu of %.1f\n", static_cast<size_t>(1) << log, sizes.count[log], megabytes(sizes.bytes[log]));
    }
}

} // namespace MlxMemory

} // namespace WebCore

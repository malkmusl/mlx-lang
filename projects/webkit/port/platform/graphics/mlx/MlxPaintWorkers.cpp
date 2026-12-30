// The threads that paint (MlxPaintWorkers.h).
#include "config.h"
#include "MlxPaintWorkers.h"

#if USE(SKIA)
#include "MlxSkiaPipeline.h"
#include "port/MlxWebPort.h"
#include <algorithm>
#include <wtf/Condition.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/NumberOfCores.h>
#include <wtf/ThreadSafeRefCounted.h>
#include <wtf/text/StringToIntegerConversion.h>

namespace WebCore {

namespace {

// (This thread paints a part of something: a tile, a band, some rows.)
thread_local bool s_paintsPart;
// (This thread's painting is counted by a caller of it.)
thread_local bool s_counted;

std::atomic<double> s_soonUntil { 0 };
std::atomic<int64_t> s_painted { 0 };

class PaintsPart {
public:
    PaintsPart() : m_before(std::exchange(s_paintsPart, true)) { }
    ~PaintsPart() { s_paintsPart = m_before; }

private:
    bool m_before;
};

// Work in parts, taken one after the other by whoever comes. The one whose
// work it is takes parts too and waits only for those that others are at: a
// helper that comes when all are taken finds nothing to do, and does not
// touch the context, which may be gone.
class SharedWork final : public ThreadSafeRefCounted<SharedWork> {
public:
    static Ref<SharedWork> create(size_t count, void (*work)(void*, size_t), void* context) { return adoptRef(*new SharedWork(count, work, context)); }

    void help()
    {
        size_t done = 0;
        {
            PaintsPart part;
            for (size_t next; (next = m_next.fetch_add(1, std::memory_order_relaxed)) < m_count; ++done)
                m_work(m_context, next);
        }
        if (!done)
            return;
        Locker locker { m_lock };
        m_done += done;
        if (m_done == m_count)
            m_allDone.notifyOne();
    }

    void wait()
    {
        Locker locker { m_lock };
        while (m_done < m_count)
            m_allDone.wait(m_lock);
    }

private:
    SharedWork(size_t count, void (*work)(void*, size_t), void* context)
        : m_count(count)
        , m_work(work)
        , m_context(context)
    {
    }

    const size_t m_count;
    void (*const m_work)(void*, size_t);
    void* const m_context;
    std::atomic<size_t> m_next { 0 };
    Lock m_lock;
    Condition m_allDone;
    size_t m_done WTF_GUARDED_BY_LOCK(m_lock) { 0 };
};

unsigned processorsForPainting()
{
    if (const char* variable = getenv("WEBKIT_SKIA_CPU_PAINTING_THREADS")) {
        auto value = parseInteger<unsigned>(StringView::fromLatin1(variable));
        if (value && *value >= 1 && *value <= 16)
            return *value;
    }
    return std::clamp(WTF::numberOfProcessorCores(), 1, 16);
}

} // namespace

MlxPaintWorkers& MlxPaintWorkers::singleton()
{
    static NeverDestroyed<MlxPaintWorkers> workers;
    return workers;
}

MlxPaintWorkers::MlxPaintWorkers()
    : m_all(processorsForPainting())
    , m_pool(WorkerPool::create("MlxPaintWorker"_s, m_all, 10_s))
{
}

unsigned MlxPaintWorkers::allowed() const
{
    return mlxPaintsSoon() ? m_all : std::max(1u, m_all / 2);
}

unsigned MlxPaintWorkers::forSharing() const
{
    return s_paintsPart ? 1 : allowed();
}

// (A worker that has come to the end of its work looks for tiles until none
// waits, or more of them are at work than may be from now on.)
void MlxPaintWorkers::paintTiles()
{
    // (The thread's time for all the tiles it takes, asked of the system
    // twice: asked around each tile, an update of seventy tiles was 280
    // system calls, a tenth of the samples of a profile while a large
    // page scrolled.)
    MlxPaintingTime time;
    while (true) {
        Function<void()> tile;
        {
            Locker locker { m_lock };
            if (m_tiles.isEmpty() || m_busy > allowed()) {
                --m_busy;
                return;
            }
            tile = m_tiles.takeFirst();
        }
        PaintsPart part;
        tile();
    }
}

void MlxPaintWorkers::start(unsigned count)
{
    m_busy += count;
    if (m_busy > m_busiest.load())
        m_busiest = m_busy;
}

void MlxPaintWorkers::paint(Function<void()>&& tile)
{
    {
        Locker locker { m_lock };
        m_tiles.append(WTF::move(tile));
        if (m_busy >= allowed())
            return;
        start(1);
    }
    m_pool->postTask([this] { paintTiles(); });
}

void MlxPaintWorkers::share(size_t count, void (*work)(void*, size_t), void* context)
{
    unsigned helpers = 0;
    if (!s_paintsPart && count > 1) {
        // (This thread is one of those allowed.)
        unsigned most = allowed() - 1;
        Locker locker { m_lock };
        if (most > m_busy) {
            helpers = std::min<size_t>(most - m_busy, count - 1);
            start(helpers);
        }
    }
    if (!helpers) {
        PaintsPart part;
        for (size_t each = 0; each < count; ++each)
            work(context, each);
        return;
    }
    Ref shared = SharedWork::create(count, work, context);
    for (unsigned helper = 0; helper < helpers; ++helper) {
        m_pool->postTask([this, shared = shared.copyRef()] {
            {
                MlxPaintingTime time;
                shared->help();
            }
            paintTiles();
        });
    }
    shared->help();
    shared->wait();
}

void startMlxSkiaPipelineWorkers()
{
    setMlxSkiaWorkSharer([](size_t count, void (*work)(void*, size_t), void* context) {
        MlxPaintWorkers::singleton().share(count, work, context);
    });
}

void mlxPaintSoon(Seconds time)
{
    double until = (MonotonicTime::now() + time).secondsSinceEpoch().seconds();
    double before = s_soonUntil.load();
    while (before < until && !s_soonUntil.compare_exchange_weak(before, until)) { }
}

bool mlxPaintsSoon()
{
    return MonotonicTime::now().secondsSinceEpoch().seconds() < s_soonUntil.load();
}

namespace {

// (As the system counts it, asked through the port's Mlx side: brixOS
// answers the C library's clock of a thread with the time that passed,
// waits and all. 0 where it does not say: nothing counted, no pace.)
Seconds processorTimeOfThread()
{
    return Seconds::fromNanoseconds(mlxweb_thread_time());
}

double processorsOfPace()
{
    static double processors = [] {
        if (const char* variable = getenv("MLX_PAINT_PROCESSORS")) {
            double value = atof(variable);
            if (value >= 0 && value <= 64)
                return value;
        }
        return 1.5;
    }();
    return processors;
}

// The account, in seconds of one processor: what frames may still spend
// (little: an animation that rested does not run ahead for long) or, below
// 0, have spent too much.
constexpr double mostSaved = 0.05;
constexpr Seconds longestWait = 250_ms;
Lock s_paceLock;
double s_account WTF_GUARDED_BY_LOCK(s_paceLock) { mostSaved };
MonotonicTime s_accountAt WTF_GUARDED_BY_LOCK(s_paceLock);

void fillAccount() WTF_REQUIRES_LOCK(s_paceLock)
{
    auto now = MonotonicTime::now();
    if (s_accountAt)
        s_account = std::min(mostSaved, s_account + (now - s_accountAt).seconds() * processorsOfPace());
    s_accountAt = now;
}

} // namespace

void MlxPace::spent(Seconds time)
{
    double processors = processorsOfPace();
    if (!processors || !(time > 0_s))
        return;
    Locker locker { s_paceLock };
    fillAccount();
    s_account = std::max(-longestWait.seconds() * processors, s_account - time.seconds());
}

Seconds MlxPace::wait()
{
    double processors = processorsOfPace();
    if (!processors || mlxPaintsSoon())
        return 0_s;
    Locker locker { s_paceLock };
    fillAccount();
    return s_account >= 0 ? 0_s : Seconds(-s_account / processors);
}

// (NaN: a caller counts.)
MlxPaintingTime::MlxPaintingTime()
    : m_started(std::exchange(s_counted, true) ? Seconds::nan() : processorTimeOfThread())
{
}

MlxPaintingTime::~MlxPaintingTime()
{
    if (m_started.isNaN())
        return;
    s_counted = false;
    auto spent = processorTimeOfThread() - m_started;
    s_painted += spent.nanosecondsAs<int64_t>();
    MlxPace::spent(spent);
}

Seconds MlxPaintingTime::total()
{
    return Seconds::fromNanoseconds(s_painted.load());
}

} // namespace WebCore

#endif // USE(SKIA)

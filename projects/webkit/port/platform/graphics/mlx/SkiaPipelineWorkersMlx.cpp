// The threads that help to paint large areas (SkiaPipelineMlx.cpp). The CPU's
// compositor makes a frame on one thread, and a video or a picture scaled to
// a wide window is most of it: millions of pixels, each row for itself.
#include "config.h"
#include "MlxSkiaPipeline.h"

#if USE(SKIA)
#include <algorithm>
#include <atomic>
#include <wtf/Condition.h>
#include <wtf/Lock.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/NumberOfCores.h>
#include <wtf/ThreadSafeRefCounted.h>
#include <wtf/WorkerPool.h>

namespace WebCore {

namespace {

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
        for (size_t part; (part = m_next.fetch_add(1, std::memory_order_relaxed)) < m_count; ++done)
            m_work(m_context, part);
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

unsigned numberOfHelpers()
{
    static const unsigned number = std::clamp(WTF::numberOfProcessorCores() - 1, 0, 4);
    return number;
}

void shareWork(size_t count, void (*work)(void*, size_t), void* context)
{
    static NeverDestroyed<Ref<WorkerPool>> pool = WorkerPool::create("SkiaPipeline"_s, numberOfHelpers(), 10_s);
    Ref shared = SharedWork::create(count, work, context);
    for (size_t helper = std::min<size_t>(numberOfHelpers(), count - 1); helper; --helper)
        pool->get().postTask([shared = shared.copyRef()] { shared->help(); });
    shared->help();
    shared->wait();
}

} // namespace

void startMlxSkiaPipelineWorkers()
{
    if (numberOfHelpers())
        setMlxSkiaWorkSharer(shareWork);
}

} // namespace WebCore

#endif // USE(SKIA)

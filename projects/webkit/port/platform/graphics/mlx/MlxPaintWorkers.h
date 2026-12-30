// The processors that painting on the CPU takes (PORT.md, "Painting's
// processors"): one set of threads for all of it, a layer's tiles
// (SkiaPaintingEngineMlx.cpp) and the parts of a large area
// (MlxSkiaPipeline.h), so that together they take no more than they may:
// half of the machine's processors, all of them only while somebody waits
// for the page (mlxPaintSoon). And what frames cost, for the pace of a
// page's updates and of its compositor's frames (MlxPace).
#pragma once

#if USE(SKIA)
#include <atomic>
#include <cstddef>
#include <wtf/Deque.h>
#include <wtf/Function.h>
#include <wtf/Lock.h>
#include <wtf/MonotonicTime.h>
#include <wtf/Ref.h>
#include <wtf/Seconds.h>
#include <wtf/WorkerPool.h>

namespace WebCore {

class MlxPaintWorkers {
    WTF_MAKE_NONCOPYABLE(MlxPaintWorkers);
public:
    static MlxPaintWorkers& singleton();

    // A tile to paint: by a worker, after those that wait already.
    void paint(Function<void()>&&);

    // WORK called with CONTEXT and each part below COUNT once, by this thread
    // and those workers that are free, and all of it done on return. A
    // thread that paints a tile, or a part already, paints its own alone:
    // what it is a part of is shared out.
    void share(size_t count, void (*work)(void* context, size_t part), void* context);
    template<typename Work> void share(size_t count, Work& work)
    {
        share(count, [](void* context, size_t part) { (*static_cast<Work*>(context))(part); }, &work);
    }

    // How many threads may paint now, whoever shares its work among them;
    // 1 for a thread that paints a part.
    unsigned forSharing() const;

    // The processors there are for it (WEBKIT_SKIA_CPU_PAINTING_THREADS sets
    // the number, 1 to 16), and those it may take now.
    unsigned all() const { return m_all; }
    unsigned allowed() const;

    // The most threads that painted at once so far, of the workers.
    unsigned busiest() const { return m_busiest.load(); }

private:
    friend class NeverDestroyed<MlxPaintWorkers>;
    MlxPaintWorkers();

    void start(unsigned count) WTF_REQUIRES_LOCK(m_lock);
    void paintTiles();

    const unsigned m_all;
    const Ref<WorkerPool> m_pool;
    Lock m_lock;
    Deque<Function<void()>> m_tiles WTF_GUARDED_BY_LOCK(m_lock);
    unsigned m_busy WTF_GUARDED_BY_LOCK(m_lock) { 0 };
    std::atomic<unsigned> m_busiest { 0 };
};

// Somebody waits for what is painted from now on (a page that loads, a
// scroll, an input): for so long all processors paint, and no update waits
// for its turn.
void mlxPaintSoon(Seconds);
bool mlxPaintsSoon();

// The pace of frames nobody waits for (an animation that runs on and on):
// what the threads spend on frames is taken from an account that fills by
// one and a half processors' time (MLX_PAINT_PROCESSORS sets the number; 0:
// no pace), and while it is overdrawn the next update of a page, and the
// next frame of a compositor's animation, wait. Never while somebody waits
// (mlxPaintsSoon).
class MlxPace {
public:
    static void spent(Seconds processorTime);
    // How long from now on; no longer than a quarter of a second.
    static Seconds wait();
};

// The time that threads spend on frames, all of them together, since the
// program's start: what runs while one of these is on a thread's stack (one
// within another counts once). Taken from the pace's account.
class MlxPaintingTime {
    WTF_MAKE_NONCOPYABLE(MlxPaintingTime);
public:
    MlxPaintingTime();
    ~MlxPaintingTime();

    static Seconds total();

private:
    Seconds m_started;
};

} // namespace WebCore

#endif // USE(SKIA)

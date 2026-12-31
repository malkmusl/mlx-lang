// The Mlx port's PlatformDisplay: ANGLE's surfaceless EGL display on Vulkan
// (PlatformDisplayMlx.h), what WebKit's TextureMapper, BitmapTexturePool and
// GLContext (platform/graphics/egl, texmap: compiled as they are) are given
// when the compositor composes on the GPU (MlxLayerTreeHost). WebKit's
// PlatformDisplay.cpp keeps the shared display; it exists only once the
// GPU compositor asked for it (sharedDisplayIfExists() is null otherwise,
// and nothing is accelerated: ProcessCapabilities says no accelerated
// buffers).
//
// What PlatformDisplaySkia.cpp gives (Ganesh on the display: a GL
// context and a GrDirectContext for each thread that paints) is the
// port's here, since WebKit's makes it only for GTK and WPE: with the GPU
// compositor, a layer's tiles are painted by Ganesh over ANGLE's GLES into
// textures (SkiaPaintingEngineMlx.cpp); with MLX_PAINTING=cpu on the CPU
// and uploaded.
#include "config.h"
#include "PlatformDisplayMlx.h"

#include "BitmapTexturePool.h"
#include "GLContext.h"
#include "GLContextWrapper.h"
#include "GLDisplay.h"
#include "PlatformDisplay.h"
#include <EGL/egl.h>
#include <GLES2/gl2.h>
#include <atomic>
#include <port/MlxWebCard.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wtf/Lock.h>
#include <wtf/MainThread.h>
#include <wtf/MonotonicTime.h>
#include <wtf/NeverDestroyed.h>
#include <wtf/RunLoop.h>
#include <wtf/TZoneMallocInlines.h>
#include <wtf/text/MakeString.h>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/gpu/ganesh/GrDirectContext.h>
#include <skia/gpu/ganesh/gl/GrGLAssembleInterface.h>
#include <skia/gpu/ganesh/gl/GrGLDirectContext.h>
#include <skia/gpu/ganesh/gl/GrGLInterface.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

class PlatformDisplayMlx final : public PlatformDisplay {
public:
    explicit PlatformDisplayMlx(Ref<GLDisplay>&& display)
        : PlatformDisplay(WTF::move(display))
    {
    }

private:
    Type type() const final { return Type::Surfaceless; }
};

// The reason while the GPU is given up.
static std::atomic<const char*> s_gpuGivenUp { nullptr };

// The way back: how often it was given up in a row (come back for less than
// PAUSE_AT_MOST in between), when it came back last, and when it is tried
// next.
static constexpr Seconds firstPause { 10_s };
static constexpr Seconds pauseAtMost { 10_min };
static Lock s_returnLock;
static unsigned s_gaveUpInARow WTF_GUARDED_BY_LOCK(s_returnLock) { 0 };
static MonotonicTime s_cameBack WTF_GUARDED_BY_LOCK(s_returnLock);
static std::optional<MonotonicTime> s_triedNext WTF_GUARDED_BY_LOCK(s_returnLock);
static void (*s_letGo)() { nullptr };
static void (*s_back)() { nullptr };
// Displays made so far: a thread's Skia context is of one of them.
static std::atomic<unsigned> s_displays { 0 };

const char* mlxGPUGivenUp()
{
    return s_gpuGivenUp.load(std::memory_order_acquire);
}

std::optional<Seconds> mlxGPUTriedAgainIn()
{
    if (!mlxGPUGivenUp())
        return std::nullopt;
    Locker locker { s_returnLock };
    if (!s_triedNext)
        return std::nullopt;
    return std::max(0_s, *s_triedNext - MonotonicTime::now());
}

void mlxWhenGPUReturns(void (*letGo)(), void (*back)())
{
    s_letGo = letGo;
    s_back = back;
}

void mlxNoteOfGPU(const char* line)
{
    mlxweb_card_note(line, strlen(line));
}

void mlxSayOfGPU(const char* line)
{
    fprintf(stderr, "%s\n", line);
    mlxNoteOfGPU(line);
}

// What WebKit's texture pool keeps to itself, read through a pointer to the
// member taken where C++ lets a private member be named: an explicit
// instantiation's arguments.
template<typename Tag, typename Tag::Type member>
struct MlxPoolMember {
    friend typename Tag::Type mlxPoolMember(Tag) { return member; }
};
struct MlxPoolLock {
    using Type = Lock BitmapTexturePool::*;
    friend Type mlxPoolMember(MlxPoolLock);
};
struct MlxPoolBytes {
    using Type = uint64_t BitmapTexturePool::*;
    friend Type mlxPoolMember(MlxPoolBytes);
};
struct MlxPoolTolerance {
    using Type = Seconds BitmapTexturePool::*;
    friend Type mlxPoolMember(MlxPoolTolerance);
};
struct MlxPoolRelease {
    using Type = void (BitmapTexturePool::*)();
    friend Type mlxPoolMember(MlxPoolRelease);
};
template struct MlxPoolMember<MlxPoolLock, &BitmapTexturePool::m_lock>;
template struct MlxPoolMember<MlxPoolBytes, &BitmapTexturePool::m_poolSizeInBytes>;
template struct MlxPoolMember<MlxPoolTolerance, &BitmapTexturePool::m_releaseUnusedSecondsTolerance>;
template struct MlxPoolMember<MlxPoolRelease, &BitmapTexturePool::releaseUnusedTexturesTimerFired>;

bool mlxFreeUnusedTextures() WTF_IGNORES_THREAD_SAFETY_ANALYSIS
{
    ASSERT(isMainThread());
    if (!PlatformDisplay::sharedDisplayIfExists())
        return true;
    auto& pool = BitmapTexturePool::singleton();
    auto& lock = pool.*mlxPoolMember(MlxPoolLock { });
    auto& tolerance = pool.*mlxPoolMember(MlxPoolTolerance { });
    // (Unused for less than no time: every one that is unused.)
    Seconds before;
    {
        Locker locker { lock };
        before = std::exchange(tolerance, -1_s);
    }
    (pool.*mlxPoolMember(MlxPoolRelease { }))();
    Locker locker { lock };
    if (tolerance == -1_s)
        tolerance = before;
    return !(pool.*mlxPoolMember(MlxPoolBytes { }));
}

// The end of a pause: a new display instead of the one given up. The old
// one's textures have to be gone first, all of them: a name of the old
// one's that a layer still holds would be another texture of the new one's.
static void tryGPUAgain()
{
    ASSERT(isMainThread());
    mlxDropLostWork();
    if (s_letGo)
        s_letGo();
    if (!mlxFreeUnusedTextures()) {
        RunLoop::mainSingleton().dispatchAfter(1_s, tryGPUAgain);
        return;
    }
    mlxEndANGLEDisplay();
    s_gpuGivenUp.store(nullptr, std::memory_order_release);
    if (!mlxEnsureSharedDisplay()) {
        mlxGiveUpGPU("no Vulkan device came up");
        return;
    }
    {
        Locker locker { s_returnLock };
        s_cameBack = MonotonicTime::now();
    }
    if (s_back)
        s_back();
}

void mlxGiveUpGPU(const char* reason, MlxGPUReturn returns)
{
    // (Never freed: once a loss, ten seconds apart at least.)
    char* kept = strdup(reason);
    const char* none = nullptr;
    if (!s_gpuGivenUp.compare_exchange_strong(none, kept, std::memory_order_acq_rel)) {
        free(kept);
        return;
    }
    // (Before a context goes: its pages are on their way to the CPU.)
    mlxDropLostWork();
    std::optional<Seconds> pause;
    {
        Locker locker { s_returnLock };
        if (s_cameBack && MonotonicTime::now() - s_cameBack > pauseAtMost)
            s_gaveUpInARow = 0;
        if (returns == MlxGPUReturn::Later) {
            pause = std::min(pauseAtMost, firstPause * (1 << std::min(s_gaveUpInARow, 10u)));
            ++s_gaveUpInARow;
            s_triedNext = MonotonicTime::now() + *pause;
        } else
            s_triedNext = std::nullopt;
    }
    if (!pause) {
        mlxSayOfGPU(makeString("webkit: the GPU is given up, pages are composed on the CPU from here on: "_s, String::fromLatin1(kept)).latin1().data());
        return;
    }
    mlxSayOfGPU(makeString("webkit: the GPU is given up, pages are composed on the CPU: "_s, String::fromLatin1(kept), "; it is tried again in "_s, static_cast<int>(pause->seconds()), " s"_s).latin1().data());
    RunLoop::mainSingleton().dispatchAfter(*pause, tryGPUAgain);
}

bool mlxEnsureSharedDisplay()
{
    if (mlxGPUGivenUp())
        return false;
    RELEASE_ASSERT(isMainThread());
    if (!PlatformDisplay::sharedDisplayIfExists()) {
        auto* angle = mlxANGLEDisplay();
        if (!angle)
            return false;
        RefPtr display = GLDisplay::create(angle);
        if (!display)
            return false;
        PlatformDisplay::setSharedDisplay(makeUnique<PlatformDisplayMlx>(display.releaseNonNull()));
        ++s_displays;
    }
    // (The sharing context: every compositor's context shares its
    // textures, as BitmapTexturePool's are, with it.)
    return !!PlatformDisplay::sharedDisplay().sharingGLContext();
}

// Ganesh's GL functions: ANGLE's GLES (GLES's assembly: the generic one
// would also take in WebGL's, which Skia is built without), found
// through EGL.
static sk_sp<const GrGLInterface> skiaGLInterface()
{
    static NeverDestroyed<sk_sp<const GrGLInterface>> interface { GrGLMakeAssembledGLESInterface(nullptr, [](void*, const char* name) -> GrGLFuncPtr {
        return reinterpret_cast<GrGLFuncPtr>(eglGetProcAddress(name));
    }) };
    return interface.get();
}

// A thread's GL context for Ganesh (offscreen, sharing the display's
// textures) and its GrDirectContext, on the DISPLAY-th display.
struct MlxSkiaGLContext {
    WTF_MAKE_TZONE_ALLOCATED_INLINE(MlxSkiaGLContext);
public:
    unsigned display { 0 };
    std::unique_ptr<GLContext> glContext;
    sk_sp<GrDirectContext> grContext;
};
static thread_local std::unique_ptr<MlxSkiaGLContext> s_skiaGLContext;

bool mlxGPUPaintingWanted()
{
    const char* painting = getenv("MLX_PAINTING");
    return !painting || strcmp(painting, "cpu");
}

// Whether the current context is an OpenGL ES 3 one that came up; with
// MLX_PAINTING=gpu asked for by name, any that came up (a trial: on our own
// driver ANGLE gives ES 2.0, where Ganesh was not proven; never the default).
static bool contextIsES3()
{
    if (glGetError() != GL_NO_ERROR)
        return false;
    auto* version = reinterpret_cast<const char*>(glGetString(GL_VERSION));
    if (!version)
        return false;
    const char* painting = getenv("MLX_PAINTING");
    if (painting && !strcmp(painting, "gpu")) {
        if (getenv("MLX_TRACE_COMPOSITOR"))
            fprintf(stderr, "painting: MLX_PAINTING=gpu, Ganesh tried on %s\n", version);
        return true;
    }
    return strstr(version, "OpenGL ES 3");
}

GLContext* PlatformDisplay::skiaGLContext()
{
    if (!mlxGPUPaintingWanted())
        return nullptr;
    if (mlxGPUGivenUp()) {
        // (A thread's context stays, for what was painted with it; Ganesh
        // makes no surface with an abandoned one, and what asks for one
        // paints on the CPU.)
        if (!s_skiaGLContext)
            return nullptr;
        if (s_skiaGLContext->grContext)
            s_skiaGLContext->grContext->abandonContext();
        return s_skiaGLContext->glContext.get();
    }
    // (One of a display that is gone goes too.)
    if (s_skiaGLContext && s_skiaGLContext->display != s_displays.load()) {
        if (s_skiaGLContext->grContext)
            s_skiaGLContext->grContext->abandonContext();
        s_skiaGLContext = nullptr;
    }
    if (!s_skiaGLContext) {
        s_skiaGLContext = makeUnique<MlxSkiaGLContext>();
        s_skiaGLContext->display = s_displays.load();
        auto glContext = GLContext::createOffscreen(*this);
        if (glContext && glContext->makeContextCurrent() && contextIsES3()) {
            GrContextOptions options;
            options.fSharpenMipmappedTextures = false;
            if (auto grContext = GrDirectContexts::MakeGL(skiaGLInterface(), options)) {
                s_skiaGLContext->glContext = WTF::move(glContext);
                s_skiaGLContext->grContext = WTF::move(grContext);
            }
        }
    }
    return s_skiaGLContext->glContext.get();
}

void PlatformDisplay::clearSkiaGLContext()
{
    if (s_skiaGLContext && s_skiaGLContext->glContext && s_skiaGLContext->glContext->makeContextCurrent())
        s_skiaGLContext->grContext = nullptr;
    s_skiaGLContext = nullptr;
}

GrDirectContext* PlatformDisplay::skiaGrContext() const
{
    return s_skiaGLContext ? s_skiaGLContext->grContext.get() : nullptr;
}

unsigned PlatformDisplay::msaaSampleCount() const
{
    return 0;
}

size_t PlatformDisplay::maxSkiaResourceCacheBytes() const
{
    return 0;
}

} // namespace WebCore

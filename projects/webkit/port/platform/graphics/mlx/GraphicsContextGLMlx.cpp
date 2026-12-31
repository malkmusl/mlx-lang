// The Mlx port's GraphicsContextGL: WebGL over ANGLE (libANGLE.a,
// libGLESv2.a, projects/webkit/angle.mlx) on its Vulkan backend, whose
// Vulkan is libmlxvulkan.so (compiler/libc/vulkan: std.vulkan's loader,
// the system's driver, lavapipe on a machine without a GPU). As WPE's
// GraphicsContextGLTextureMapperANGLE (not compiled: it hands the
// compositor a GL texture), a GraphicsContextGLANGLE whose drawing buffer
// is the texture m_texture of the framebuffer m_fbo; the EGL display is
// ANGLE's own on Vulkan without a window system (EGL_PLATFORM_SURFACELESS_
// MESA: DisplayVkOffscreen), a context needs no surface.
//
// On the GPU compositor (PORT.md, "Compositing": PlatformDisplay's shared
// display exists), as WPE's: the context shares its textures with the
// display's sharing context, which every compositor's context shares
// with, and each frame WebGL presents swaps the drawing buffer's texture
// with the compositor's (m_compositorTexture), which the canvas' layer
// shows (CoordinatedPlatformLayerBufferRGB, after a fence): no read back.
//
// On the CPU compositor: at each frame
// WebGL presents (prepareForDisplay), the drawing buffer is read back
// into a raster image (BGRA, premultiplied: the compositor's format),
// flipped to the page's orientation, and handed to
// the canvas' layer as its contents (CoordinatedPlatformLayerBufferNative
// Image, which SkiaCompositingLayer draws). The read happens before
// WebGL clears a drawing buffer it does not preserve (preserveDrawingBuffer
// false): the layer keeps the frame presented.
#include "config.h"

#if ENABLE(WEBGL)
#include "ANGLEHeaders.h"
#include "ANGLEUtilities.h"
#include "CoordinatedPlatformLayerBufferNativeImage.h"
#include "CoordinatedPlatformLayerBufferRGB.h"
#include "GLContext.h"
#include "GLFence.h"
#include "GraphicsContextGLANGLE.h"
#include "GraphicsLayerContentsDisplayDelegateCoordinated.h"
#include "NativeImage.h"
#include "PixelBuffer.h"
#include "PlatformDisplay.h"
#include "PlatformDisplayMlx.h"
#include "TextureMapperFlags.h"
#include <mutex>
#include <stdlib.h>
#include <string.h>
#include <wtf/StdLibExtras.h>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkColorSpace.h>
#include <skia/core/SkData.h>
#include <skia/core/SkImage.h>
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

class GraphicsContextGLMlx final : public GraphicsContextGLANGLE {
public:
    static RefPtr<GraphicsContextGLMlx> create(GraphicsContextGLAttributes&& attributes)
    {
        auto context = adoptRef(*new GraphicsContextGLMlx(WTF::move(attributes)));
        if (!context->initialize())
            return nullptr;
        // (ANGLE's Vulkan backend says what costs it time, `GPU stall due
        // to ReadPixels`, as debug messages of the performance type, which
        // WebGL writes on the console; its GL backend, other ports', says
        // none. Its errors stay.)
        if (context->makeContextCurrent())
            GL_DebugMessageControlKHR(GL_DEBUG_SOURCE_API_KHR, GL_DEBUG_TYPE_PERFORMANCE_KHR, GL_DONT_CARE, 0, nullptr, GL_FALSE);
        return context;
    }

    RefPtr<GraphicsLayerContentsDisplayDelegate> layerContentsDisplayDelegate() final { return m_layerContentsDisplayDelegate; }
    RefPtr<PixelBuffer> readCompositedResults() final { return readRenderingResultsForPainting(); }
    bool reshapeDrawingBuffer() final;
    void prepareForDisplay() final;
#if ENABLE(VIDEO)
    // (No copy of a video frame straight into a texture yet, as the
    // TextureMapper ports: WebGL paints the frame into an image and
    // uploads that.)
    bool copyTextureFromVideoFrame(VideoFrame&, PlatformGLObject, GCGLenum, GCGLint, GCGLenum, GCGLenum, GCGLenum, bool, bool) final { return false; }
#endif

private:
    explicit GraphicsContextGLMlx(GraphicsContextGLAttributes&& attributes)
        : GraphicsContextGLANGLE(WTF::move(attributes))
    {
    }

    bool platformInitializeContext() final;
    bool platformInitialize() final;

    ~GraphicsContextGLMlx()
    {
        if (m_compositorTexture && makeContextCurrent()) {
            GL_DeleteTextures(1, &m_compositorTexture);
            GL_DeleteTextures(1, &m_spareTexture);
        }
    }

    void swapCompositorTexture();
    void defineTexture();

    RefPtr<GraphicsLayerContentsDisplayDelegate> m_layerContentsDisplayDelegate;
    // (The GPU compositor's, in the shared group: the texture last handed
    // to it, and the one before, which it may still be painting its frame
    // with while the page draws on: the page's next update is made
    // meanwhile, MlxLayerTreeHost's chain. That one is drawn into again
    // once the one after it was taken.)
    GCGLuint m_compositorTexture { 0 };
    GCGLuint m_spareTexture { 0 };
    // (Their sizes, and the drawing buffer's texture's: each is given its
    // own when it is drawn into, not while it is shown.)
    IntSize m_textureSize;
    IntSize m_compositorTextureSize;
    IntSize m_spareTextureSize;
    bool m_sharesWithCompositor { false };
};

// (libmlxvulkan.so.1's, compiler/libc/vulkan/vulkan.mlx.)
extern "C" int mlxVulkanOwnDriver();

bool mlxGPUDriverIsOurs()
{
    static bool ours = mlxVulkanOwnDriver();
    return ours;
}

// ANGLE's display on Vulkan, one for the process at a time (each context
// its own of it; the GPU compositor's contexts too: PlatformDisplayMlx.h),
// initialized when it is first asked for; another after the device of the
// one before was lost (mlxEndANGLEDisplay). ANGLE's device asked for
// VK_EXT_external_memory_host (its feature supportsExternalMemoryHost,
// which ANGLE turns on by itself for OpenCL only), so the GPU compositor
// can copy its frames into the window's buffer on the device
// (port/angle/vulkan_present.cpp); where the driver has no such
// extension, ANGLE's device cannot be made with it, and the display is
// made without.
static Lock s_angleLock;
static bool s_angleAsked WTF_GUARDED_BY_LOCK(s_angleLock) { false };
static EGLDisplay s_angleDisplay WTF_GUARDED_BY_LOCK(s_angleLock) { EGL_NO_DISPLAY };
// (Which display of the process's it is: ANGLE gives the same one again for
// the same attributes, terminated or not, and this is one of them.)
static EGLAttrib s_angleKey WTF_GUARDED_BY_LOCK(s_angleLock) { 0 };

// With MLX_TRACE_COMPOSITOR, one line of the features ANGLE's display has
// on (EGL_ANGLE_feature_control): what it does for this driver, and what
// is on that nobody asked for.
static void mlxSayANGLEFeatures(EGLDisplay display)
{
    if (!getenv("MLX_TRACE_COMPOSITOR"))
        return;
    EGLAttrib count = 0;
    if (!EGL_QueryDisplayAttribANGLE(display, EGL_FEATURE_COUNT_ANGLE, &count))
        return;
    Vector<const char*> names;
    for (EGLAttrib index = 0; index < count; ++index) {
        const char* status = EGL_QueryStringiANGLE(display, EGL_FEATURE_STATUS_ANGLE, static_cast<EGLint>(index));
        const char* name = EGL_QueryStringiANGLE(display, EGL_FEATURE_NAME_ANGLE, static_cast<EGLint>(index));
        if (status && name && !strcmp(status, "enabled"))
            names.append(name);
    }
    fprintf(stderr, "ANGLE: %zu of %ld features on:", names.size(), static_cast<long>(count));
    for (auto* name : names)
        fprintf(stderr, " %s", name);
    fprintf(stderr, "\n");
    for (const char* variable : { "ANGLE_FEATURE_OVERRIDES_ENABLED", "ANGLE_FEATURE_OVERRIDES_DISABLED" }) {
        if (const char* asked = getenv(variable); asked && *asked)
            fprintf(stderr, "ANGLE: the environment's %s=%s\n", variable, asked);
    }
}

void* mlxANGLEDisplay()
{
    Locker locker { s_angleLock };
    if (std::exchange(s_angleAsked, true))
        return s_angleDisplay;
    s_angleDisplay = [&]() -> EGLDisplay {
        assertIsHeld(s_angleLock);
        // (Without ANGLE's thread that cleans up behind finished work:
        // where it is the first to see that the device was lost, it waits
        // for good for a lock it holds itself (CleanUpThread::handleError
        // out of CommandQueue::checkCompletedCommands), and every later
        // call of ANGLE's with it, so the window froze instead of going on
        // with the CPU. The thread that asks for the work cleans up then.
        // With our own driver also no pipelines made when a program is
        // linked, before it draws, for states it may never draw in: each
        // costs a compile of its shaders on the processor, and one the
        // driver refuses makes a program that does not link of a draw that
        // is missing.
        // ANGLE reads ANGLE_FEATURE_OVERRIDES_ENABLED and _DISABLED of
        // the environment after this list, and they win: with
        // "allocateNonZeroMemory" in the first, as in the container the
        // port is measured in, every new texture is cleared by a submit of
        // its own and every new buffer filled by the processor, a staging
        // buffer of a tile's upload among them. MLX_TRACE_COMPOSITOR says
        // which features are on and what the environment asked.)
        static const char* hostMemory[] = { "supportsExternalMemoryHost", nullptr };
        static const char* without[] = { "asyncGarbageCleanup", mlxGPUDriverIsOurs() ? "warmUpPipelineCacheAtLink" : nullptr, nullptr };
        for (bool withHostMemory : { true, false }) {
            Vector<EGLAttrib> attributes {
                EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_VULKAN_ANGLE,
                EGL_PLATFORM_ANGLE_NATIVE_PLATFORM_TYPE_ANGLE, EGL_PLATFORM_SURFACELESS_MESA,
                EGL_PLATFORM_ANGLE_DISPLAY_KEY_ANGLE, s_angleKey
            };
            if (withHostMemory)
                attributes.appendList(std::initializer_list<EGLAttrib> { EGL_FEATURE_OVERRIDES_ENABLED_ANGLE, reinterpret_cast<EGLAttrib>(hostMemory) });
            attributes.appendList(std::initializer_list<EGLAttrib> { EGL_FEATURE_OVERRIDES_DISABLED_ANGLE, reinterpret_cast<EGLAttrib>(without) });
            attributes.append(EGL_NONE);
            EGLDisplay made = EGL_GetPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, nullptr, attributes.span().data());
            if (made == EGL_NO_DISPLAY)
                continue;
            EGLint major = 0;
            EGLint minor = 0;
            if (EGL_Initialize(made, &major, &minor)) {
                mlxSayANGLEFeatures(made);
                return made;
            }
            if (!withHostMemory)
                WTFLogAlways("ANGLE: no Vulkan device (EGL error 0x%x)", EGL_GetError());
        }
        return EGL_NO_DISPLAY;
    }();
    return s_angleDisplay;
}

// (port/angle/lost_work.cpp: compiled as ANGLE's own sources are.)
extern "C" void mlxANGLEDropLostWork(void* eglDisplay);

// What the display holds of a lost device's work, let go of while the
// contexts the work is of are still there.
void mlxDropLostWork()
{
    EGLDisplay display;
    {
        Locker locker { s_angleLock };
        display = s_angleDisplay;
    }
    if (display != EGL_NO_DISPLAY)
        mlxANGLEDropLostWork(display);
}

// The display given up, with its device and all that is on it, and the next
// one asked for a new one's. The contexts still made on it (a canvas's, lost
// long since) stay handles that name nothing: no context of the next display
// has their numbers, as it is not the same display.
void mlxEndANGLEDisplay()
{
    ASSERT(isMainThread());
    EGLDisplay display;
    {
        Locker locker { s_angleLock };
        display = std::exchange(s_angleDisplay, EGL_NO_DISPLAY);
        s_angleAsked = false;
        ++s_angleKey;
    }
    if (display == EGL_NO_DISPLAY)
        return;
    if (auto* current = GLContextWrapper::currentContext())
        current->didUnmakeContextCurrent();
    EGL_MakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    PlatformDisplay::destroySharedDisplay();
    EGL_Terminate(display);
}

// (port/angle/vulkan_device_type.cpp: compiled with vulkan/vulkan.h.)
extern "C" bool mlxVulkanDeviceIsCPU(void* physicalDevice, char* name, size_t);

bool mlxANGLEDeviceIsCPU(const char** name)
{
    static char deviceName[256];
    static Lock lock;
    static EGLDisplay asked WTF_GUARDED_BY_LOCK(lock) { EGL_NO_DISPLAY };
    static bool isCPU WTF_GUARDED_BY_LOCK(lock) { false };
    auto display = static_cast<EGLDisplay>(mlxANGLEDisplay());
    Locker locker { lock };
    if (display && display != asked) {
        asked = display;
        isCPU = [&] {
            EGLAttrib device = 0;
            EGLAttrib physicalDevice = 0;
            if (!EGL_QueryDisplayAttribEXT(display, EGL_DEVICE_EXT, &device) || !device
                || !EGL_QueryDeviceAttribEXT(reinterpret_cast<EGLDeviceEXT>(device), EGL_VULKAN_PHYSICAL_DEVICE_ANGLE, &physicalDevice) || !physicalDevice)
                return false;
            return mlxVulkanDeviceIsCPU(reinterpret_cast<void*>(physicalDevice), deviceName, sizeof(deviceName));
        }();
    }
    if (name)
        *name = deviceName;
    return isCPU;
}

GraphicsContextGLANGLE::~GraphicsContextGLANGLE()
{
    if (!makeContextCurrent())
        return;
    GL_Disable(DEBUG_OUTPUT);
    if (m_texture)
        GL_DeleteTextures(1, &m_texture);
    auto attributes = contextAttributes();
    if (attributes.antialias) {
        GL_DeleteRenderbuffers(1, &m_multisampleColorBuffer);
        if (attributes.stencil || attributes.depth)
            GL_DeleteRenderbuffers(1, &m_multisampleDepthStencilBuffer);
        GL_DeleteFramebuffers(1, &m_multisampleFBO);
    } else {
        if (m_depthStencilBuffer)
            GL_DeleteRenderbuffers(1, &m_depthStencilBuffer);
        if (m_preserveDrawingBufferTexture)
            GL_DeleteTextures(1, &m_preserveDrawingBufferTexture);
        if (m_preserveDrawingBufferFBO)
            GL_DeleteFramebuffers(1, &m_preserveDrawingBufferFBO);
    }
    GL_DeleteFramebuffers(1, &m_fbo);
    EGL_MakeCurrent(m_displayObj, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    if (m_contextObj)
        EGL_DestroyContext(m_displayObj, m_contextObj);
}

bool GraphicsContextGLANGLE::makeContextCurrent()
{
    // WebKit's GLContexts (Skia's, the compositor's, the painting
    // threads') keep which of them is current on the thread
    // (GLContextWrapper) and skip eglMakeCurrent when it is theirs: one
    // made current before WebGL's would be taken for current still, and
    // Skia's calls (a WebGL canvas drawn into a 2D one with the GPU's
    // compositor on) would go to WebGL's context. (Upstream's
    // GraphicsContextGLTextureMapperANGLE is a GLContextWrapper itself.)
    if (auto* current = GLContextWrapper::currentContext())
        current->didUnmakeContextCurrent();
    if (EGL_GetCurrentContext() == m_contextObj)
        return true;
    return EGL_MakeCurrent(m_displayObj, EGL_NO_SURFACE, EGL_NO_SURFACE, m_contextObj);
}

void GraphicsContextGLANGLE::checkGPUStatus()
{
    // (The device lost: the page hears of it as webglcontextlost, and gets
    // no other until the GPU is back, createWebProcessGraphicsContextGL.)
    if ((mlxGPUGivenUp() || m_displayObj != mlxANGLEDisplay()) && !m_contextLost)
        forceContextLost();
}

void GraphicsContextGLANGLE::platformReleaseThreadResources()
{
}

RefPtr<GraphicsContextGL> createWebProcessGraphicsContextGL(const GraphicsContextGLAttributes& attributes)
{
    // (A page is told that there is no WebGL, rather than given one on a
    // GPU that draws wrong or is gone.)
    if (mlxGPUGivenUp())
        return nullptr;
    // (Our own driver has what WebKit's compositor draws with, but not all
    // WebGL is: no mip levels, cube maps, points, lines and more than one
    // sample, and no OpenGL ES 3. ANGLE takes those of any Vulkan driver
    // for given, so a page would find black textures and missing particles
    // where it asked for a context and got one. MLX_WEBGL=1 gives it as it
    // is, for the tests.)
    if (mlxGPUDriverIsOurs()) {
        static const char* asked = getenv("MLX_WEBGL");
        if (!asked || strcmp(asked, "1")) {
            static std::once_flag said;
            std::call_once(said, [] {
                WTFLogAlways("WebGL: not on our own driver yet (it has no mipmaps, cube maps, points and lines): the page is told there is none; MLX_WEBGL=1 tries it");
            });
            return nullptr;
        }
    }
    return GraphicsContextGLMlx::create(GraphicsContextGLAttributes { attributes });
}

bool GraphicsContextGLMlx::platformInitializeContext()
{
    m_isForWebGL2 = contextAttributes().isWebGL2;
    m_displayObj = static_cast<EGLDisplay>(mlxANGLEDisplay());
    if (m_displayObj == EGL_NO_DISPLAY)
        return false;

    const EGLint configAttributes[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT,
        EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RED_SIZE, 8,
        EGL_GREEN_SIZE, 8,
        EGL_BLUE_SIZE, 8,
        EGL_ALPHA_SIZE, 8,
        EGL_DEPTH_SIZE, 0,
        EGL_STENCIL_SIZE, 0,
        EGL_NONE
    };
    EGLint count = 0;
    EGL_ChooseConfig(m_displayObj, configAttributes, &m_configObj, 1, &count);
    if (count != 1)
        return false;
    EGL_BindAPI(EGL_OPENGL_ES_API);

    Vector<EGLint> contextAttributes;
    contextAttributes.append(EGL_CONTEXT_CLIENT_VERSION);
    contextAttributes.append(m_isForWebGL2 ? 3 : 2);
    if (!m_isForWebGL2) {
        // (ANGLE makes an ES 3 context of an ES 2 one unless told not to.)
        contextAttributes.append(EGL_CONTEXT_OPENGL_BACKWARDS_COMPATIBLE_ANGLE);
        contextAttributes.append(EGL_FALSE);
    }
    contextAttributes.append(EGL_CONTEXT_WEBGL_COMPATIBILITY_ANGLE);
    contextAttributes.append(EGL_TRUE);
    // (WebGL's resources are cleared when made; no client arrays; no
    // objects made by binding a name.)
    contextAttributes.append(EGL_ROBUST_RESOURCE_INITIALIZATION_ANGLE);
    contextAttributes.append(EGL_TRUE);
    contextAttributes.append(EGL_CONTEXT_CLIENT_ARRAYS_ENABLED_ANGLE);
    contextAttributes.append(EGL_FALSE);
    contextAttributes.append(EGL_CONTEXT_BIND_GENERATES_RESOURCE_CHROMIUM);
    contextAttributes.append(EGL_FALSE);
    contextAttributes.append(EGL_NONE);
    // (Sharing the compositor's textures when it composes on the GPU.)
    EGLContext sharing = EGL_NO_CONTEXT;
    if (auto* display = PlatformDisplay::sharedDisplayIfExists()) {
        if (auto* context = display->sharingGLContext())
            sharing = context->platformContext();
    }
    m_contextObj = EGL_CreateContext(m_displayObj, m_configObj, sharing, contextAttributes.span().data());
    if (m_contextObj == EGL_NO_CONTEXT && sharing != EGL_NO_CONTEXT) {
        WTFLogAlways("WebGL: no context sharing the compositor's (EGL error 0x%x): read back", EGL_GetError());
        m_contextObj = EGL_CreateContext(m_displayObj, m_configObj, EGL_NO_CONTEXT, contextAttributes.span().data());
    } else
        m_sharesWithCompositor = sharing != EGL_NO_CONTEXT;
    if (m_contextObj == EGL_NO_CONTEXT)
        return false;
    return makeContextCurrent();
}

bool GraphicsContextGLMlx::platformInitialize()
{
    m_layerContentsDisplayDelegate = GraphicsLayerContentsDisplayDelegateCoordinated::create();
    if (m_sharesWithCompositor) {
        ScopedRestoreTextureBinding restoreBinding(TEXTURE_BINDING_2D, TEXTURE_2D);
        for (auto* texture : { &m_compositorTexture, &m_spareTexture }) {
            GL_GenTextures(1, texture);
            GL_BindTexture(GL_TEXTURE_2D, *texture);
            GL_TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
            GL_TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
            GL_TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
            GL_TexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        }
    }
    return true;
}

bool GraphicsContextGLMlx::reshapeDrawingBuffer()
{
    defineTexture();
    return true;
}

// The drawing buffer's texture in the drawing buffer's size, cleared.
void GraphicsContextGLMlx::defineTexture()
{
    auto attributes = contextAttributes();
    auto size = getInternalFramebufferSize();
    GLenum format = attributes.alpha ? GL_RGBA : GL_RGB;
    // (The page's unpack buffer, WebGL 2's, is not what it is filled from.)
    ScopedBufferBinding noUnpackBuffer(GL_PIXEL_UNPACK_BUFFER, 0, m_isForWebGL2);
    ScopedRestoreTextureBinding restoreBinding(TEXTURE_BINDING_2D, TEXTURE_2D);
    GL_BindTexture(GL_TEXTURE_2D, m_texture);
    GL_TexImage2D(GL_TEXTURE_2D, 0, format, size.width(), size.height(), 0, format, GL_UNSIGNED_BYTE, nullptr);
    m_textureSize = size;
}

// The fence after a frame WebGL presents, which the compositor waits for
// on the GPU before it draws the frame's texture (an EGL fence sync of
// ANGLE's: made, it submits what the context recorded, the open render
// pass too, which glFlush leaves open). WebKit's GLFence::create gives
// none here: its fences are HAVE(GL_FENCE)'s, and a WebGL 1 context has
// no GL sync objects.
class MlxEGLFence final : public GLFence {
public:
    static std::unique_ptr<GLFence> create(EGLDisplay display)
    {
        EGLSync sync = EGL_CreateSync(display, EGL_SYNC_FENCE_KHR, nullptr);
        if (sync == EGL_NO_SYNC)
            return nullptr;
        return std::unique_ptr<GLFence>(new MlxEGLFence(display, sync));
    }

    ~MlxEGLFence() final
    {
        EGL_DestroySync(m_display, m_sync);
    }

private:
    MlxEGLFence(EGLDisplay display, EGLSync sync)
        : m_display(display)
        , m_sync(sync)
    {
    }

    void clientWait() final
    {
        EGL_ClientWaitSync(m_display, m_sync, 0, EGL_FOREVER);
    }

    void serverWait() final
    {
        EGL_WaitSync(m_display, m_sync, 0);
    }

    EGLDisplay m_display;
    EGLSync m_sync;
};

// The drawing buffer's texture and the compositor's swapped (WPE's
// GraphicsContextGLTextureMapperANGLE::swapCompositorTexture): the frame
// presented goes to the compositor, WebGL draws into the one the compositor
// is done with. That is not the one handed over before (WPE's two): the
// frame with that one may still be painted, and what a script draws after
// the update, in a timer or a message, would be seen in it half done.
void GraphicsContextGLMlx::swapCompositorTexture()
{
    std::swap(m_texture, m_compositorTexture);
    std::swap(m_textureSize, m_compositorTextureSize);
    std::swap(m_texture, m_spareTexture);
    std::swap(m_textureSize, m_spareTextureSize);
    if (m_textureSize != getInternalFramebufferSize())
        defineTexture();
    if (m_preserveDrawingBufferTexture) {
        GL_FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_preserveDrawingBufferTexture, 0);
        GL_BindFramebuffer(GL_FRAMEBUFFER, m_preserveDrawingBufferFBO);
        GL_FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_texture, 0);
        GL_BindFramebuffer(GL_FRAMEBUFFER, m_fbo);
    } else {
        GL_BindFramebuffer(GL_FRAMEBUFFER, m_fbo);
        GL_FramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_texture, 0);
    }
    GL_Flush();
    if (m_state.boundDrawFBO != m_fbo)
        GL_BindFramebuffer(GraphicsContextGL::FRAMEBUFFER, m_state.boundDrawFBO);
}

void GraphicsContextGLMlx::prepareForDisplay()
{
    if (!makeContextCurrent())
        return;
    prepareTexture();
    if (m_compositorTexture) {
        swapCompositorTexture();
        OptionSet<TextureMapperFlags> flags = TextureMapperFlags::ShouldFlipTexture;
        if (contextAttributes().alpha)
            flags.add(TextureMapperFlags::ShouldBlend);
        auto fence = MlxEGLFence::create(m_displayObj);
        m_layerContentsDisplayDelegate->setDisplayBuffer(CoordinatedPlatformLayerBufferRGB::create(m_compositorTexture, getInternalFramebufferSize(), flags, WTF::move(fence)));
        return;
    }
    RefPtr pixels = readRenderingResultsForPainting();
    if (!pixels || pixels->size().isEmpty())
        return;
    // The layer's image in the compositor's own format, BGRA premultiplied
    // (opaque without alpha), so that SkiaCompositingLayer draws it with
    // the port's row blends (SkiaRoutinesMlx.cpp) and not Skia's portable
    // pipeline a pixel at a time (swapping, unpremultiplying: a 300x300
    // canvas took the compositor 90 ms a frame); its rows the page's way
    // up (GL's go up from the bottom).
    auto attributes = contextAttributes();
    int width = pixels->size().width();
    int height = pixels->size().height();
    size_t rowBytes = static_cast<size_t>(width) * 4;
    auto data = SkData::MakeUninitialized(rowBytes * height);
    auto source = pixels->bytes();
    auto* target = static_cast<uint8_t*>(data->writable_data());
    bool premultiply = attributes.alpha && !attributes.premultipliedAlpha;
    for (int row = 0; row < height; ++row) {
        const uint8_t* from = source.data() + (height - 1 - row) * rowBytes;
        uint8_t* to = target + row * rowBytes;
        for (int column = 0; column < width; ++column, from += 4, to += 4) {
            uint8_t alpha = attributes.alpha ? from[3] : 255;
            if (premultiply) {
                to[0] = (from[2] * alpha + 127) / 255;
                to[1] = (from[1] * alpha + 127) / 255;
                to[2] = (from[0] * alpha + 127) / 255;
            } else {
                to[0] = from[2];
                to[1] = from[1];
                to[2] = from[0];
            }
            to[3] = alpha;
        }
    }
    auto info = SkImageInfo::Make(width, height, kBGRA_8888_SkColorType, attributes.alpha ? kPremul_SkAlphaType : kOpaque_SkAlphaType, SkColorSpace::MakeSRGB());
    auto image = SkImages::RasterFromData(info, WTF::move(data), rowBytes);
    if (!image)
        return;
    m_layerContentsDisplayDelegate->setDisplayBuffer(CoordinatedPlatformLayerBufferNativeImage::create(NativeImage::create(WTF::move(image)).releaseNonNull(), nullptr));
}

} // namespace WebCore

#endif // ENABLE(WEBGL)

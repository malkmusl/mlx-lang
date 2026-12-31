// The Mlx port's GPU display: ANGLE's EGL display on Vulkan (libmlxvulkan.so,
// lavapipe or the system's driver) without a window system, which WebGL's
// contexts (GraphicsContextGLMlx.cpp) and the GPU compositor's
// (MlxLayerTreeHost, TextureMapper over GLES) are made on.

#pragma once

#include <optional>
#include <wtf/Seconds.h>

namespace WebCore {

// ANGLE's EGLDisplay, initialized when it is first asked for;
// EGL_NO_DISPLAY (null) when there is no Vulkan device.
void* mlxANGLEDisplay();

// The end of that display and of PlatformDisplay::sharedDisplay() on it,
// both given up (mlxGiveUpGPU) and used by nobody any more: the next that
// asks gets a new one, on a new device. The main thread.
void mlxEndANGLEDisplay();

// What ANGLE holds of a lost device's work let go of, which it does not do by
// itself when a context goes (port/angle/lost_work.cpp): before one is
// destroyed on a device that may be lost. Any thread; nothing where the
// device is not lost.
void mlxDropLostWork();

// Whether ANGLE's Vulkan device is a CPU's (its VkPhysicalDeviceProperties'
// deviceType VK_PHYSICAL_DEVICE_TYPE_CPU: lavapipe, llvmpipe,
// SwiftShader), and its name (NAME, when given: "" without a device).
// False without a display.
bool mlxANGLEDeviceIsCPU(const char** name = nullptr);

// PlatformDisplay::sharedDisplay() made over mlxANGLEDisplay(), when there
// is none yet (on the main thread: WebKit's GLDisplay is made there): what
// TextureMapper, BitmapTexturePool and GLContext ask for. False when there
// is no display or no GL context can be made on it.
bool mlxEnsureSharedDisplay();

// Whether the Vulkan driver under ANGLE is our own (projects/brix/vulkan, in
// libmlxvulkan.so.1 on brixOS): young, so ANGLE is asked for less, and what
// it refuses is taken for a reason to stop using it (MlxLayerTreeHost.cpp).
bool mlxGPUDriverIsOurs();

// Whether Ganesh paints on the display (unless MLX_PAINTING=cpu): a
// layer's tiles with the GPU's compositor, and the canvases WebKit asks
// to accelerate (RenderingPurpose::Canvas: a WebGL canvas drawn into a 2D
// one). Otherwise PlatformDisplay::skiaGLContext() is null and they are
// painted on the CPU; so they are where ANGLE's contexts are OpenGL ES 2's
// (our own driver for the RX 580 as it is: the compositor's draws are few
// and tried before a page is given to them, MlxGPUTrial.h, Ganesh's are
// not). MLX_PAINTING=gpu, asked by name, makes Ganesh on such a context
// all the same: a trial (PORT.md), never the default.
bool mlxGPUPaintingWanted();

// The GPU given up, for REASON, which is said (mlxSayOfGPU). From then on
// mlxEnsureSharedDisplay() is false, WebGL makes no context, Ganesh paints
// nothing new there, and every page's compositor goes on on the CPU. Any
// thread; while it is given up already, nothing.
//
// Later: its device was lost, or none came up. It is tried again, with a new
// device, after a pause: ten seconds, and twice the last one's when it is
// lost again soon after it came back, ten minutes at most. Never: it drew
// the trial's picture wrong, which it would again.
enum class MlxGPUReturn : bool { Never, Later };
void mlxGiveUpGPU(const char* reason, MlxGPUReturn = MlxGPUReturn::Later);

// Why it is given up; null while it is not. (The words stay: a reader may
// hold them past the GPU's return.)
const char* mlxGPUGivenUp();

// How long until it is tried again; none when it is not given up, or for
// good.
std::optional<Seconds> mlxGPUTriedAgainIn();

// What composes pages on the GPU, told on the main thread of the end of a
// pause: LETGO, that all it still holds of the display that is given up has
// to go; BACK, that there is a new one. (Both once, for the process.)
void mlxWhenGPUReturns(void (*letGo)(), void (*back)());

// The textures no layer uses (BitmapTexturePool keeps them for three
// seconds) deleted now; false when there are others left. The main thread;
// nothing where there is no display.
bool mlxFreeUnusedTextures();

// A line about the GPU on standard error, and in the system's log where it
// has one for its programs (brixOS's kernel log, which takes a few of each
// process: one a change of the way pages are composed). Or in that log alone.
void mlxSayOfGPU(const char* line);
void mlxNoteOfGPU(const char* line);

} // namespace WebCore

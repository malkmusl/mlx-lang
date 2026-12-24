// The Mlx port's GPU display: ANGLE's EGL display on Vulkan (libmlxvulkan.so,
// lavapipe or the system's driver) without a window system, which WebGL's
// contexts (GraphicsContextGLMlx.cpp) and the GPU compositor's
// (MlxLayerTreeHost, TextureMapper over GLES) are made on.

#pragma once

namespace WebCore {

// ANGLE's EGLDisplay, initialized once for the process; EGL_NO_DISPLAY
// (null) when there is no Vulkan device.
void* mlxANGLEDisplay();

// Whether ANGLE's Vulkan device is a CPU's (its VkPhysicalDeviceProperties'
// deviceType VK_PHYSICAL_DEVICE_TYPE_CPU: lavapipe, llvmpipe,
// SwiftShader), and its name (NAME, when given: "" without a device).
// False without a display.
bool mlxANGLEDeviceIsCPU(const char** name = nullptr);

// PlatformDisplay::sharedDisplay() made over mlxANGLEDisplay() (once, on
// the main thread: WebKit's GLDisplay is made there): what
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
// not).
bool mlxGPUPaintingWanted();

// The GPU given up for the rest of the process, for REASON: its trial
// picture was wrong, or its device was lost in the middle of a frame (the
// first time said on standard error). From then on mlxEnsureSharedDisplay()
// is false, WebGL makes no context, Ganesh paints nothing new there, and
// every page's compositor goes on on the CPU. Any thread.
void mlxGiveUpGPU(const char* reason);

// A line about the GPU on standard error, and in the system's log where it
// has one for its programs (brixOS's kernel log): what is said once.
void mlxSayOfGPU(const char* line);

// Why it was given up; null while it was not.
const char* mlxGPUGivenUp();

} // namespace WebCore

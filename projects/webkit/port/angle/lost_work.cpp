// What ANGLE still holds of the work of a device that is lost, let go of
// before a context of it is destroyed (PORT.md, "The GPU given up").
// Destroying a context first submits what it left, which fails on a lost
// device, and then ends without letting go of the work the device never
// finished (gl::Context::onDestroy, at its unMakeCurrent): that work's
// command buffers name the context's own pools, which are freed with it, so
// the display's end (Renderer::onDestroy) would hand them back into freed
// memory. Compiled as a source of ANGLE's: its renderer is not in its API.
#include "libANGLE/Display.h"
#include "libANGLE/renderer/vulkan/DisplayVk.h"
#include "libANGLE/renderer/vulkan/vk_renderer.h"

// EGL_DISPLAY (an EGLDisplay of ANGLE's on Vulkan) lets go of all its work
// when its device is lost, whoever saw it first (the compositor's own copy
// of a frame waits on the device without ANGLE); nothing otherwise. On any
// thread, outside ANGLE's calls.
extern "C" void mlxANGLEDropLostWork(void *eglDisplay)
{
    auto *display = static_cast<egl::Display *>(eglDisplay);
    if (!display || !display->isInitialized())
    {
        return;
    }
    auto *displayVk          = static_cast<rx::DisplayVk *>(display->getImplementation());
    rx::vk::Renderer *renderer = displayVk->getRenderer();
    // (Asks the fences of what was submitted, and so notes a loss.)
    (void)renderer->checkCompletedCommands(displayVk);
    if (renderer->isDeviceLost())
    {
        renderer->handleDeviceLost();
    }
}

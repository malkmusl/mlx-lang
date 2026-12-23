// The GPU compositor's trial (port/platform/graphics/mlx/MlxGPUTrial.h) on
// ANGLE's display on Vulkan, without a page: what a driver answers ANGLE
// with, and what is left of a context when the device is lost in the middle.
//
//     trial [ROUNDS] [es3] [nostencil]
//
// The trial, ROUNDS times (1); on an ES 3 context instead of what the
// display gives for ES 2; without depth and stencil, what a driver without
// them can be tried with.
//
// tools/check_voyager_driver.sh builds it (libGLESv2.a, libANGLE.a) and runs
// it over lavapipe and over our driver on the host's card
// (MLX_VULKAN_CARD=host, MLX_VULKAN_CARD_LOSE=N).
#include "MlxGPUTrial.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <EGL/eglext_angle.h>
#include <stdlib.h>

#ifndef EGL_PLATFORM_SURFACELESS_MESA
#define EGL_PLATFORM_SURFACELESS_MESA 0x31DD
#endif

// What ANGLE says of its context's errors (a debug context's log): the
// Vulkan call that failed, and where.
static void sayMessages()
{
    static GLchar text[4096];
    GLsizei length = 0;
    GLenum severity = 0;
    while (glGetDebugMessageLogKHR(1, sizeof(text), nullptr, nullptr, nullptr, &severity, &length, text)) {
        if (severity != GL_DEBUG_SEVERITY_NOTIFICATION_KHR)
            printf("ANGLE: %s\n", text);
    }
}

int main(int count, char** arguments)
{
    // (What was said is said, should a driver bring ANGLE down.)
    setvbuf(stdout, nullptr, _IONBF, 0);
    int rounds = count > 1 ? atoi(arguments[1]) : 1;
    bool es3 = false;
    bool stencil = true;
    for (int i = 2; i < count; ++i) {
        es3 = es3 || !strcmp(arguments[i], "es3");
        stencil = stencil && strcmp(arguments[i], "nostencil");
    }
    const EGLAttrib attributes[] = {
        EGL_PLATFORM_ANGLE_TYPE_ANGLE, EGL_PLATFORM_ANGLE_TYPE_VULKAN_ANGLE,
        EGL_PLATFORM_ANGLE_NATIVE_PLATFORM_TYPE_ANGLE, EGL_PLATFORM_SURFACELESS_MESA,
        EGL_NONE
    };
    EGLDisplay display = eglGetPlatformDisplay(EGL_PLATFORM_ANGLE_ANGLE, nullptr, attributes);
    EGLint major = 0;
    EGLint minor = 0;
    if (display == EGL_NO_DISPLAY || !eglInitialize(display, &major, &minor)) {
        printf("no display: EGL error 0x%04x\n", eglGetError());
        return 1;
    }
    const EGLint wanted[] = {
        EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT, EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
        EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE
    };
    EGLConfig config = nullptr;
    EGLint found = 0;
    eglChooseConfig(display, wanted, &config, 1, &found);
    eglBindAPI(EGL_OPENGL_ES_API);
    const EGLint version[] = { EGL_CONTEXT_CLIENT_VERSION, es3 ? 3 : 2, EGL_CONTEXT_OPENGL_DEBUG, EGL_TRUE, EGL_NONE };
    EGLContext context = found ? eglCreateContext(display, config, EGL_NO_CONTEXT, version) : EGL_NO_CONTEXT;
    if (context == EGL_NO_CONTEXT || !eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context)) {
        printf("no context: EGL error 0x%04x\n", eglGetError());
        return 1;
    }
    printf("%s\n%s\n", glGetString(GL_RENDERER), glGetString(GL_VERSION));
    char why[400];
    int round = 0;
    bool right = true;
    while (right && round < rounds) {
        right = WebCore::MlxGPUTrial::run(why, sizeof(why), stencil);
        ++round;
    }
    if (right)
        printf("the trial's picture is right (%d times)\n", round);
    else {
        printf("round %d: %s\n", round, why);
        sayMessages();
        // (A context whose device is lost: nothing it is asked for crashes,
        // it can be let go, and it does not come back.)
        bool lost = WebCore::mlxTakeGLError() == GL_CONTEXT_LOST_KHR;
        bool again = WebCore::MlxGPUTrial::run(why, sizeof(why), stencil);
        printf("the context is %s; tried again: %s\n", lost ? "lost" : "still there", again ? "right" : why);
        bool letGo = eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
        bool back = eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, context);
        EGLint error = eglGetError();
        EGLContext other = eglCreateContext(display, config, EGL_NO_CONTEXT, version);
        printf("let go: %s; made current again: %s (EGL error 0x%04x); another context: %s\n", letGo ? "yes" : "no", back ? "yes" : "no", error, other == EGL_NO_CONTEXT ? "no" : "yes");
    }
    eglMakeCurrent(display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(display, context);
    eglTerminate(display);
    printf("ended\n");
    return right ? 0 : 2;
}

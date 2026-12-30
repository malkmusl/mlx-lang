// The GPU compositor's trial: before a page is composed on a GPU, a small
// picture is drawn there with what the compositor draws with (WebKit's
// TextureMapper over ANGLE's GLES 2: a framebuffer with depth and stencil,
// clears within a scissor, textures uploaded in parts, quads as triangle
// fans, blending, an opacity, a clip in the stencil, a shader with a loop
// that leaves early over an array of uniforms), read back, and compared
// with what it must be. A driver that draws wrong, refuses a shader or
// loses the device on it is found out here, before a window shows
// anything, and the page is composed on the CPU (MlxLayerTreeHost.cpp's
// GPUCompositor::create; PORT.md, "Compositing").
//
// GLES 2 alone, nothing of WebCore's: projects/webkit/tests/vulkan/trial.cpp
// runs it without a page (tools/check_voyager_driver.sh).

#pragma once

#include <GLES2/gl2.h>
#include <GLES2/gl2ext.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

#ifndef GL_CONTEXT_LOST_KHR
#define GL_CONTEXT_LOST_KHR 0x0507
#endif

namespace WebCore {

// The errors the current context holds, all taken: GL_NO_ERROR, or
// GL_CONTEXT_LOST_KHR when that is among them, or the last. (A context whose
// device is lost does nothing any more and says so at every call: glFlush
// here, FLUSH, so that one lost before is heard again; what follows a flush
// or a read of the caller's own needs none.)
inline GLenum mlxTakeGLError(bool flush = true)
{
    if (flush)
        glFlush();
    GLenum found = GL_NO_ERROR;
    for (int i = 0; i < 16; ++i) {
        GLenum error = glGetError();
        if (error == GL_NO_ERROR)
            break;
        if (found != GL_CONTEXT_LOST_KHR)
            found = error;
    }
    return found;
}

class MlxGPUTrial {
public:
    // Whether the current context draws the trial's picture; if not, why
    // (words for a line of the log) into WHY (SIZE bytes, terminated). The
    // context's state is a new one's again. (STENCIL false, the test's: the
    // picture without depth, stencil and the clip, for a driver that has
    // none of them yet. DREWWRONG, when given: whether it was drawn without
    // an error and is another picture, which it would be again.)
    static bool run(char* why, size_t size, bool stencil = true, bool* drewWrong = nullptr)
    {
        MlxGPUTrial trial(why, size, stencil);
        if (drewWrong)
            *drewWrong = false;
        // (A context whose making failed inside ANGLE, on a Vulkan command
        // the driver refused, is current all the same, holds an error and
        // has no vertex array: the next call that needs one crashes. So
        // nothing is asked of a context that holds one.)
        if (GLenum error = glGetError(); error != GL_NO_ERROR) {
            snprintf(why, size, error == GL_CONTEXT_LOST_KHR ? "the device is lost" : "the context did not come up (GL error 0x%04x)", error);
            return false;
        }
        bool right = trial.draw() && trial.compare();
        trial.letGo();
        if (drewWrong)
            *drewWrong = trial.m_wrong;
        return right;
    }

private:
    static constexpr int extent = 64;
    static constexpr int texels = 32;

    char* m_why;
    size_t m_whySize;
    bool m_stencil;
    bool m_wrong { false };
    GLuint m_color { 0 };
    GLuint m_depthStencil { 0 };
    GLuint m_framebuffer { 0 };
    GLuint m_texture { 0 };
    GLuint m_quad { 0 };
    GLuint m_textured { 0 };
    GLuint m_solid { 0 };
    uint8_t m_source[texels * texels * 4];
    uint8_t m_pixels[extent * extent * 4];

    MlxGPUTrial(char* why, size_t size, bool stencil)
        : m_why(why)
        , m_whySize(size)
        , m_stencil(stencil)
    {
        if (size)
            why[0] = 0;
    }

    bool failed(const char* what)
    {
        snprintf(m_why, m_whySize, "%s", what);
        return false;
    }

    // Whether all went well up to STEP.
    bool well(const char* step)
    {
        GLenum error = mlxTakeGLError();
        if (error == GL_NO_ERROR)
            return true;
        if (error == GL_CONTEXT_LOST_KHR)
            snprintf(m_why, m_whySize, "the device was lost (%s)", step);
        else
            snprintf(m_why, m_whySize, "GL error 0x%04x (%s)", error, step);
        return false;
    }

    GLuint shader(GLenum kind, const char* source)
    {
        GLuint made = glCreateShader(kind);
        glShaderSource(made, 1, &source, nullptr);
        glCompileShader(made);
        return made;
    }

    // A program of the two shaders; 0, and why, when it does not link.
    GLuint program(const char* name, const char* vertex, const char* fragment)
    {
        GLuint made = glCreateProgram();
        GLuint first = shader(GL_VERTEX_SHADER, vertex);
        GLuint second = shader(GL_FRAGMENT_SHADER, fragment);
        glAttachShader(made, first);
        glAttachShader(made, second);
        glBindAttribLocation(made, 0, "a_position");
        glLinkProgram(made);
        glDeleteShader(first);
        glDeleteShader(second);
        GLint linked = GL_FALSE;
        glGetProgramiv(made, GL_LINK_STATUS, &linked);
        if (linked == GL_TRUE)
            return made;
        char log[160] = "";
        glGetProgramInfoLog(made, sizeof(log), nullptr, log);
        for (char* at = log; *at; ++at) {
            if (*at == '\n')
                *at = ' ';
        }
        GLenum error = mlxTakeGLError();
        if (error == GL_CONTEXT_LOST_KHR)
            snprintf(m_why, m_whySize, "the device was lost (linking the %s program)", name);
        else
            snprintf(m_why, m_whySize, "the %s program does not link (GL error 0x%04x%s%s)", name, error, log[0] ? ": " : "", log);
        glDeleteProgram(made);
        return 0;
    }

    // The unit square on X, Y, WIDTH, HEIGHT of the target (rows from the
    // top, as the compositor's frames), and the target on clip space.
    static void place(GLuint program, float x, float y, float width, float height)
    {
        const GLfloat matrix[16] = { width, 0, 0, 0, 0, height, 0, 0, 0, 0, 1, 0, x, y, 0, 1 };
        const GLfloat projection[16] = { 2.f / extent, 0, 0, 0, 0, 2.f / extent, 0, 0, 0, 0, -1, 0, -1, -1, 0, 1 };
        glUniformMatrix4fv(glGetUniformLocation(program, "u_matrix"), 1, GL_FALSE, matrix);
        glUniformMatrix4fv(glGetUniformLocation(program, "u_projection"), 1, GL_FALSE, projection);
    }

    bool draw()
    {
        glGenTextures(1, &m_color);
        glBindTexture(GL_TEXTURE_2D, m_color);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, extent, extent, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        if (m_stencil) {
            glGenRenderbuffers(1, &m_depthStencil);
            glBindRenderbuffer(GL_RENDERBUFFER, m_depthStencil);
            glRenderbufferStorage(GL_RENDERBUFFER, GL_DEPTH24_STENCIL8_OES, extent, extent);
            glBindRenderbuffer(GL_RENDERBUFFER, 0);
        }
        glGenFramebuffers(1, &m_framebuffer);
        glBindFramebuffer(GL_FRAMEBUFFER, m_framebuffer);
        glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, m_color, 0);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_DEPTH_ATTACHMENT, GL_RENDERBUFFER, m_depthStencil);
        glFramebufferRenderbuffer(GL_FRAMEBUFFER, GL_STENCIL_ATTACHMENT, GL_RENDERBUFFER, m_depthStencil);
        if (!well("the target"))
            return false;
        if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE)
            return failed("the target's framebuffer is not complete");

        // The page's ground, and a part of it cleared alone.
        glViewport(0, 0, extent, extent);
        glDisable(GL_SCISSOR_TEST);
        glClearColor(0.2f, 0.4f, 0.6f, 1);
        glClearStencil(0);
        glClear(GL_COLOR_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
        glEnable(GL_SCISSOR_TEST);
        glScissor(0, 0, 16, 16);
        glClearColor(1, 1, 1, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        glScissor(0, 0, extent, extent);
        glFinish();
        if (!well("clearing"))
            return false;

        // A tile: opaque on its left, half transparent on its right
        // (premultiplied), uploaded in two parts.
        for (int y = 0; y < texels; ++y) {
            for (int x = 0; x < texels; ++x) {
                uint8_t* at = m_source + (y * texels + x) * 4;
                int alpha = x < texels / 2 ? 255 : 128;
                at[0] = static_cast<uint8_t>(x * 8 * alpha / 255);
                at[1] = static_cast<uint8_t>(y * 8 * alpha / 255);
                at[2] = static_cast<uint8_t>(((x ^ y) & 1 ? 200 : 40) * alpha / 255);
                at[3] = static_cast<uint8_t>(alpha);
            }
        }
        glGenTextures(1, &m_texture);
        glBindTexture(GL_TEXTURE_2D, m_texture);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
        glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, texels, texels, 0, GL_RGBA, GL_UNSIGNED_BYTE, nullptr);
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, texels, 11, GL_RGBA, GL_UNSIGNED_BYTE, m_source);
        glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 11, texels, texels - 11, GL_RGBA, GL_UNSIGNED_BYTE, m_source + 11 * texels * 4);
        if (!well("uploading a texture"))
            return false;

        const char* vertex =
            "attribute vec4 a_position;\n"
            "uniform mat4 u_matrix;\n"
            "uniform mat4 u_projection;\n"
            "varying vec2 v_texCoord;\n"
            "void main() { v_texCoord = a_position.xy; gl_Position = u_projection * u_matrix * a_position; }\n";
        const char* textured =
            "#ifdef GL_FRAGMENT_PRECISION_HIGH\n"
            "precision highp float;\n"
            "#else\n"
            "precision mediump float;\n"
            "#endif\n"
            "uniform sampler2D s_sampler;\n"
            "uniform float u_opacity;\n"
            "varying vec2 v_texCoord;\n"
            "void main() { vec4 color = texture2D(s_sampler, v_texCoord); color *= u_opacity; gl_FragColor = color; }\n";
        // (As TextureMapper's rounded clips: the rectangles that count, of
        // an array of four, cut the colour out.)
        const char* solid =
            "#ifdef GL_FRAGMENT_PRECISION_HIGH\n"
            "precision highp float;\n"
            "#else\n"
            "precision mediump float;\n"
            "#endif\n"
            "uniform vec4 u_color;\n"
            "uniform int u_number;\n"
            "uniform vec4 u_rects[4];\n"
            "varying vec2 v_texCoord;\n"
            "void main() {\n"
            "    float inside = 1.0;\n"
            "    for (int i = 0; i < 4; i++) {\n"
            "        if (i >= u_number) break;\n"
            "        vec4 rect = u_rects[i];\n"
            "        if (v_texCoord.x > rect.x && v_texCoord.x < rect.z && v_texCoord.y > rect.y && v_texCoord.y < rect.w) inside = 0.0;\n"
            "    }\n"
            "    if (inside < 0.5) discard;\n"
            "    gl_FragColor = u_color;\n"
            "}\n";
        m_textured = program("textured", vertex, textured);
        if (!m_textured)
            return false;
        m_solid = program("solid", vertex, solid);
        if (!m_solid || !well("the programs"))
            return false;

        const GLfloat corners[] = { 0, 0, 1, 0, 1, 1, 0, 1 };
        glGenBuffers(1, &m_quad);
        glBindBuffer(GL_ARRAY_BUFFER, m_quad);
        glBufferData(GL_ARRAY_BUFFER, sizeof(corners), corners, GL_STATIC_DRAW);
        glEnableVertexAttribArray(0);
        glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 0, nullptr);
        glDisable(GL_DEPTH_TEST);

        // The tile as it is, then blended at half its opacity.
        glUseProgram(m_textured);
        glActiveTexture(GL_TEXTURE0);
        glUniform1i(glGetUniformLocation(m_textured, "s_sampler"), 0);
        glUniform1f(glGetUniformLocation(m_textured, "u_opacity"), 1);
        glDisable(GL_BLEND);
        place(m_textured, 24, 0, texels, texels);
        glDrawArrays(GL_TRIANGLE_FAN, 0, 4);
        glFinish();
        if (!well("a textured quad"))
            return false;
        glEnable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ONE_MINUS_SRC_ALPHA);
        glUniform1f(glGetUniformLocation(m_textured, "u_opacity"), 0.5f);
        place(m_textured, 0, 32, texels, texels);
        glDrawArrays(GL_TRIANGLE_FAN, 0, 4);

        // A clip in the stencil, as TextureMapper::beginClip has it, and a
        // colour with a hole through it.
        glUseProgram(m_solid);
        glUniform4f(glGetUniformLocation(m_solid, "u_color"), 0, 0.5f, 0, 0.5f);
        glUniform1i(glGetUniformLocation(m_solid, "u_number"), 0);
        if (m_stencil) {
            glEnable(GL_STENCIL_TEST);
            glStencilFunc(GL_NEVER, 1, 1);
            glStencilMask(0xff);
            glStencilOp(GL_REPLACE, GL_REPLACE, GL_REPLACE);
            place(m_solid, 40, 40, 16, 16);
            glDrawArrays(GL_TRIANGLE_FAN, 0, 4);
            glStencilMask(0);
            glStencilFunc(GL_EQUAL, 1, 1);
            glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
        }
        const GLfloat holes[] = { 0.25f, 0.25f, 0.5f, 0.5f, 0.75f, 0.75f, 1, 1, 0, 0, 1, 1, 0, 0, 1, 1 };
        glUniform4fv(glGetUniformLocation(m_solid, "u_rects"), 4, holes);
        glUniform1i(glGetUniformLocation(m_solid, "u_number"), 2);
        place(m_solid, 32, 32, 32, 32);
        glDrawArrays(GL_TRIANGLE_FAN, 0, 4);
        glFinish();
        return well("blending and a clip in the stencil");
    }

    // What pixel X, Y must be.
    void wanted(int x, int y, int* rgba) const
    {
        int ground[4] = { 51, 102, 153, 255 };
        for (int c = 0; c < 4; ++c)
            rgba[c] = x < 16 && y < 16 ? 255 : ground[c];
        if (x >= 24 && x < 24 + texels && y < texels) {
            const uint8_t* texel = m_source + (y * texels + x - 24) * 4;
            for (int c = 0; c < 4; ++c)
                rgba[c] = texel[c];
        }
        if (x < texels && y >= 32) {
            const uint8_t* texel = m_source + ((y - 32) * texels + x) * 4;
            for (int c = 0; c < 4; ++c)
                rgba[c] = (texel[c] * 255 + rgba[c] * (510 - texel[3])) / 510;
        }
        bool clipped = m_stencil && (x < 40 || x >= 56 || y < 40 || y >= 56);
        bool hole = (x >= 40 && x < 48 && y >= 40 && y < 48) || (x >= 56 && y >= 56);
        if (x >= 32 && y >= 32 && !clipped && !hole) {
            const int color[4] = { 0, 255, 0, 255 };
            for (int c = 0; c < 4; ++c)
                rgba[c] = (color[c] + rgba[c]) / 2;
        }
    }

    bool compare()
    {
        memset(m_pixels, 0x5a, sizeof(m_pixels));
        glPixelStorei(GL_PACK_ALIGNMENT, 4);
        glReadPixels(0, 0, extent, extent, GL_RGBA, GL_UNSIGNED_BYTE, m_pixels);
        if (!well("reading back"))
            return false;
        int wrong = 0;
        int firstX = 0;
        int firstY = 0;
        for (int y = 0; y < extent; ++y) {
            for (int x = 0; x < extent; ++x) {
                int rgba[4];
                wanted(x, y, rgba);
                const uint8_t* got = m_pixels + (y * extent + x) * 4;
                for (int c = 0; c < 4; ++c) {
                    int difference = got[c] - rgba[c];
                    if (difference <= 3 && difference >= -3)
                        continue;
                    if (!wrong++) {
                        firstX = x;
                        firstY = y;
                    }
                    break;
                }
            }
        }
        if (!wrong)
            return true;
        m_wrong = true;
        int rgba[4];
        wanted(firstX, firstY, rgba);
        const uint8_t* got = m_pixels + (firstY * extent + firstX) * 4;
        snprintf(m_why, m_whySize, "%d of the trial's %d pixels are wrong (the first at %d,%d: %02x%02x%02x%02x, not %02x%02x%02x%02x)", wrong, extent * extent,
            firstX, firstY, got[0], got[1], got[2], got[3], rgba[0], rgba[1], rgba[2], rgba[3]);
        return false;
    }

    void letGo()
    {
        glDisable(GL_STENCIL_TEST);
        glStencilMask(~0u);
        glStencilFunc(GL_ALWAYS, 0, ~0u);
        glDisable(GL_SCISSOR_TEST);
        glDisable(GL_BLEND);
        glBlendFunc(GL_ONE, GL_ZERO);
        glClearColor(0, 0, 0, 0);
        glDisableVertexAttribArray(0);
        glBindBuffer(GL_ARRAY_BUFFER, 0);
        glUseProgram(0);
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glBindTexture(GL_TEXTURE_2D, 0);
        glDeleteBuffers(1, &m_quad);
        glDeleteProgram(m_textured);
        glDeleteProgram(m_solid);
        glDeleteFramebuffers(1, &m_framebuffer);
        glDeleteRenderbuffers(1, &m_depthStencil);
        glDeleteTextures(1, &m_color);
        glDeleteTextures(1, &m_texture);
        (void)mlxTakeGLError();
    }
};

} // namespace WebCore

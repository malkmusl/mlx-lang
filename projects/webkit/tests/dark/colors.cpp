// The colour rules of a page that is painted dark (port/platform/graphics/
// mlx/MlxDarkColors.h), held over many pairs of a colour and its ground:
// contrast reached, hue kept, order kept, tints as far apart as they were,
// nothing changed that was fine. colors.sh builds and runs it; --table
// prints what common pairs become.
#include "config.h"
#include "MlxDarkColors.h"

#include <algorithm>
#include <cmath>
#include <stdio.h>
#include <string.h>
#include <vector>

using namespace WebCore;

static int failures;
static long checked;

static SkColor4f rgb(uint32_t hex)
{
    return SkColor4f::FromColor(0xFF000000 | hex);
}

static uint32_t hex(const SkColor4f& color)
{
    return color.toSkColor() & 0xFFFFFF;
}

// As painted: whole bytes.
static SkColor4f painted(const SkColor4f& color)
{
    return SkColor4f::FromColor(color.toSkColor());
}

static void expect(bool holds, const char* what, const SkColor4f& color, const SkColor4f& before, const SkColor4f& now, const SkColor4f& result, double value, double wanted)
{
    ++checked;
    if (holds)
        return;
    if (++failures <= 60)
        printf("FAIL %s: #%06x on #%06x, now #%06x on #%06x: %.4f, wanted %.4f\n", what, hex(color), hex(before), hex(result), hex(now), value, wanted);
}

static float hueApart(const MlxDarkTone& one, const MlxDarkTone& other)
{
    float apart = std::abs(std::atan2(one.b, one.a) - std::atan2(other.b, other.a)) * 180 / 3.14159265f;
    return apart > 180 ? 360 - apart : apart;
}

// Colours of all hues, lightnesses and chromas.
static std::vector<SkColor4f> sweep(int steps)
{
    std::vector<SkColor4f> colors;
    for (int r = 0; r <= steps; ++r) {
        for (int g = 0; g <= steps; ++g) {
            for (int b = 0; b <= steps; ++b)
                colors.push_back(painted({ static_cast<float>(r) / steps, static_cast<float>(g) / steps, static_cast<float>(b) / steps, 1 }));
        }
    }
    return colors;
}

static const uint32_t papers[] = { 0xffffff, 0xfefefe, 0xfafafa, 0xf8f9fa, 0xf5f5f5, 0xf3f4f6, 0xf0f0f0, 0xeeeeee };
static const uint32_t tints[] = {
    0xf8d7da, 0xfdecea, 0xfee2e2, 0xfecaca, 0xd4edda, 0xdcfce7, 0xdff0d8, 0xe6f4ea, 0xfff3cd, 0xfef9c3, 0xfcf8e3, 0xffedd5,
    0xd1ecf1, 0xd9edf7, 0xe8f0fe, 0xdbeafe, 0xe0f2fe, 0xf3e8ff, 0xfce7f3, 0xffe4e6, 0xe3f2fd, 0xf1f8e9, 0xffebee,
};
static const uint32_t accents[] = {
    0xe8590c, 0x007bff, 0x28a745, 0xdc3545, 0xffc107, 0x17a2b8, 0xff5722, 0x1a73e8, 0x0f9d58, 0xdb4437, 0x6f42c1, 0xe91e63, 0xff9800, 0x0a66c2, 0xffff00,
};
static const uint32_t darks[] = { 0x000000, 0x111111, 0x222222, 0x333333, 0x0f172a, 0x1a1a2e, 0x24292e, 0x232f3e, 0x003366, 0x1e1b4b, 0x14532d, 0x7f1d1d };
static const uint32_t greys[] = { 0xe5e5e5, 0xdddddd, 0xcccccc, 0xaaaaaa, 0x999999, 0x808080 };

// What a ground becomes that lies on the page's white.
static SkColor4f onWhite(const SkColor4f& color, MlxDarkRole role)
{
    auto white = rgb(0xffffff);
    return painted(mlxDarkColor(color, role, white, painted(mlxDarkColor(white, MlxDarkRole::Section, white, white))));
}

static void testInk()
{
    std::vector<std::pair<SkColor4f, SkColor4f>> grounds;
    auto add = [&](uint32_t color, MlxDarkRole role) { grounds.push_back({ rgb(color), onWhite(rgb(color), role) }); };
    for (auto color : papers) {
        add(color, MlxDarkRole::Section);
        add(color, MlxDarkRole::Object);
    }
    for (auto color : tints) {
        add(color, MlxDarkRole::Section);
        add(color, MlxDarkRole::Object);
    }
    for (auto color : greys) {
        add(color, MlxDarkRole::Section);
        add(color, MlxDarkRole::Object);
    }
    for (auto color : accents)
        add(color, MlxDarkRole::Section);
    for (auto& [before, now] : grounds) {
        auto beforeTone = mlxDarkTone(before);
        auto nowTone = mlxDarkTone(now);
        bool changed = hex(before) != hex(now);
        for (auto& color : sweep(9)) {
            auto tone = mlxDarkTone(color);
            float own = tone.contrast(beforeTone);
            for (auto [role, least] : { std::pair { MlxDarkRole::Text, 4.5f }, { MlxDarkRole::LargeText, 3.f } }) {
                auto result = painted(mlxDarkColor(color, role, before, now));
                auto resultTone = mlxDarkTone(result);
                if (!changed) {
                    expect(hex(result) == hex(color), "ink on a ground that stayed", color, before, now, result, 0, 0);
                    continue;
                }
                float wanted = std::max(least, std::min(own, 7.f));
                float reached = resultTone.contrast(nowTone);
                // What black or white have there at most.
                float most = std::max(1.05f / (nowTone.luminance + 0.05f), (nowTone.luminance + 0.05f) / 0.05f);
                expect(reached >= std::min(wanted, most) - 0.06f, "contrast of ink", color, before, now, result, reached, wanted);
                if (tone.chroma() > 0.05f && resultTone.chroma() > 0.03f)
                    expect(hueApart(tone, resultTone) < 4, "hue of ink", color, before, now, result, hueApart(tone, resultTone), 4);
                // A colour with a hue stays one, unless it is nearly black or white.
                if (tone.chroma() > 0.12f && resultTone.l < 0.85f)
                    expect(resultTone.chroma() > 0.05f, "chroma of ink", color, before, now, result, resultTone.chroma(), 0.05);
                // Fine as it is, with a hue or lighter than its ground was: alone.
                if (tone.contrast(nowTone) >= wanted && (tone.chroma() > 0.1f || tone.luminance >= beforeTone.luminance))
                    expect(hex(result) == hex(color), "ink that was fine", color, before, now, result, 0, 0);
                // Not brighter than the desktop's text by much.
                expect(reached < 21 && (hex(result) == hex(color) || reached < 14.8f), "ink too bright", color, before, now, result, reached, 14.8);
            }
        }
        // The order of neutral inks: what stood out more still does.
        float last = 0;
        for (int grey = 160; grey >= 0; --grey) {
            auto color = rgb(grey * 0x010101);
            if (mlxDarkTone(color).luminance >= beforeTone.luminance || mlxDarkTone(color).contrast(beforeTone) < 1.1f || !changed || nowTone.l > 0.33f)
                continue;
            auto result = painted(mlxDarkColor(color, MlxDarkRole::Text, before, now));
            float contrast = mlxDarkTone(result).contrast(nowTone);
            expect(contrast >= last - 0.12f, "order of inks", color, before, now, result, contrast, last);
            last = contrast;
        }
    }
}

static void testPapers()
{
    auto white = rgb(0xffffff);
    for (auto role : { MlxDarkRole::Section, MlxDarkRole::Object }) {
        float last = 1;
        for (int grey = 255; grey >= 234; --grey) {
            auto color = rgb(grey * 0x010101);
            auto result = onWhite(color, role);
            float l = mlxDarkTone(result).l;
            expect(l <= last, "order of papers", color, white, white, result, l, last);
            expect(l > 0.17f && l < 0.25f, "a paper's darkness", color, white, white, result, l, 0.2);
            last = l;
        }
    }
    // A white card on every paper is lifted above it, visibly.
    for (int grey = 247; grey >= 210; --grey) {
        auto page = rgb(grey * 0x010101);
        auto now = painted(mlxDarkColor(page, MlxDarkRole::Section, page, page));
        auto card = painted(mlxDarkColor(white, MlxDarkRole::Object, page, now));
        float apart = mlxDarkTone(card).l - mlxDarkTone(now).l;
        float was = 1 - mlxDarkTone(page).l;
        expect(apart > 0.7f * std::min(was, 0.05f), "a white card on grey", white, page, now, card, apart, was);
    }
}

static void testObjects()
{
    for (auto page : papers) {
        auto before = rgb(page);
        auto now = painted(mlxDarkColor(before, MlxDarkRole::Section, before, before));
        auto beforeTone = mlxDarkTone(before);
        auto nowTone = mlxDarkTone(now);
        for (auto& color : sweep(17)) {
            auto tone = mlxDarkTone(color);
            float apart = tone.distance(beforeTone);
            auto result = painted(mlxDarkColor(color, MlxDarkRole::Object, before, now));
            auto resultTone = mlxDarkTone(result);
            float wanted = std::min(apart, tone.l > 0.5f ? 0.12f : 0.045f);
            if (apart > 0.012f)
                expect(resultTone.distance(nowTone) >= wanted * 0.93f, "an object apart from its ground", color, before, now, result, resultTone.distance(nowTone), wanted);
            if (tone.chroma() > 0.02f && resultTone.chroma() > 0.02f)
                expect(hueApart(tone, resultTone) < 5, "hue of an object", color, before, now, result, hueApart(tone, resultTone), 5);
            // Saturated ones stay as they are, if they are seen.
            if (tone.chroma() > 0.14f && tone.distance(nowTone) > 0.125f)
                expect(hex(result) == hex(color), "a saturated object", color, before, now, result, 0, 0);
            // Nothing pale stays glaring.
            if (tone.l > 0.8f && tone.chroma() < 0.07f)
                expect(resultTone.l <= 0.47f, "a pale object", color, before, now, result, resultTone.l, 0.47);
        }
        for (auto dark : darks) {
            auto color = rgb(dark);
            auto section = painted(mlxDarkColor(color, MlxDarkRole::Section, before, now));
            expect(hex(section) == dark, "a dark section", color, before, now, section, 0, 0);
        }
    }
    // Greys on papers (to #d5: L 0.87), in their order: a hollow lies below
    // its paper.
    for (int page : { 0xff, 0xf8, 0xf0 }) {
        auto before = rgb(page * 0x10101);
        auto now = painted(mlxDarkColor(before, MlxDarkRole::Section, before, before));
        float last = mlxDarkTone(now).l + 0.001f;
        for (int grey = page - 3; grey >= 0xd5; grey -= 3) {
            auto color = rgb(grey * 0x10101);
            auto result = painted(mlxDarkColor(color, MlxDarkRole::Object, before, now));
            float l = mlxDarkTone(result).l;
            expect(l <= last, "order of greys", color, before, now, result, l, last);
            last = l + 0.001f;
        }
    }
    // What bears words is lifted, the more the darker the author's grey was;
    // a veil dims.
    for (int page : { 0xff, 0xf6, 0xee }) {
        auto before = rgb(page * 0x10101);
        auto now = painted(mlxDarkColor(before, MlxDarkRole::Section, before, before));
        auto ground = mlxDarkTone(now).l;
        float last = ground + 0.003f;
        for (int grey = page - 4; grey >= 0xd8; grey -= 4) {
            auto color = rgb(grey * 0x10101);
            auto result = painted(mlxDarkColor(color, MlxDarkRole::Button, before, now));
            float l = mlxDarkTone(result).l;
            expect(l >= last && l <= 0.4f, "a button lifted", color, before, now, result, l, last);
            last = l - 0.001f;
        }
        for (int grey : { 0x68, 0x80, 0xa0 }) {
            for (float alpha : { 0.2f, 0.5f, 0.8f }) {
                auto color = rgb(grey * 0x10101);
                color.fA = alpha;
                auto result = mlxDarkColor(color, MlxDarkRole::Veil, before, now);
                float l = mlxDarkTone(mlxDarkOver(result, now)).l;
                expect(l < ground - 0.01f && std::abs(result.fA - alpha) < 0.01f, "a veil dims", color, before, now, result, l, ground);
            }
        }
    }
    // Ink that the author left unreadable on his own dark ground.
    for (auto dark : darks) {
        for (auto& color : sweep(51)) {
            auto ground = rgb(dark);
            auto result = painted(mlxDarkReadable(color, ground, 4.5f));
            float reached = mlxDarkTone(result).contrast(mlxDarkTone(ground));
            if (mlxDarkTone(ground).l < 0.4f)
                expect(reached >= 4.44f, "ink made readable", color, ground, ground, result, reached, 4.5);
        }
    }
    // Tints among themselves: a red and a green message stay red and green.
    auto white = rgb(0xffffff);
    for (auto one : tints) {
        for (auto other : tints) {
            float was = mlxDarkTone(rgb(one)).distance(mlxDarkTone(rgb(other)));
            auto a = onWhite(rgb(one), MlxDarkRole::Object);
            auto b = onWhite(rgb(other), MlxDarkRole::Object);
            float is = mlxDarkTone(a).distance(mlxDarkTone(b));
            if (was > 0.045f)
                expect(is > was * 0.6f, "two tints", rgb(one), white, white, a, is, was);
        }
    }
}

static void testLines()
{
    for (auto page : papers) {
        auto before = rgb(page);
        auto now = painted(mlxDarkColor(before, MlxDarkRole::Section, before, before));
        auto beforeTone = mlxDarkTone(before);
        auto nowTone = mlxDarkTone(now);
        float last = 0;
        for (int grey = 235; grey >= 0; --grey) {
            auto color = rgb(grey * 0x010101);
            float own = mlxDarkTone(color).contrast(beforeTone);
            if (own < 1.05f || mlxDarkTone(color).luminance > beforeTone.luminance)
                continue;
            auto result = painted(mlxDarkColor(color, MlxDarkRole::Line, before, now));
            float contrast = mlxDarkTone(result).contrast(nowTone);
            expect(contrast >= std::min(own, 1.6f) - 0.05f, "a line is seen", color, before, now, result, contrast, own);
            expect(contrast < 6, "a line stays fine", color, before, now, result, contrast, 6);
            expect(contrast >= last - 0.04f, "order of lines", color, before, now, result, contrast, last);
            last = contrast;
        }
    }
}

static void testTranslucent()
{
    for (auto page : papers) {
        auto before = rgb(page);
        auto now = painted(mlxDarkColor(before, MlxDarkRole::Section, before, before));
        for (auto& color : sweep(5)) {
            for (float alpha : { 0.04f, 0.1f, 0.3f, 0.6f, 0.87f }) {
                SkColor4f translucent { color.fR, color.fG, color.fB, alpha };
                for (auto role : { MlxDarkRole::Object, MlxDarkRole::Text, MlxDarkRole::Line }) {
                    auto whole = mlxDarkColor(mlxDarkOver(translucent, before), role, before, now);
                    auto result = mlxDarkColor(translucent, role, before, now);
                    auto looks = mlxDarkOver(result, now);
                    float apart = std::max({ std::abs(looks.fR - whole.fR), std::abs(looks.fG - whole.fG), std::abs(looks.fB - whole.fB) });
                    expect(apart < 0.012f, "a translucent colour looks as the opaque one", translucent, before, now, result, apart, 0);
                    expect(result.fA >= alpha - 0.001f && result.fA <= 1, "alpha", translucent, before, now, result, result.fA, alpha);
                }
            }
        }
    }
}

static void table()
{
    auto show = [](const char* what, uint32_t color, MlxDarkRole role, uint32_t before) {
        auto beforeColor = rgb(before);
        auto now = onWhite(beforeColor, MlxDarkRole::Section);
        auto result = painted(mlxDarkColor(rgb(color), role, beforeColor, now));
        auto a = mlxDarkTone(rgb(color)), b = mlxDarkTone(beforeColor), c = mlxDarkTone(result), d = mlxDarkTone(now);
        printf("%-8s #%06x on #%06x -> #%06x on #%06x  contrast %5.2f -> %5.2f  apart %.3f -> %.3f  L %.3f C %.3f -> L %.3f C %.3f\n", what, color, before, hex(result), hex(now), a.contrast(b), c.contrast(d), a.distance(b), c.distance(d), a.l, a.chroma(), c.l, c.chroma());
    };
    for (uint32_t color : { 0xffffff, 0xfafafa, 0xf5f5f5, 0xeeeeee, 0xe5e5e5, 0xdddddd, 0xcccccc, 0x999999, 0x555555, 0x333333, 0x000000, 0xf0f7ff, 0xfffbeb, 0xe3f2fd, 0xff6a00, 0xffd600, 0x0a66c2 })
        show("section", color, MlxDarkRole::Section, 0xffffff);
    show("card", 0xffffff, MlxDarkRole::Object, 0xf5f5f5);
    show("card", 0xffffff, MlxDarkRole::Object, 0xeeeeee);
    for (uint32_t color : { 0xfafafa, 0xf5f5f5, 0xeeeeee, 0xe5e7eb, 0xdddddd, 0xcccccc, 0x999999, 0x222222, 0x000000 })
        show("object", color, MlxDarkRole::Object, 0xffffff);
    for (uint32_t color : tints)
        show("tint", color, MlxDarkRole::Object, 0xffffff);
    for (uint32_t color : { 0x90caf9, 0xa5d6a7, 0xffcc80, 0xfff59d, 0xffff00, 0xffc107, 0xe8590c, 0x003366 })
        show("object", color, MlxDarkRole::Object, 0xffffff);
    for (uint32_t color : { 0x000000, 0x222222, 0x333333, 0x666666, 0x767676, 0x999999, 0xcccccc, 0x0645ad, 0x1a0dab, 0x0000ee, 0x551a8b, 0xdc2626, 0x15803d, 0x3b82f6, 0xf97316, 0x003366 })
        show("text", color, MlxDarkRole::Text, 0xffffff);
    for (uint32_t color : { 0xeeeeee, 0xdddddd, 0xcccccc, 0x999999, 0x000000, 0x007bff, 0xe0e0e0 })
        show("line", color, MlxDarkRole::Line, 0xffffff);
}

int main(int count, char** arguments)
{
    if (count > 1 && !strcmp(arguments[1], "--table")) {
        table();
        return 0;
    }
    testPapers();
    testInk();
    testObjects();
    testLines();
    testTranslucent();
    printf("%ld checks, %d failed\n", checked, failures);
    return failures ? 1 : 0;
}

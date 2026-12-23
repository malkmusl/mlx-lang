// What a page can do to Voyager's automatic dark mode that no page ought to:
// a thousand things on each other, sizes that are no numbers, pictures made
// to be looked at for ever, grounds that change with every frame (port/
// platform/graphics/mlx: MlxDarkGround.cpp, MlxDarkImages.cpp,
// MlxDarkPixels.cpp). Asked is that it ends, in a time that grows no faster
// than the page does, in bounded memory, and that what one thread was told
// stays while another makes room. The times are the processor's, and far
// above what they are. extremes.sh builds and runs it.
#include "config.h"
#include "MlxDarkColors.h"
#include "MlxDarkGround.h"
#include "MlxDarkImages.h"
#include "MlxDarkPixels.h"

#include "include/core/SkBitmap.h"
#include "include/core/SkCanvas.h"
#include "include/core/SkImage.h"
#include "include/core/SkPath.h"
#include "include/core/SkPathBuilder.h"
#include "include/core/SkPicture.h"
#include "include/core/SkPictureRecorder.h"
#include "include/core/SkRRect.h"
#include "include/core/SkShader.h"
#include "include/effects/SkGradient.h"
#include "include/effects/SkImageFilters.h"
#include <atomic>
#include <cmath>
#include <functional>
#include <limits>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <string>
#include <thread>
#include <time.h>

using namespace WebCore;
using Kind = MlxDarkImageVerdict::Kind;

// What is let go is written over: who still looks at it finds no old answer.
void* operator new(size_t size)
{
    auto* memory = static_cast<char*>(malloc(size + 16));
    if (!memory)
        abort();
    *reinterpret_cast<size_t*>(memory) = size;
    return memory + 16;
}
void operator delete(void* pointer) noexcept
{
    if (!pointer)
        return;
    auto* memory = static_cast<char*>(pointer) - 16;
    memset(pointer, 0xdd, *reinterpret_cast<size_t*>(memory));
    free(memory);
}
void operator delete(void* pointer, size_t) noexcept { operator delete(pointer); }

static int failures;
static int checked;

static void expect(bool holds, const std::string& what, double value = 0, double wanted = 0)
{
    ++checked;
    if (holds)
        return;
    ++failures;
    printf("FAIL %s: %.3f, wanted %.3f\n", what.c_str(), value, wanted);
}

// This program's processor time so far, in milliseconds.
static double spent()
{
    timespec now;
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &now);
    return now.tv_sec * 1000.0 + now.tv_nsec / 1000000.0;
}

static SkPaint colored(SkColor color)
{
    SkPaint paint;
    paint.setColor(color);
    return paint;
}

static sk_sp<SkImage> drawn(int width, int height, const std::function<uint32_t(int, int)>& at, bool opaque)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32(width, height, opaque ? kOpaque_SkAlphaType : kPremul_SkAlphaType));
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x)
            *bitmap.getAddr32(x, y) = at(x, y);
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

// A layer painted again and again, and the shown colour at a point of it.
struct Layer {
    MlxDarkGround ground;
    SkBitmap pixels;

    double paint(const std::function<void(SkCanvas&)>& painter)
    {
        MlxDarkRecording where;
        where.rect = where.layer = SkRect::MakeWH(1200, 1000);
        where.ground = &ground;
        where.pictures = &mlxDarkPictures;
        MlxDarkPalette palette;
        SkPictureRecorder recorder;
        painter(*recorder.beginRecording(where.rect));
        double start = spent();
        mlxDarkenRecording(recorder, where, palette);
        double took = spent() - start;
        auto picture = recorder.finishRecordingAsPicture();
        // (Not all of ten thousand is painted.)
        pixels.allocPixels(SkImageInfo::MakeN32Premul(200, 200));
        SkCanvas canvas(pixels);
        if (picture->approximateOpCount() < 1000)
            canvas.drawPicture(picture);
        return took;
    }
    SkColor at(int x, int y) const { return pixels.getColor(x, y); }
};

// --- Many on each other ------------------------------------------------------

static void stacked()
{
    constexpr int many = 10000;
    auto logo = drawn(100, 40, [](int x, int y) { return x % 9 < 3 && y % 9 < 6 ? 0xff101010u : 0u; }, false);
    auto photo = drawn(500, 500, [](int x, int y) { return 0xff000000u | ((x * 7919 ^ y * 104729) * 2654435761u >> 8 & 0xffffff); }, true);
    auto dot = drawn(1, 1, [](int, int) { return 0xff101010u; }, false);
    SkPathBuilder outline;
    for (int i = 0; i < 1000; ++i)
        outline.lineTo(300 + (i & 1 ? 200 : 190) * std::cos(i * 0.00628f), 300 + (i & 1 ? 200 : 190) * std::sin(i * 0.00628f));
    outline.moveTo(480, 300);
    for (int i = 0; i < 1000; ++i)
        outline.lineTo(300 + 180 * std::cos(i * -0.00628f), 300 + 180 * std::sin(i * -0.00628f));
    auto land = outline.detach();
    SkPaint fading;
    SkPoint ends[2] = { { 100, 0 }, { 600, 0 } };
    SkColor4f stops[2] = { { 1, 1, 1, 0 }, { 1, 1, 0, 1 } };
    fading.setShader(SkShaders::LinearGradient(ends, { { { stops, 2 }, { }, SkTileMode::kClamp }, { } }));
    SkPaint shadow = colored(SK_ColorBLACK);
    shadow.setImageFilter(SkImageFilters::DropShadowOnly(3, 5, 2, 2, SkColor4f::FromColor(0x80ff0000), nullptr, nullptr));
    auto rounded = SkPath::RRect(SkRect::MakeXYWH(50, 50, 600, 600), 9, 9);

    const struct {
        const char* name;
        std::function<void(SkCanvas&, int)> one;
    } scenes[] = {
        { "films on each other", [](SkCanvas& canvas, int) { canvas.drawRect(SkRect::MakeXYWH(100, 100, 50, 50), colored(0x10336699)); } },
        { "light veils on each other", [](SkCanvas& canvas, int) { canvas.drawRect(SkRect::MakeXYWH(100, 100, 500, 500), colored(0x40ffffff)); } },
        { "gradients on each other", [&](SkCanvas& canvas, int) { canvas.drawRect(SkRect::MakeXYWH(100, 100, 500, 500), fading); } },
        { "transparent pictures on each other", [&](SkCanvas& canvas, int) { canvas.drawImage(logo, 100, 100); } },
        { "outlines of countries on each other", [&](SkCanvas& canvas, int) { canvas.drawPath(land, colored(0xffddeeff)); } },
        { "shadows on a photo", [&](SkCanvas& canvas, int i) { if (!i) canvas.drawImage(photo, 0, 0); canvas.drawRect(SkRect::MakeXYWH(100, 100, 5, 5), shadow); } },
        { "small boxes in one place", [](SkCanvas& canvas, int i) { canvas.drawRect(SkRect::MakeXYWH(64 + i % 12 * 5, 64 + i / 12 % 12 * 5, 4.5f, 4.5f), colored(0xffeeeeee)); } },
        { "cut to a shape each time again", [&](SkCanvas& canvas, int) { canvas.save(); canvas.clipPath(rounded, true); canvas.drawRect(SkRect::MakeXYWH(100, 100, 50, 50), colored(0xffeeeeee)); } },
        { "one pixel often", [&](SkCanvas& canvas, int i) { canvas.drawImage(dot, 100 + i % 100, 100 + i / 100); } },
    };
    for (auto& scene : scenes) {
        Layer layer;
        double took = layer.paint([&](SkCanvas& canvas) {
            canvas.drawColor(SK_ColorWHITE);
            for (int i = 0; i < many; ++i)
                scene.one(canvas, i);
        });
        expect(took < 2000, std::string("ten thousand ") + scene.name + " (ms)", took, 2000);
    }

    // (More films than are looked through one by one, and their colour is
    // what it is when each is: the same as that of one that is as dense.)
    auto shade = [](int films, SkColor color) {
        Layer layer;
        layer.paint([&](SkCanvas& canvas) {
            canvas.drawColor(SK_ColorWHITE);
            for (int i = 0; i < films; ++i)
                canvas.drawRect(SkRect::MakeXYWH(20, 20, 100, 100), colored(color));
        });
        return mlxDarkTone(SkColor4f::FromColor(layer.at(60, 60)));
    };
    auto few = shade(12, 0x08336699), more = shade(40, 0x08336699);
    expect(few.l < 0.45f && more.l < 0.5f && std::abs(few.l - more.l) < 0.15f, "forty films on the page are as dark as twelve", more.l, few.l);
}

// --- What is no number -------------------------------------------------------

static void numbers()
{
    constexpr float infinite = std::numeric_limits<float>::infinity();
    auto picture = drawn(60, 40, [](int x, int y) { return x % 9 < 3 && y % 9 < 6 ? 0xff101010u : 0xffffffffu; }, true);
    SkPaint none;
    SkPoint ends[2] = { { 10, 10 }, { 10, 10 } };
    SkColor4f stops[2] = { SkColors::kWhite, SkColors::kYellow };
    for (float size : { infinite, -infinite, std::numeric_limits<float>::quiet_NaN(), 3e38f, -3e38f, 1e30f, 2147483648.f, 1e-30f, 0.f }) {
        const std::function<void(SkCanvas&)> places[] = {
            [&](SkCanvas& canvas) { canvas.concat(SkMatrix::Scale(size, size)); },
            [&](SkCanvas& canvas) { canvas.concat(SkMatrix::MakeAll(1, size, 0, -size, 1, 0, 0, 0, 1)); },
            [&](SkCanvas& canvas) { canvas.concat(SkMatrix::MakeAll(1, 0, 0, 0, 1, 0, size, size, 1)); },
            [&](SkCanvas& canvas) { canvas.translate(size, -size); },
            [&](SkCanvas& canvas) { canvas.clipRect(SkRect { -size, 0, size, size }); },
        };
        for (auto& place : places) {
            Layer layer;
            for (int turn = 0; turn < 2; ++turn) {
                layer.paint([&](SkCanvas& canvas) {
                    canvas.drawColor(SK_ColorWHITE);
                    canvas.save();
                    place(canvas);
                    for (auto& rect : { SkRect { -size, -size, size, size }, SkRect { 0, 0, size, size }, SkRect { -10, -10, 100, 100 }, SkRect { -1e38f, -1e38f, 1e38f, 1e38f }, SkRect { size, size, 100, 100 } }) {
                        canvas.drawRect(rect, colored(0xffeeeeee));
                        canvas.drawRect(rect, colored(0x60ffffff));
                        canvas.drawPath(SkPath::Oval(rect), colored(0xffddeeff));
                        canvas.drawImageRect(picture, rect, SkSamplingOptions());
                        canvas.drawImageRect(picture, rect, SkRect::MakeXYWH(100, 100, 50, 50), SkSamplingOptions(), nullptr, SkCanvas::kFast_SrcRectConstraint);
                        SkPaint paint;
                        paint.setShader(SkShaders::LinearGradient(ends, { { { stops, 2 }, { }, SkTileMode::kRepeat }, { } }));
                        canvas.drawRect(rect, paint);
                        paint.setShader(picture->makeShader(SkTileMode::kRepeat, SkTileMode::kRepeat, SkSamplingOptions()));
                        canvas.drawRect(rect, paint);
                        SkPictureRecorder tiles;
                        tiles.beginRecording(rect)->drawImage(picture, 0, 0);
                        paint.setShader(tiles.finishRecordingAsPicture()->makeShader(SkTileMode::kRepeat, SkTileMode::kRepeat, SkFilterMode::kLinear, nullptr, &rect));
                        canvas.drawRect(rect, paint);
                    }
                    canvas.restore();
                    SkPaint odd;
                    odd.setColor4f({ size, size, 0.5f, 1 });
                    canvas.drawRect(SkRect::MakeWH(300, 300), odd);
                    canvas.drawRect(SkRect::MakeXYWH(10, 10, 50, 50), colored(0xffeeeeee));
                });
                expect(true, "sizes that are no numbers end");
            }
        }
    }
    // (The place of a thing that goes from the one end of all numbers to the
    // other is where it shows.)
    Layer layer;
    layer.paint([&](SkCanvas& canvas) {
        canvas.drawColor(SK_ColorWHITE);
        canvas.drawRect(SkRect { -infinite, -infinite, infinite, infinite }, colored(0xffeeeeee));
        canvas.drawRect(SkRect { -infinite, -infinite, infinite, infinite }, colored(0x60ffffff));
    });
    auto tone = mlxDarkTone(SkColor4f::FromColor(layer.at(100, 100)));
    expect(tone.l < 0.5f, "a box without end is dark", tone.l, 0.5);
}

// --- What is remembered --------------------------------------------------------

static MlxDarkImagePlace placeOn(SkColor author, SkColor ground)
{
    MlxDarkImagePlace place;
    place.authorGround = SkColor4f::FromColor(author);
    place.ground = SkColor4f::FromColor(ground);
    return place;
}

static void remembered()
{
    // A drawing on white paper, on a ground whose colour is animated.
    mlxDarkImagesForget();
    auto drawing = drawn(1000, 1000, [](int x, int y) { return x % 40 < 3 && y % 30 < 20 && x > 100 && x < 900 && y > 100 && y < 900 ? 0xff101010u : 0xffffffffu; }, true);
    MlxDarkPalette palette;
    auto before = mlxDarkImagesCount();
    for (int i = 0; i < 400; ++i) {
        auto author = SkColor4f::FromColor(0xffc8c8c8 + i % 40 * 0x010000 + i / 40 * 0x100);
        auto ground = palette.color(author, MlxDarkRole::Section, SkColors::kWhite, SkColors::kWhite);
        auto verdict = mlxDarkImage(*drawing, SkRect::Make(drawing->bounds()), placeOn(author.toSkColor(), ground.toSkColor()));
        if (!i)
            expect(verdict.kind == Kind::Turn && verdict.image, "a drawing is turned", static_cast<int>(verdict.kind), static_cast<int>(Kind::Turn));
        if (verdict.image) {
            SkBitmap one;
            one.allocPixels(SkImageInfo::MakeN32Premul(1, 1));
            expect(verdict.image->readPixels(nullptr, one.pixmap(), 121, 125) && mlxDarkTone(SkColor4f::FromColor(one.getColor(0, 0))).l > 0.6f, "its ink is light on each of them");
        }
    }
    auto after = mlxDarkImagesCount();
    expect(after.rememberedBytes <= 24 << 20, "a picture on four hundred grounds, remembered (bytes)", after.rememberedBytes, 24 << 20);
    expect(after.changes - before.changes < 40, "and copied", after.changes - before.changes, 40);

    // A pale layer's image on a ground that is white and grey in turn: on
    // the grey it stays, and the compositor asks while the last copy is yet
    // to be painted.
    auto pale = drawn(200, 200, [](int x, int y) { return ((x - 100) * (x - 100) + (y - 100) * (y - 100)) / 400 % 5 ? 0u : 0xfff2f2f2u; }, false);
    int stays = 0, copies = 0;
    for (int i = 0; i < 12; ++i) {
        const auto ground = SkColor4f::FromColor(0xff1a1c24 + i);
        copies += !!mlxDarkImage(*pale, SkRect::Make(pale->bounds()), { SkColor4f::FromColor(0xfff0f0f0 + i), ground }).image;
        stays += !mlxDarkImage(*pale, SkRect::Make(pale->bounds()), { SkColor4f::FromColor(0xffb0b0b0 + i), ground }).image;
        MlxDarkCompositedImages::liesOn(pale->uniqueID(), SkColor4f::FromColor(0xfff0f0f0 + i), SkColor4f::FromColor(0xff1a1c34 + i));
        if (auto changed = i < 6 ? nullptr : MlxDarkCompositedImages::changed(pale))
            expect(!changed->isLazyGenerated(), "the compositor gets a copy that is painted");
    }
    expect(copies == 12 && stays == 12, "a pale picture is changed on white and stays on grey", copies * 100 + stays, 1212);

    // A picture new with every frame.
    for (int i = 0; i < 3000; ++i) {
        auto frame = drawn(64, 64, [&](int x, int y) { return x % 9 < 3 && y % 9 < 6 && x > 8 && y > 8 && x < 56 && y < 56 ? 0xff101010u + (i & 7) : 0xffffffffu; }, true);
        mlxDarkImage(*frame, SkRect::Make(frame->bounds()), placeOn(SK_ColorWHITE, 0xff1a1c24));
    }
    auto count = mlxDarkImagesCount();
    expect(count.remembered <= 1024 && count.rememberedBytes <= 64 << 20, "a picture new with every frame is let go", count.remembered, 1024);

    // Boxes of one size without end, painted piece by piece.
    MlxDarkGround ground;
    for (int piece = 0; piece < 40; ++piece) {
        std::vector<MlxDarkGround::Area> areas;
        for (int i = 0; i < 1000; ++i)
            areas.push_back({ SkRect::MakeXYWH(i * 4, piece * 4, 3, 3), SK_ColorWHITE, SK_ColorBLACK, SK_ColorWHITE, SK_ColorBLACK, false, false });
        ground.replace(SkRect::MakeXYWH(0, piece * 4, 4000, 4), std::move(areas));
    }
    int known = 0;
    for (int piece = 0; piece < 40; ++piece) {
        for (int i = 0; i < 1000; ++i)
            known += !!ground.at(i * 4 + 1, piece * 4 + 1);
    }
    expect(known <= 4096 && ground.at(1, 39 * 4 + 1), "forty thousand boxes of one size are not all remembered", known, 4096);

    // Two colours that the palette keeps in one place.
    int wrong = 0;
    for (unsigned i = 0; i < 4096; ++i) {
        auto one = SkColor4f::FromColor(0xff000000 | i * 0x10101f), other = SkColor4f::FromColor(0xff000000 | i * 0x0f1e2d);
        wrong += std::abs(palette.tone(one).contrast(palette.tone(other)) - mlxDarkTone(SkColor4f::FromColor(one.toSkColor())).contrast(mlxDarkTone(SkColor4f::FromColor(other.toSkColor())))) > 0.01f;
    }
    expect(!wrong, "the contrast of two colours", wrong, 0);
}

// --- Pictures ------------------------------------------------------------------

static void pictures()
{
    // Bars like a code's, very many.
    for (int width : { 4000, 90000 }) {
        auto bars = drawn(width, 40, [](int x, int y) {
            static const char middle[] = "10111010";
            int column = x % 8, row = y % 9;
            return (row == 0 || row == 6 ? column < 7 : row == 1 || row == 5 ? !column || column == 6 : row < 7 && middle[column] == '1') ? 0xff000000u : 0xffffffffu;
        }, true);
        double start = spent();
        mlxDarkImage(*bars, SkRect::Make(bars->bounds()), placeOn(SK_ColorWHITE, 0xff1a1c24));
        expect(spent() - start < 1000, "a picture of " + std::to_string(width / 8) + " finder patterns is looked at (ms)", spent() - start, 1000);
    }
    // The same picture, wide and wider, is as light.
    float lightness = 0;
    for (int width : { 2000, 6000, 16000 }) {
        auto wide = drawn(width, 200, [](int x, int y) { return x % 40 < 3 && y % 30 < 20 && y > 20 && y < 180 ? 0xff101010u : 0xffffffffu; }, true);
        SkPixmap map;
        wide->peekPixels(&map);
        auto look = mlxLookAtPixels({ static_cast<const uint32_t*>(map.addr()), width, 200, width, false, true, true });
        if (width == 2000)
            lightness = look.lightness;
        expect(std::abs(look.lightness - lightness) < 0.02f, "a picture " + std::to_string(width) + " wide is as light as one of 2000", look.lightness, lightness);
    }
}

// --- Two threads -----------------------------------------------------------------

// What the pass was told of a vector image stays while the compositor's
// thread looks at so many pictures that nothing else is remembered.
static void threads()
{
    mlxDarkImagesForget();
    SkBitmap logo;
    logo.allocPixels(SkImageInfo::MakeN32Premul(64, 64));
    logo.eraseColor(SK_ColorTRANSPARENT);
    logo.erase(SK_ColorBLACK, SkIRect::MakeXYWH(10, 10, 30, 6));
    logo.erase(0xff202060, SkIRect::MakeXYWH(10, 26, 40, 6));
    const MlxDarkPixels pixels { logo.getAddr32(0, 0), 64, 64, 64, false, true, false };
    const auto place = placeOn(SK_ColorWHITE, 0xff1a1c24);
    std::atomic<bool> done { false };
    std::thread compositor([&] {
        while (!done.load()) {
            auto image = drawn(4, 4, [](int, int) { return 0xffffffffu; }, true);
            MlxDarkCompositedImages::changed(image);
        }
    });
    int told = 0, dark = 0;
    double start = spent();
    for (uint64_t key = 1; spent() - start < 1500; ++key) {
        auto verdict = mlxDarkVectorImage(mlxDarkRememberVectorImage(key % 7 + 1, pixels), place);
        if (!verdict)
            continue;
        ++told;
        // (As many shapes as it takes for all else to be let go.)
        for (int i = 0; i < 400; ++i)
            dark += mlxDarkTone(verdict->changed(SkColor4f::FromColor(0xff000000 | (i & 31)))).l < 0.5f;
    }
    done = true;
    compositor.join();
    expect(told > 10, "vector images were told while others are looked at", told, 10);
    expect(!dark, "and their dark ink is light", dark, 0);

    // The same without a race.
    auto verdict = mlxDarkVectorImage(mlxDarkRememberVectorImage(1, pixels), place);
    for (int i = 0; i < 1100; ++i) {
        auto image = drawn(4, 4, [](int, int) { return 0xffffffffu; }, true);
        mlxDarkImage(*image, SkRect::Make(image->bounds()), place);
    }
    expect(verdict && mlxDarkTone(verdict->changed(SkColors::kBlack)).l > 0.5f, "what was told of a vector image outlives its place among the remembered");
}

int main()
{
    setvbuf(stdout, nullptr, _IOLBF, 0);
    numbers();
    pictures();
    remembered();
    threads();
    stacked();
    printf("%d checks, %d failed\n", checked, failures);
    return failures ? 1 : 0;
}

// What pictures become on a page that is painted dark (port/platform/
// graphics/mlx/MlxDarkImages.h, MlxDarkPixels.h), on pictures drawn here:
// logos, icons, charts, screenshots, products on white, photos, textures,
// codes for scanners, signatures, maps. Each is given to the port as an
// SkImage, painted on the dark ground as the pass over the recording does
// it, and its pixels are looked at. Also: a picture is looked at once and
// changed once, a canvas does not flicker, and --times: what it costs;
// --pictures DIR: before and after, as PPM files. images.sh builds and runs it.
#include "config.h"
#include "MlxDarkColors.h"
#include "MlxDarkGround.h"
#include "MlxDarkImages.h"
#include "MlxDarkPixels.h"

#include "include/core/SkBitmap.h"
#include "include/core/SkCanvas.h"
#include "include/core/SkColorFilter.h"
#include "include/core/SkImage.h"
#include "include/core/SkPathBuilder.h"
#include "include/core/SkPicture.h"
#include "include/core/SkPictureRecorder.h"
#include "include/core/SkRRect.h"
#include "include/core/SkShader.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <functional>
#include <stdio.h>
#include <string.h>
#include <string>
#include <thread>
#include <vector>

using namespace WebCore;
using Kind = MlxDarkImageVerdict::Kind;

static int failures;
static int checked;

static void expect(bool holds, const std::string& what, double value = 0, double wanted = 0)
{
    ++checked;
    if (holds)
        return;
    if (++failures <= 60)
        printf("FAIL %s: %.3f, wanted %.3f\n", what.c_str(), value, wanted);
}

static const char* nameOf(Kind kind)
{
    static const char* const names[] = { "leave", "calm", "lift", "turn", "cut-out", "darken", "tint", "plate", "flat" };
    return names[static_cast<int>(kind)];
}

static constexpr SkColor darkGround = 0xff1a1c24;
static MlxDarkTone tone(SkColor color) { return mlxDarkTone(SkColor4f::FromColor(color)); }
static float contrast(SkColor one, SkColor other) { return tone(one).contrast(tone(other)); }

// The same numbers on every run.
struct Chance {
    uint32_t state { 1 };
    uint32_t next()
    {
        state ^= state << 13;
        state ^= state >> 17;
        state ^= state << 5;
        return state;
    }
    int below(int most) { return static_cast<int>(next() % most); }
    float part() { return (next() & 0xffff) / 65536.f; }
};

// --- Drawing the pictures ------------------------------------------------

static SkPaint ink(SkColor color, float stroke = 0)
{
    SkPaint paint;
    paint.setAntiAlias(true);
    paint.setColor(color);
    if (stroke > 0) {
        paint.setStyle(SkPaint::kStroke_Style);
        paint.setStrokeWidth(stroke);
        paint.setStrokeCap(SkPaint::kRound_Cap);
        paint.setStrokeJoin(SkPaint::kRound_Join);
    }
    return paint;
}

using Draw = std::function<void(SkCanvas&)>;

static sk_sp<SkImage> made(int width, int height, SkColor ground, const Draw& draw)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32(width, height, SkColorGetA(ground) == 255 ? kOpaque_SkAlphaType : kPremul_SkAlphaType));
    bitmap.eraseColor(ground);
    SkCanvas canvas(bitmap);
    draw(canvas);
    bitmap.setImmutable();
    return bitmap.asImage();
}

static SkBitmap copyOf(const SkImage& image)
{
    SkPixmap map;
    SkBitmap bitmap;
    bitmap.allocPixels(image.imageInfo());
    if (image.peekPixels(&map))
        bitmap.writePixels(map);
    else {
        bitmap.eraseColor(SK_ColorTRANSPARENT);
        image.readPixels(static_cast<GrDirectContext*>(nullptr), bitmap.pixmap(), 0, 0);
    }
    return bitmap;
}

// What a JPEG does: small dirt in the blocks of eight that have an edge.
static sk_sp<SkImage> dirty(const sk_sp<SkImage>& image, int strength = 7)
{
    auto bitmap = copyOf(*image);
    Chance chance { 77 };
    for (int top = 0; top < bitmap.height(); top += 8) {
        for (int left = 0; left < bitmap.width(); left += 8) {
            int right = std::min(left + 8, bitmap.width()), bottom = std::min(top + 8, bitmap.height());
            int low = 255, high = 0;
            for (int y = top; y < bottom; ++y) {
                for (int x = left; x < right; ++x) {
                    int value = SkColorGetG(bitmap.getColor(x, y));
                    low = std::min(low, value);
                    high = std::max(high, value);
                }
            }
            if (high - low < 40)
                continue;
            for (int y = top; y < bottom; ++y) {
                for (int x = left; x < right; ++x) {
                    SkColor color = bitmap.getColor(x, y);
                    int step = chance.below(2 * strength + 1) - strength;
                    auto moved = [&](int value) { return std::clamp(value + step, 0, 255); };
                    *bitmap.getAddr32(x, y) = SkPreMultiplyColor(SkColorSetRGB(moved(SkColorGetR(color)), moved(SkColorGetG(color)), moved(SkColorGetB(color))));
                }
            }
        }
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

// Letters of strokes, in a box of 4 by 6: enough to look like writing.
static void letter(SkCanvas& canvas, char which, float x, float y, float size, const SkPaint& paint)
{
    static const struct { char name; const char* lines; } shapes[] = {
        { 'A', "0626 4626 1434" }, { 'E', "4000 0006 0646 0333" }, { 'H', "0006 4046 0343" }, { 'I', "2026" }, { 'K', "0006 4003 0346" },
        { 'L', "0006 0646" }, { 'M', "0600 0023 2340 4046" }, { 'N', "0600 0046 4640" }, { 'O', "0040 4046 4606 0600" }, { 'P', "0600 0040 4043 4303" },
        { 'R', "0600 0040 4043 4303 0346" }, { 'S', "4000 0003 0343 4346 4606" }, { 'T', "0040 2026" }, { 'V', "0026 2640" }, { 'X', "0046 4006" }, { 'Z', "0040 4006 0646" },
        { '1', "2026" }, { '2', "0040 4043 4303 0306 0646" }, { '4', "0003 0343 4046" }, { '7', "0040 4016" },
    };
    float unit = size / 6;
    for (auto& shape : shapes) {
        if (shape.name != which)
            continue;
        for (const char* at = shape.lines; *at; at += at[4] ? 5 : 4)
            canvas.drawLine(x + (at[0] - '0') * unit, y + (at[1] - '0') * unit, x + (at[2] - '0') * unit, y + (at[3] - '0') * unit, paint);
    }
}

static void write(SkCanvas& canvas, const char* text, float x, float y, float size, SkColor color, float weight = 0.13f)
{
    auto paint = ink(color, std::max(1.f, size * weight));
    for (; *text; ++text, x += size * 0.95f)
        letter(canvas, *text, x, y, size, paint);
}

static void paragraph(SkCanvas& canvas, SkRect box, float size, SkColor color)
{
    static const char alphabet[] = "AEHIKLMNOPRSTVXZ";
    Chance chance { 5 };
    auto paint = ink(color, std::max(1.f, size * 0.13f));
    for (float y = box.fTop; y + size <= box.fBottom; y += size * 1.8f) {
        for (float x = box.fLeft; x + size <= box.fRight; x += size * 0.95f) {
            if (chance.below(6))
                letter(canvas, alphabet[chance.below(16)], x, y, size, paint);
        }
    }
}

static Draw wordmark(SkColor sign, SkColor text)
{
    return [=](SkCanvas& canvas) {
        canvas.drawCircle(24, 24, 15, ink(sign, 7));
        write(canvas, "NORTHLANE", 54, 14, 20, text);
    };
}

static Draw chart(bool ground)
{
    return [=](SkCanvas& canvas) {
        if (ground)
            canvas.drawColor(SK_ColorWHITE);
        for (int i = 0; i < 6; ++i) {
            canvas.drawLine(50, 40 + i * 32.f, 380, 40 + i * 32.f, ink(0xffd0d0d0, 1));
            write(canvas, i & 1 ? "24" : "17", 18, 35 + i * 32.f, 10, 0xff333333);
        }
        static const int heights[] = { 90, 130, 60, 150, 110, 45 };
        for (int i = 0; i < 6; ++i)
            canvas.drawRect(SkRect::MakeXYWH(66 + i * 52.f, 200 - heights[i], 34, heights[i]), ink(i & 1 ? 0xffd62728 : 0xff1f3fb4));
        canvas.drawLine(50, 200, 380, 200, ink(SK_ColorBLACK, 2));
        write(canvas, "SALES IN MILLIONS", 80, 10, 14, SK_ColorBLACK);
        write(canvas, "A", 78, 212, 11, SK_ColorBLACK);
        write(canvas, "LATER", 220, 212, 11, SK_ColorBLACK);
    };
}

// Light, shades and small detail everywhere.
static sk_sp<SkImage> photo(int width, int height, float bright = 0)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32(width, height, kOpaque_SkAlphaType));
    Chance chance { 3 };
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            float u = static_cast<float>(x) / width, v = static_cast<float>(y) / height;
            float hills = 0.55f + 0.12f * std::sin(u * 9) + 0.05f * std::sin(u * 31 + 1);
            float light = v < hills ? 0.62f + 0.3f * (1 - v) : 0.24f + 0.25f * std::sin(u * 40 + v * 23) * std::sin(v * 57) + 0.2f * v;
            light += (chance.part() - 0.5f) * 0.06f;
            float r = v < hills ? light * 0.82f : light * 0.8f, g = v < hills ? light * 0.92f : light, b = v < hills ? light : light * 0.5f;
            auto channel = [&](float c) { return static_cast<int>(std::clamp(c * (1 - bright) + bright * (0.93f + 0.07f * c), 0.f, 1.f) * 255); };
            *bitmap.getAddr32(x, y) = SkPreMultiplyColor(SkColorSetRGB(channel(r), channel(g), channel(b)));
        }
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

// A photo of many colours that run into each other.
static sk_sp<SkImage> flowers(int width, int height)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32(width, height, kOpaque_SkAlphaType));
    Chance chance { 11 };
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            float u = static_cast<float>(x) / width * 7, v = static_cast<float>(y) / height * 5;
            float grain = (chance.part() - 0.5f) * 0.05f;
            auto channel = [&](float phase) {
                float c = 0.42f + 0.22f * std::sin(u * 2.1f + v + phase) + 0.18f * std::sin(v * 2.7f - u * 1.3f + phase * 2);
                return static_cast<int>(std::clamp(c + grain, 0.f, 1.f) * 255);
            };
            *bitmap.getAddr32(x, y) = SkPreMultiplyColor(SkColorSetRGB(channel(0), channel(1.9f), channel(4)));
        }
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

// A shaded ball with a soft shadow on white.
static constexpr float ballX = 150, ballY = 130, ballRadius = 80;
static sk_sp<SkImage> product(SkColor4f body)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32(300, 300, kOpaque_SkAlphaType));
    for (int y = 0; y < 300; ++y) {
        for (int x = 0; x < 300; ++x) {
            float dx = x + 0.5f - ballX, dy = y + 0.5f - ballY;
            float far = std::sqrt(dx * dx + dy * dy);
            float shadow = std::sqrt(dx * dx / 4 + (dy - 95) * (dy - 95) * 4) / 60;
            float ground = 1 - 0.4f * std::clamp(1 - shadow, 0.f, 1.f) * std::clamp(1 - shadow, 0.f, 1.f);
            float shine = std::clamp(1 - std::sqrt((dx + 28) * (dx + 28) + (dy + 30) * (dy + 30)) / 110, 0.f, 1.f);
            float cover = std::clamp(ballRadius - far + 0.5f, 0.f, 1.f);
            auto channel = [&](float c) { return static_cast<int>(std::clamp((c * (0.35f + 0.9f * shine) + 0.35f * shine * shine) * cover + ground * (1 - cover), 0.f, 1.f) * 255 + 0.5f); };
            *bitmap.getAddr32(x, y) = SkPreMultiplyColor(SkColorSetRGB(channel(body.fR), channel(body.fG), channel(body.fB)));
        }
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

static sk_sp<SkImage> texture(int width, int height, SkColor base, int strength)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::MakeN32(width, height, kOpaque_SkAlphaType));
    Chance chance { 11 };
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            int step = ((x + y) & 7) < 2 ? -strength : chance.below(strength) - strength / 2;
            auto channel = [&](int c) { return std::clamp(c + step, 0, 255); };
            *bitmap.getAddr32(x, y) = SkPreMultiplyColor(SkColorSetRGB(channel(SkColorGetR(base)), channel(SkColorGetG(base)), channel(SkColorGetB(base))));
        }
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

// A QR code's modules (25 a side): its three finders, timing and alignment
// patterns, the rest by chance.
static constexpr int modules = 25;
static bool moduleAt(int x, int y)
{
    auto finder = [](int x, int y) {
        int ring = std::max(std::abs(x - 3), std::abs(y - 3));
        return ring == 3 || ring <= 1;
    };
    if (x < 8 && y < 8)
        return x < 7 && y < 7 && finder(x, y);
    if (x > modules - 9 && y < 8)
        return x > modules - 8 && y < 7 && finder(x - modules + 7, y);
    if (x < 8 && y > modules - 9)
        return x < 7 && y > modules - 8 && finder(x, y - modules + 7);
    if (x == 6 || y == 6)
        return !((x + y) & 1);
    if (std::abs(x - 18) <= 2 && std::abs(y - 18) <= 2)
        return std::max(std::abs(x - 18), std::abs(y - 18)) != 1;
    Chance chance { static_cast<uint32_t>(x * 7919 + y * 104729 + 13) };
    for (int i = 0; i < 6; ++i)
        chance.next();
    return chance.below(100) < 48;
}
static Draw code(float module, float quiet)
{
    return [=](SkCanvas& canvas) {
        SkPaint paint;
        for (int y = 0; y < modules; ++y) {
            for (int x = 0; x < modules; ++x) {
                if (moduleAt(x, y))
                    canvas.drawRect(SkRect::MakeXYWH((quiet + x) * module, (quiet + y) * module, module, module), paint);
            }
        }
    };
}
static void bars(SkCanvas& canvas)
{
    Chance chance { 21 };
    for (float x = 24; x < 250;) {
        float width = 2.f * (1 + chance.below(3));
        canvas.drawRect(SkRect::MakeXYWH(x, 12, width, 70), SkPaint());
        x += width + 2 * (1 + chance.below(3));
    }
    write(canvas, "4 1712 2471", 60, 88, 10, SK_ColorBLACK);
}

static void signature(SkCanvas& canvas, SkColor color)
{
    SkPathBuilder path;
    path.moveTo(20, 70);
    path.cubicTo(60, -10, 50, 110, 80, 60);
    path.cubicTo(100, 30, 110, 90, 130, 55);
    path.cubicTo(150, 20, 150, 100, 180, 60);
    path.cubicTo(200, 35, 210, 80, 280, 40);
    canvas.drawPath(path.detach(), ink(color, 2.2f));
    canvas.drawLine(30, 92, 250, 84, ink(color, 1.6f));
}

static void map(SkCanvas& canvas, float width, float height)
{
    canvas.drawColor(0xfff2efe9);
    Chance chance { 9 };
    for (int i = 0; i < 14; ++i)
        canvas.drawRect(SkRect::MakeXYWH(chance.part() * width, chance.part() * height, 30 + chance.part() * width / 3, 30 + chance.part() * height / 3), ink(i % 3 ? 0xffcdebb0 : 0xffaad3df));
    for (int i = 0; i < 10; ++i) {
        SkPoint from { chance.part() * width, 0 }, to { chance.part() * width, height };
        if (i & 1) {
            from = { 0, chance.part() * height };
            to = { width, chance.part() * height };
        }
        canvas.drawLine(from, to, ink(0xffc8b8a0, i % 4 ? 5 : 11));
        canvas.drawLine(from, to, ink(i % 4 ? 0xffffffff : 0xfff9b29c, i % 4 ? 3.5f : 9));
    }
    for (int i = 0; i < 8; ++i)
        write(canvas, i & 1 ? "HALLE" : "NORTH", chance.part() * width * 0.8f, chance.part() * height * 0.9f, 8, 0xff444444);
}

static void icon(SkCanvas& canvas, int size, SkColor color)
{
    float unit = size / 24.f;
    auto paint = ink(color, std::max(1.f, 2 * unit));
    canvas.drawCircle(10 * unit, 10 * unit, 6 * unit, paint);
    canvas.drawLine(14.5f * unit, 14.5f * unit, 21 * unit, 21 * unit, paint);
}

// --- How it is shown ---------------------------------------------------------

struct Shown {
    MlxDarkImageVerdict verdict;
    SkBitmap page; // the picture as it is painted, on the ground

    SkColor at(int x, int y) const { return page.getColor(x, y); }
};

static MlxDarkImagePlace placeOn(SkColor author = SK_ColorWHITE, SkColor ground = darkGround)
{
    MlxDarkImagePlace place;
    place.authorGround = SkColor4f::FromColor(author);
    place.ground = SkColor4f::FromColor(ground);
    return place;
}

static Shown shownAt(const sk_sp<SkImage>& image, const MlxDarkImagePlace& place, SkRect source = SkRect::MakeEmpty())
{
    Shown shown;
    if (source.isEmpty())
        source = SkRect::Make(image->bounds());
    shown.verdict = mlxDarkImage(*image, source, place);
    shown.page.allocPixels(SkImageInfo::MakeN32(image->width(), image->height(), kOpaque_SkAlphaType));
    shown.page.eraseColor(place.ground.toSkColor());
    SkCanvas canvas(shown.page);
    SkPaint paint;
    paint.setAlphaf(shown.verdict.alpha);
    if (shown.verdict.image)
        expect(shown.verdict.image->dimensions() == image->dimensions(), "a changed picture has its size");
    canvas.drawImage(shown.verdict.image ? shown.verdict.image : image, 0, 0, SkSamplingOptions(), &paint);
    return shown;
}

static std::string picturesDirectory;

// The author's page beside the dark one.
static void writePictures(const std::string& name, const SkBitmap& before, SkColor ground, const SkBitmap& after)
{
    int width = before.width(), height = before.height();
    SkBitmap both;
    both.allocPixels(SkImageInfo::MakeN32(width * 2, height, kOpaque_SkAlphaType));
    both.eraseColor(ground);
    SkCanvas canvas(both);
    canvas.drawImage(before.asImage(), 0, 0);
    canvas.drawImage(after.asImage(), width, 0);
    FILE* file = fopen((name + ".ppm").c_str(), "wb");
    if (!file)
        return;
    fprintf(file, "P6 %d %d 255\n", width * 2, height);
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width * 2; ++x) {
            SkColor color = both.getColor(x, y);
            fputc(SkColorGetR(color), file);
            fputc(SkColorGetG(color), file);
            fputc(SkColorGetB(color), file);
        }
    }
    fclose(file);
}

static Shown judged(const char* name, const sk_sp<SkImage>& image, std::initializer_list<Kind> wanted, const MlxDarkImagePlace& place = placeOn(), SkRect source = SkRect::MakeEmpty())
{
    auto before = copyOf(*image);
    auto shown = shownAt(image, place, source);
    bool fine = std::find(wanted.begin(), wanted.end(), shown.verdict.kind) != wanted.end();
    ++checked;
    if (!fine) {
        ++failures;
        printf("FAIL %s: %s, wanted", name, nameOf(shown.verdict.kind));
        for (auto kind : wanted)
            printf(" %s", nameOf(kind));
        printf("\n");
    }
    // The page's own picture is never touched.
    auto after = copyOf(*image);
    expect(!memcmp(before.getPixels(), after.getPixels(), before.computeByteSize()), std::string(name) + ": the original is as it was");
    if (!picturesDirectory.empty()) {
        printf("%-24s %s\n", name, nameOf(shown.verdict.kind));
        writePictures(picturesDirectory + "/" + name, before, place.authorGround.toSkColor(), shown.page);
    }
    return shown;
}

// The pixels where the author's picture is as dark as INK, or darker: how
// they stand out from the ground now (the least of nearly all of them).
static float inkContrast(const sk_sp<SkImage>& image, const Shown& shown, SkColor ground = darkGround, SkIRect box = SkIRect::MakeEmpty())
{
    auto before = copyOf(*image);
    if (box.isEmpty())
        box = image->bounds();
    std::vector<float> found;
    for (int y = box.fTop; y < box.fBottom; ++y) {
        for (int x = box.fLeft; x < box.fRight; ++x) {
            SkColor color = before.getColor(x, y);
            if (SkColorGetA(color) > 250 && tone(color).l < 0.45f)
                found.push_back(contrast(shown.at(x, y), ground));
        }
    }
    if (found.empty())
        return 0;
    std::sort(found.begin(), found.end());
    return found[found.size() / 20];
}

static float hueOf(SkColor color)
{
    auto t = tone(color);
    return std::atan2(t.b, t.a) * 57.29578f;
}

static float hueApart(SkColor one, SkColor other)
{
    float apart = std::fabs(hueOf(one) - hueOf(other));
    return std::min(apart, 360 - apart);
}

// --- The pictures ------------------------------------------------------------

static void logos()
{
    auto black = made(260, 48, SK_ColorTRANSPARENT, wordmark(SK_ColorBLACK, SK_ColorBLACK));
    auto shown = judged("logo-black", black, { Kind::Lift });
    expect(inkContrast(black, shown) > 9, "a black logo is light", inkContrast(black, shown), 9);
    expect(shown.at(0, 0) == darkGround, "a black logo has no box");

    auto navy = made(260, 48, SK_ColorTRANSPARENT, wordmark(0xff12235c, 0xff12235c));
    shown = judged("logo-navy", navy, { Kind::Lift });
    expect(inkContrast(navy, shown) > 3.8f, "a navy logo can be read", inkContrast(navy, shown), 3.8);
    SkColor letterNow = shown.at(24 + 15, 24);
    expect(hueApart(letterNow, 0xff12235c) < 12, "a navy logo is still blue", hueApart(letterNow, 0xff12235c), 12);

    auto mixed = made(260, 48, SK_ColorTRANSPARENT, wordmark(0xffe8590c, 0xff222222));
    shown = judged("logo-mixed", mixed, { Kind::Lift });
    expect(shown.at(39, 24) == 0xffe8590c, "a logo's orange sign stays");
    expect(inkContrast(mixed, shown) > 7, "a logo's dark letters are light", inkContrast(mixed, shown), 7);

    judged("logo-orange", made(260, 48, SK_ColorTRANSPARENT, wordmark(0xffe8590c, 0xffe8590c)), { Kind::Leave });
    // (A logo made for a dark page, whatever it lay on.)
    judged("logo-white", made(260, 48, SK_ColorTRANSPARENT, wordmark(SK_ColorWHITE, SK_ColorWHITE)), { Kind::Leave, Kind::Tint, Kind::Darken }, placeOn(0xffe8e8e8));

    auto badge = made(200, 60, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        canvas.drawRRect(SkRRect::MakeRectXY(SkRect::MakeWH(200, 60), 12, 12), ink(0xff1b1b1b));
        write(canvas, "NORTHLANE", 14, 20, 20, SK_ColorWHITE);
    });
    shown = judged("badge", badge, { Kind::Lift, Kind::Leave });
    expect(contrast(SK_ColorWHITE, shown.at(6, 30)) > 10, "a badge's writing is read against it", contrast(SK_ColorWHITE, shown.at(6, 30)), 10);

    auto draw = wordmark(0xffc92a2a, 0xff111111);
    auto white = dirty(made(260, 48, SK_ColorWHITE, draw));
    shown = judged("logo-on-white", white, { Kind::Turn });
    expect(shown.at(250, 46) == darkGround, "a logo's white paper is gone");
    expect(inkContrast(white, shown) > 8, "a logo on white: its letters", inkContrast(white, shown), 8);
    SkColor sign = shown.at(24, 9);
    expect(hueApart(sign, 0xffc92a2a) < 15 && contrast(sign, darkGround) > 2.5f, "a logo on white: its red sign", hueApart(sign, 0xffc92a2a), 15);
    // The JPEG's dirt round the letters: not to be seen.
    auto clean = copyOf(*made(260, 48, SK_ColorWHITE, draw));
    float most = 0;
    for (int y = 0; y < 48; ++y) {
        for (int x = 0; x < 260; ++x) {
            if (clean.getColor(x, y) == SK_ColorWHITE)
                most = std::max(most, contrast(shown.at(x, y), darkGround));
        }
    }
    expect(most < 1.12f, "a logo on white: no dirt round it", most, 1.12);

    // White on a grey page it is a white box, which stays one: the shade a
    // box has there, and the same when such a box lies under it (WebCore
    // paints that only until it knows the picture).
    for (SkColor page : { 0xfff5f5f5, 0xffe9ecef, 0xffe8f1fb }) {
        SkColor ground = mlxDarkColor(SkColor4f::FromColor(page), MlxDarkRole::Section, SkColors::kWhite, SkColor4f::FromColor(darkGround)).toSkColor();
        SkColor box = mlxDarkColor(SkColors::kWhite, MlxDarkRole::Object, SkColor4f::FromColor(page), SkColor4f::FromColor(ground)).toSkColor();
        shown = judged("logo-on-grey", white, { Kind::Turn }, placeOn(page, ground));
        expect(shown.at(250, 46) == box && (page == 0xffe8f1fb || tone(box).l > tone(ground).l + 0.01f), "a white logo on a grey page is a card", tone(shown.at(250, 46)).l, tone(box).l);
        expect(shown.verdict.color.toSkColor() == box && shown.verdict.image->isOpaque(), "and a ground of that colour", tone(shown.verdict.color.toSkColor()).l, tone(box).l);
        auto within = shownAt(white, placeOn(SK_ColorWHITE, box));
        int apart = 0;
        for (int y = 0; y < 48; ++y) {
            for (int x = 0; x < 260; ++x) {
                SkColor one = shown.at(x, y), other = within.at(x, y);
                for (int shift : { 0, 8, 16 })
                    apart = std::max<int>(apart, std::abs(static_cast<int>(one >> shift & 255) - static_cast<int>(other >> shift & 255)));
            }
        }
        expect(apart <= 1, "whether or not a card is under it", apart, 1);
    }
    shown = judged("logo-on-darker", white, { Kind::Turn }, placeOn(0xff9aa4b0, 0xff3a4048));
    expect(shown.at(250, 46) == 0xff3a4048, "on a grey that is none of a page's it lies on that");
}

// An office's logo: an upright flag, black over red over gold, between a
// sign and two lines of black letters.
static constexpr SkColor flagBlack = 0xff111111, flagRed = 0xffdd0000, flagGold = 0xffffcc00;
static const SkRect flagStripe = SkRect::MakeXYWH(60, 6, 7, 26);
static const SkRect flagLetters = SkRect::MakeXYWH(78, 12, 150, 58);
static void officeLogo(SkCanvas& canvas)
{
    SkPathBuilder sign;
    sign.moveTo(8, 20).lineTo(26, 30).lineTo(44, 20).lineTo(36, 52).lineTo(26, 74).lineTo(16, 52).close();
    canvas.drawPath(sign.detach(), ink(flagBlack));
    canvas.drawRect(flagStripe, ink(flagBlack));
    canvas.drawRect(flagStripe.makeOffset(0, 26), ink(flagRed));
    canvas.drawRect(flagStripe.makeOffset(0, 52), ink(flagGold));
    write(canvas, "MINISTER", 78, 12, 18, flagBlack);
    write(canvas, "THE TESTS", 78, 48, 18, flagBlack);
}

// Someone in a red jacket and blue trousers: hair, a bag, a telephone and
// shoes are black.
static void someone(SkCanvas& canvas)
{
    canvas.drawRRect(SkRRect::MakeRectXY(SkRect::MakeXYWH(45, 9, 50, 46), 18, 18), ink(0xff17130f));
    canvas.drawCircle(70, 38, 19, ink(0xffffc9a3));
    canvas.drawRect(SkRect::MakeXYWH(62, 52, 16, 10), ink(0xfff2b48c));
    canvas.drawRRect(SkRRect::MakeRectXY(SkRect::MakeXYWH(44, 60, 52, 76), 10, 10), ink(0xffd7263d));
    canvas.drawRect(SkRect::MakeXYWH(62, 60, 16, 76), ink(0xfff4f4f0));
    canvas.drawRRect(SkRRect::MakeRectXY(SkRect::MakeXYWH(32, 66, 14, 56), 5, 5), ink(0xffa31d2f));
    canvas.drawRRect(SkRRect::MakeRectXY(SkRect::MakeXYWH(94, 66, 14, 44), 5, 5), ink(0xffa31d2f));
    canvas.drawCircle(102, 114, 7, ink(0xffffc9a3));
    canvas.drawRect(SkRect::MakeXYWH(94, 116, 18, 30), ink(0xff2f9e44));
    canvas.drawRect(SkRect::MakeXYWH(48, 136, 20, 84), ink(0xff2d7dd2));
    canvas.drawRect(SkRect::MakeXYWH(72, 136, 20, 84), ink(0xff97cc04));
    canvas.drawRect(SkRect::MakeXYWH(40, 220, 28, 12), ink(0xff17130f));
    canvas.drawRect(SkRect::MakeXYWH(72, 220, 28, 12), ink(0xff17130f));
}

// What is no ink: a flag's stripe, strong colours, black in a picture of
// many colours; and white that is the page's.
static void flagsAndFigures()
{
    auto shown = judged("flag", made(236, 86, SK_ColorTRANSPARENT, officeLogo), { Kind::Lift });
    SkColor stripe = shown.at(63, 18);
    expect(contrast(stripe, darkGround) > 1.3f && contrast(stripe, darkGround) < 3, "a flag's black stripe is dark, and seen", contrast(stripe, darkGround), 3);
    expect(shown.at(63, 44) == flagRed && shown.at(63, 70) == flagGold, "a flag's red and gold stay");
    expect(contrast(shown.at(26, 50), darkGround) > 7, "the sign beside a flag is light", contrast(shown.at(26, 50), darkGround), 7);

    // A round black sticker: a card on the page, its writing read against it.
    auto sticker = made(120, 120, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        canvas.drawCircle(60, 60, 56, ink(0xff231f20));
        canvas.drawCircle(60, 26, 8, ink(0xff7d4698));
        write(canvas, "SEASIDE", 24, 50, 16, SK_ColorWHITE);
        write(canvas, "WALKS", 34, 72, 16, SK_ColorWHITE);
    });
    shown = judged("badge-round", sticker, { Kind::Lift });
    expect(contrast(shown.at(60, 100), darkGround) > 1.15f && contrast(SK_ColorWHITE, shown.at(60, 100)) > 10, "a black sticker is dark, and seen", contrast(shown.at(60, 100), darkGround), 1.15);

    // A blue round sign with white in it, and a flag.
    auto round = made(120, 120, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        canvas.drawCircle(60, 60, 56, ink(0xff003399));
        write(canvas, "SEA", 34, 50, 20, SK_ColorWHITE);
    });
    shown = judged("sign-blue", round, { Kind::Lift, Kind::Leave });
    expect(shown.at(60, 20) == 0xff003399, "a blue sign is the blue it was");

    auto figure = made(140, 240, SK_ColorTRANSPARENT, someone);
    shown = judged("someone", figure, { Kind::Lift, Kind::Leave });
    expect(shown.at(70, 13) == 0xff17130f, "black hair round a face stays");
    float shoe = contrast(shown.at(54, 226), darkGround);
    expect(shoe > 1.3f && shoe < 3, "a black shoe with nothing round it is seen, and dark", shoe, 3);
    expect(shown.at(58, 180) == 0xff2d7dd2 && shown.at(50, 100) == 0xffd7263d, "and the colours do");

    auto heart = made(64, 64, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        auto path = SkPathBuilder().moveTo(32, 56).cubicTo(-6, 30, 10, 6, 32, 20).cubicTo(54, 6, 70, 30, 32, 56).close().detach();
        canvas.drawPath(path, ink(SK_ColorWHITE));
        canvas.drawPath(path, ink(0xff111111, 3));
    });
    shown = judged("heart", heart, { Kind::Turn });
    expect(contrast(shown.at(32, 36), darkGround) < 1.05f, "a heart's white inside is the ground", contrast(shown.at(32, 36), darkGround), 1.05);
    expect(contrast(shown.at(32, 20), darkGround) > 7, "a heart's line is light", contrast(shown.at(32, 20), darkGround), 7);
    shown = judged("heart-on-blue", heart, { Kind::Lift }, placeOn(0xffa5c8ff, 0xff1d2b44));
    expect(shown.at(32, 36) == SK_ColorWHITE, "on a blue page it is white, and stays");

    // White letters in a card that lies on white.
    auto card = made(96, 66, SK_ColorWHITE, [](SkCanvas& canvas) {
        canvas.clipRect(SkRect::MakeXYWH(4, 4, 88, 58));
        for (int x = 0; x < 88; ++x)
            canvas.drawRect(SkRect::MakeXYWH(4 + x, 4, 1, 58), ink(SkColorSetRGB(20 + x * 2, 60, 200 - x * 2)));
        canvas.drawCircle(34, 33, 17, ink(SK_ColorWHITE));
        canvas.drawRect(SkRect::MakeXYWH(54, 16, 30, 34), ink(SK_ColorWHITE));
    });
    shown = judged("card", card, { Kind::CutOut, Kind::Leave });
    expect(shown.at(34, 33) == SK_ColorWHITE && shown.at(70, 30) == SK_ColorWHITE, "a card's white letters are no holes");

    // A plain face, all of it lines.
    auto face = made(64, 64, SK_ColorWHITE, [](SkCanvas& canvas) {
        canvas.drawCircle(18, 18, 3, ink(SK_ColorBLACK));
        canvas.drawCircle(46, 18, 3, ink(SK_ColorBLACK));
        canvas.drawArc(SkRect::MakeXYWH(12, 10, 40, 24), 20, 140, false, ink(SK_ColorBLACK, 4));
    });
    shown = judged("face", face, { Kind::Turn });
    expect(contrast(shown.at(18, 18), darkGround) > 7, "a face of black lines is read", contrast(shown.at(18, 18), darkGround), 7);
}

// Icons as lines, by themselves and as parts of one sheet.
static void icons()
{
    for (int size : { 16, 24, 32, 48, 64 }) {
        auto name = "icon-" + std::to_string(size);
        auto image = made(size, size, SK_ColorTRANSPARENT, [&](SkCanvas& canvas) { icon(canvas, size, 0xff202124); });
        auto shown = judged(name.c_str(), image, { Kind::Lift });
        // (Thin lines have few pixels they cover wholly.)
        expect(contrast(shown.at(16 * size / 24, 10 * size / 24), darkGround) > 4 || inkContrast(image, shown) > 7, name + " is seen", inkContrast(image, shown), 7);
    }
    judged("icon-white", made(24, 24, SK_ColorTRANSPARENT, [](SkCanvas& canvas) { icon(canvas, 24, SK_ColorWHITE); }), { Kind::Leave, Kind::Tint }, placeOn(0xff1a73e8, 0xff1a73e8));

    auto sheet = made(480, 480, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        static const SkColor colors[] = { 0xffe8590c, 0xff2f9e44, 0xfff08c00, 0xffffffff };
        for (int i = 0; i < 99; ++i) {
            canvas.save();
            canvas.translate(i % 10 * 48 + 8, i / 10 * 48 + 8);
            icon(canvas, 32, i == 42 ? SK_ColorBLACK : colors[i & 3]);
            canvas.restore();
        }
    });
    SkRect part = SkRect::MakeXYWH(2 * 48 + 8, 4 * 48 + 8, 32, 32);
    auto shown = judged("sprites", sheet, { Kind::Lift }, placeOn(), part);
    SkIRect box = part.roundOut();
    expect(inkContrast(sheet, shown, darkGround, box) > 7, "a sheet's one dark icon is seen", inkContrast(sheet, shown, darkGround, box), 7);
    SkColor green = copyOf(*sheet).getColor(48 + 8 + 21, 8 + 13);
    expect(shown.at(48 + 8 + 21, 8 + 13) == green, "a sheet's coloured icons stay");

    // An old picture without half transparent pixels, its rims made for a
    // white page.
    auto smooth = copyOf(*made(120, 40, SK_ColorWHITE, [](SkCanvas& canvas) { write(canvas, "NORTH", 8, 8, 22, SK_ColorBLACK); }));
    SkBitmap hard;
    hard.allocPixels(SkImageInfo::MakeN32Premul(120, 40));
    for (int y = 0; y < 40; ++y) {
        for (int x = 0; x < 120; ++x)
            *hard.getAddr32(x, y) = smooth.getColor(x, y) == SK_ColorWHITE ? 0 : SkPreMultiplyColor(smooth.getColor(x, y));
    }
    hard.setImmutable();
    auto old = hard.asImage();
    shown = judged("logo-hard-edges", old, { Kind::Lift });
    expect(inkContrast(old, shown) > 7, "a logo without soft edges is light", inkContrast(old, shown), 7);
    int brighter = 0;
    for (int y = 0; y < 40; ++y) {
        for (int x = 0; x < 120; ++x) {
            // What was nearly the white page is nearly the dark one.
            int was = SkColorGetG(smooth.getColor(x, y));
            brighter += was > 200 && was < 255 && contrast(shown.at(x, y), darkGround) > 4;
        }
    }
    expect(!brighter, "a logo without soft edges: no white rim", brighter, 0);

    // "Search by ..." in small soft grey letters on white: a line of writing,
    // whose holes are not white things.
    auto small = made(100, 26, SK_ColorWHITE, [](SkCanvas& canvas) { write(canvas, "ROOPLE", 6.4f, 7.3f, 9, 0xff6a6d72, 0.1f); write(canvas, "HEKA", 62.6f, 9.2f, 7, 0xff6a6d72, 0.1f); });
    shown = judged("writing-small-grey", small, { Kind::Turn });
    float hole = 0;
    for (int y = 0; y < 26; ++y) {
        for (int x = 0; x < 100; ++x) {
            if (contrast(small->isOpaque() ? copyOf(*small).getColor(x, y) : 0, SK_ColorWHITE) < 1.05f)
                hole = std::max(hole, contrast(shown.at(x, y), darkGround));
        }
    }
    expect(hole < 1.2f, "small writing: its holes are the ground", hole, 1.2);

    // A header's broad red shape is as red as the band that it joins.
    auto tab = made(300, 60, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        SkPathBuilder path;
        path.moveTo(0, 0).lineTo(290, 0).cubicTo(260, 4, 270, 58, 240, 58).lineTo(0, 58).close();
        canvas.drawPath(path.detach(), ink(0xffcb0002));
    });
    judged("shape-red", tab, { Kind::Leave });
    // (Also where the header lies above the page.)
    judged("shape-red-raised", tab, { Kind::Leave }, placeOn(SK_ColorWHITE, 0xff282a32));

    // A chart without a paper is mostly such a colour as well, but has axes.
    auto bars = made(260, 150, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        const int heights[] = { 50, 90, 70, 110 };
        for (int i = 0; i < 4; ++i)
            canvas.drawRect(SkRect::MakeXYWH(40 + i * 52, 130 - heights[i], 32, heights[i]), ink(0xff1c5fc0));
        canvas.drawRect(SkRect::MakeXYWH(28, 8, 2, 124), ink(0xff111111));
        canvas.drawRect(SkRect::MakeXYWH(28, 130, 220, 2), ink(0xff111111));
    });
    shown = judged("bars-bare", bars, { Kind::Lift });
    expect(contrast(shown.at(29, 60), darkGround) > 4.5f, "a bare chart's axes are seen", contrast(shown.at(29, 60), darkGround), 4.5);

    // Pale circles behind a headline: as pale on the dark page.
    auto circles = made(240, 240, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        canvas.drawCircle(100, 120, 80, ink(0xffbec2da, 2));
        canvas.drawCircle(140, 120, 70, ink(0xffb9d8f8, 2));
    });
    shown = judged("circles-pale", circles, { Kind::Darken });
    float most = 0;
    for (int x = 0; x < 240; ++x)
        most = std::max(most, contrast(shown.at(x, 120), darkGround));
    expect(most > 1.15f && most < 2.2f, "pale circles are seen, and pale", most, 2.2);

    // One of them alone, so thin in the small rendering of an SVG image that
    // it is less than a pixel wide: a line still, no veil.
    auto thin = made(256, 256, SK_ColorTRANSPARENT, [](SkCanvas& canvas) {
        auto line = ink(0xffbec2da, 1);
        canvas.scale(256 / 1044.f, 256 / 1044.f);
        canvas.drawCircle(640.5f, 828.167f, 191.5f, line);
        canvas.drawCircle(758, 676, 6, ink(0xffbec2da));
    });
    shown = judged("circle-thin", thin, { Kind::Darken });
    auto moon = shown.at(static_cast<int>(758 * 256 / 1044.f), static_cast<int>(676 * 256 / 1044.f));
    expect(contrast(moon, darkGround) > 1.15f, "a thin pale circle is seen", contrast(moon, darkGround), 1.15);
}

static void drawings()
{
    auto image = made(400, 230, SK_ColorWHITE, chart(true));
    auto shown = judged("chart", image, { Kind::Turn });
    expect(shown.at(2, 2) == darkGround, "a chart's paper is gone");
    expect(inkContrast(image, shown, darkGround, SkIRect::MakeXYWH(76, 6, 280, 20)) > 7, "a chart's title is read", inkContrast(image, shown, darkGround, SkIRect::MakeXYWH(76, 6, 280, 20)), 7);
    SkColor blue = shown.at(66 + 17, 190), red = shown.at(66 + 52 + 17, 190);
    expect(hueApart(blue, 0xff1f3fb4) < 25 && hueApart(red, 0xffd62728) < 25, "a chart's colours are its own", hueApart(blue, 0xff1f3fb4), 25);
    expect(contrast(blue, darkGround) > 2.5f && contrast(red, darkGround) > 2.5f, "a chart's bars are seen", contrast(blue, darkGround), 2.5);
    judged("chart-jpeg", dirty(image), { Kind::Turn });

    // The same without a ground: dark writing beside colours.
    auto open = made(400, 230, SK_ColorTRANSPARENT, chart(false));
    shown = judged("chart-open", open, { Kind::Lift, Kind::CutOut });
    expect(inkContrast(open, shown, darkGround, SkIRect::MakeXYWH(76, 6, 280, 20)) > 7, "an open chart's title is read", inkContrast(open, shown, darkGround, SkIRect::MakeXYWH(76, 6, 280, 20)), 7);

    auto text = made(640, 400, SK_ColorWHITE, [](SkCanvas& canvas) { paragraph(canvas, SkRect::MakeLTRB(24, 24, 616, 380), 11, 0xff202020); });
    shown = judged("text", text, { Kind::Turn });
    expect(inkContrast(text, shown) > 7, "a picture of text is read", inkContrast(text, shown), 7);
    shown = judged("text-jpeg", dirty(text), { Kind::Turn });

    auto written = made(300, 110, SK_ColorTRANSPARENT, [](SkCanvas& canvas) { signature(canvas, 0xff10183a); });
    shown = judged("signature", written, { Kind::Lift });
    expect(inkContrast(written, shown) > 3.8f, "a signature is seen", inkContrast(written, shown), 3.8);
    auto paper = dirty(made(300, 110, SK_ColorWHITE, [](SkCanvas& canvas) { signature(canvas, 0xff10183a); }));
    shown = judged("signature-on-white", paper, { Kind::Turn });
    expect(inkContrast(paper, shown) > 3.8f, "a signature on white is seen", inkContrast(paper, shown), 3.8);

    // A parcel in flat colours before a pale round, as a JPEG: no thing
    // photographed on white.
    auto parcel = dirty(made(400, 436, SK_ColorWHITE, [](SkCanvas& canvas) {
        canvas.drawCircle(200, 218, 182, ink(0xffe2f0ff));
        canvas.drawRect(SkRect::MakeXYWH(70, 160, 260, 130), ink(0xff000000));
        canvas.drawRect(SkRect::MakeXYWH(78, 168, 244, 114), ink(0xffef6f8b));
        canvas.drawRect(SkRect::MakeXYWH(176, 160, 48, 130), ink(0xff000000));
        canvas.drawRect(SkRect::MakeXYWH(184, 168, 32, 114), ink(SK_ColorWHITE));
    }), 9);
    judged("parcel-jpeg", parcel, { Kind::Turn });
}

static void photos()
{
    expect(!judged("photo", photo(320, 240), { Kind::Leave }).verdict.image, "a photo stays");
    expect(!judged("photo-large", photo(1600, 1000), { Kind::Leave }).verdict.image, "a large photo stays");
    expect(!judged("photo-colors", flowers(320, 240), { Kind::Leave }).verdict.image, "a photo of many colours stays");
    auto bright = judged("photo-bright", photo(320, 240, 0.9f), { Kind::Leave, Kind::Calm });
    expect(!bright.verdict.image && bright.verdict.alpha >= 0.8f, "a very bright photo is calmed a little at most", bright.verdict.alpha, 0.8);
    // A photo with white over it: left, but where the author multiplies it
    // with the page, the white is the page's.
    auto half = made(320, 240, SK_ColorWHITE, [](SkCanvas& canvas) { canvas.drawImage(photo(320, 130), 0, 110); });
    judged("photo-half", half, { Kind::Leave, Kind::Calm });
    auto onto = placeOn();
    onto.multiplied = true;
    auto multiplied = judged("photo-half-multiplied", half, { Kind::CutOut }, onto);
    expect(contrast(multiplied.at(20, 10), darkGround) < 1.02f, "a multiplied photo's white is the page", contrast(multiplied.at(20, 10), darkGround), 1.02);
    expect(multiplied.at(160, 200) == copyOf(*half).getColor(160, 200), "a multiplied photo is as it was");
    judged("map-tile", made(256, 256, SK_ColorWHITE, [](SkCanvas& canvas) { map(canvas, 256, 256); }), { Kind::Leave });
    // Decoded, it may not say that it is opaque; of the plains and the sea
    // there are pale ones, with a border and a name in them, and plain ones.
    judged("map-tile-decoded", made(256, 256, SK_ColorTRANSPARENT, [](SkCanvas& canvas) { map(canvas, 256, 256); }), { Kind::Leave });
    auto tile = [](const char* name, SkColor land, bool written) {
        judged(name, made(256, 256, SK_ColorTRANSPARENT, [=](SkCanvas& canvas) {
            canvas.drawColor(land);
            if (!written)
                return;
            canvas.drawLine(0, 60, 256, 100, ink(0xffc8a8c8, 2));
            canvas.drawCircle(190, 180, 9, ink(0xffaad3df));
            write(canvas, "PLAINS", 70, 130, 10, 0xff6a4a7a);
        }), { Kind::Leave });
    };
    tile("map-tile-plain", 0xfff2efe9, true);
    tile("map-tile-sea", 0xffaad3df, false);
    tile("map-tile-coast", 0xffaad3df, true);
    // (One of many that make a map stays, or they would no longer fit each
    // other; a whole map is a drawing.)
    judged("map", made(640, 420, SK_ColorWHITE, [](SkCanvas& canvas) { map(canvas, 640, 420); }), { Kind::Turn, Kind::Leave, Kind::Calm });

    for (bool dark : { false, true }) {
        const char* name = dark ? "product-dark" : "product";
        auto image = product(dark ? SkColor4f { 0.1f, 0.1f, 0.11f, 1 } : SkColor4f { 0.85f, 0.35f, 0.2f, 1 });
        auto before = copyOf(*image);
        auto shown = judged(name, image, { Kind::CutOut });
        expect(contrast(shown.at(0, 0), darkGround) < 1.02f && contrast(shown.at(299, 299), darkGround) < 1.02f, std::string(name) + ": the white is gone", contrast(shown.at(0, 0), darkGround), 1.02);
        expect(shown.at(150, 130) == before.getColor(150, 130), std::string(name) + ": the thing is as it was");
        // Just outside of the thing nothing is lighter than well outside of
        // it: no white rim.
        float rim = 0;
        for (int angle = 0; angle < 360; angle += 3) {
            for (float out : { 0.f, 0.7f, 1.4f, 2.5f }) {
                int x = static_cast<int>(ballX + (ballRadius + out) * std::cos(angle / 57.29578f));
                int y = static_cast<int>(ballY + (ballRadius + out) * std::sin(angle / 57.29578f));
                int inX = static_cast<int>(ballX + (ballRadius - 4) * std::cos(angle / 57.29578f));
                int inY = static_cast<int>(ballY + (ballRadius - 4) * std::sin(angle / 57.29578f));
                int outX = static_cast<int>(ballX + (ballRadius + 6) * std::cos(angle / 57.29578f));
                int outY = static_cast<int>(ballY + (ballRadius + 6) * std::sin(angle / 57.29578f));
                float lightest = std::max(tone(shown.at(inX, inY)).luminance, tone(shown.at(outX, outY)).luminance);
                rim = std::max(rim, (tone(shown.at(x, y)).luminance + 0.05f) / (lightest + 0.05f));
            }
        }
        expect(rim < 1.35f, std::string(name) + ": no halo", rim, 1.35);
        if (dark) {
            // The black thing's side away from the light, against what is behind it.
            float apart = contrast(shown.at(150 + 74, 130), shown.at(150 + 88, 130));
            expect(apart > 1.15f, "a black thing stands out", apart, 1.15);
        }
    }

    // A cushion as white as the ground, a dark button in it and a shaded
    // side: where it ends is hardly to be seen on the other. It is not cut
    // out (no hole in it), and no glaring box either.
    SkBitmap cushion;
    cushion.allocPixels(SkImageInfo::MakeN32(240, 200, kOpaque_SkAlphaType));
    for (int y = 0; y < 200; ++y) {
        for (int x = 0; x < 240; ++x) {
            float dx = (x - 119.5f) / 80, dy = (y - 99.5f) / 60;
            float far = std::pow(dx * dx * dx * dx + dy * dy * dy * dy, 0.25f);
            float value = far < 1 ? 255 - 60 * std::clamp((dx + dy) * far, 0.f, 1.f) - 18 * far * far * far * far : 255;
            if (dx * dx + dy * dy < 0.012f)
                value = 40;
            int grey = static_cast<int>(value + 0.5f);
            *cushion.getAddr32(x, y) = SkPreMultiplyColor(SkColorSetRGB(grey, grey, grey));
        }
    }
    cushion.setImmutable();
    auto white = judged("white-on-white", cushion.asImage(), { Kind::CutOut });
    float corner = 1, inside = 100;
    for (int x = 0; x < 240; ++x)
        corner = std::max({ corner, contrast(white.at(x, 0), darkGround), contrast(white.at(x, 199), darkGround) });
    for (int y = 0; y < 200; ++y)
        corner = std::max({ corner, contrast(white.at(0, y), darkGround), contrast(white.at(239, y), darkGround) });
    for (int x = 60; x < 180; ++x) {
        if (std::abs(x - 120) > 12)
            inside = std::min(inside, contrast(white.at(x, 99), darkGround));
    }
    expect(corner < 1.1f, "white on white: no box", corner, 1.1);
    expect(inside > 5, "white on white: no hole in it", inside, 5);
    expect(contrast(white.at(119, 99), white.at(119, 80)) > 5, "white on white: what is dark in it is seen", contrast(white.at(119, 99), white.at(119, 80)), 5);

    // A loaf with a broad, faint shadow, all of it with a photo's grain.
    SkBitmap loaf;
    loaf.allocPixels(SkImageInfo::MakeN32(120, 90, kOpaque_SkAlphaType));
    Chance chance { 5 };
    for (int y = 0; y < 90; ++y) {
        for (int x = 0; x < 120; ++x) {
            float dx = (x - 60) / 40.f, dy = (y - 44) / 22.f;
            float shadow = std::clamp(1 - std::sqrt((x - 60) * (x - 60) / 3000.f + (y - 70) * (y - 70) / 100.f), 0.f, 1.f);
            int ground = static_cast<int>(255 - 60 * shadow + 0.5f);
            SkColor color = SkColorSetRGB(ground, ground, ground);
            if (dx * dx + dy * dy < 1) {
                float shine = 1 - 0.5f * (dx * dx + dy * dy);
                int grain = chance.below(17) - 8;
                auto channel = [&](float value) { return std::clamp(static_cast<int>(value * shine) + grain, 0, 255); };
                color = SkColorSetRGB(channel(214), channel(140), channel(70));
            }
            *loaf.getAddr32(x, y) = SkPreMultiplyColor(color);
        }
    }
    loaf.setImmutable();
    auto bread = judged("product-shadow", loaf.asImage(), { Kind::CutOut });
    float lit = 1;
    for (int y = 0; y < 90; ++y) {
        for (int x = 0; x < 120; ++x) {
            if (std::hypot((x - 60) / 44.f, (y - 44) / 26.f) > 1)
                lit = std::max(lit, contrast(bread.at(x, y), darkGround));
        }
    }
    expect(lit < 1.15f, "a faint shadow takes no light with it", lit, 1.15);
    expect(bread.at(60, 44) == loaf.getColor(60, 44), "what throws it is as it was");
}

static void textures()
{
    auto place = placeOn();
    place.tiled = true;
    auto paper = texture(64, 64, 0xfff4f1ea, 8);
    auto shown = judged("texture", paper, { Kind::Darken }, place);
    // A header's red band over the page's white, as a pattern along it.
    auto bands = made(100, 32, SK_ColorWHITE, [](SkCanvas& canvas) { canvas.drawRect(SkRect::MakeWH(100, 18), ink(0xffcb0002)); });
    auto header = judged("texture-bands", bands, { Kind::CutOut }, place);
    expect(header.at(50, 8) == 0xffcb0002 && header.at(50, 26) == darkGround, "a pattern of bands: its red stays, its white is the page");
    auto before = copyOf(*paper);
    int same = 0, all = 0;
    float lightest = 0;
    for (int y = 0; y < 64; ++y) {
        for (int x = 1; x < 64; ++x) {
            int was = SkColorGetG(before.getColor(x, y)) - SkColorGetG(before.getColor(x - 1, y));
            int is = SkColorGetG(shown.at(x, y)) - SkColorGetG(shown.at(x - 1, y));
            if (std::abs(was) >= 4) {
                ++all;
                same += was * is > 0;
            }
            lightest = std::max(lightest, tone(shown.at(x, y)).l);
        }
    }
    expect(lightest < 0.4f, "a paper texture is dark", lightest, 0.4);
    expect(same * 10 > all * 9, "a paper texture keeps its pattern", same, all * 0.9);

    sk_sp<SkShader> result;
    auto shader = paper->makeShader(SkTileMode::kRepeat, SkTileMode::kRepeat, SkSamplingOptions());
    auto verdict = mlxDarkImageShader(*shader, place, result);
    expect(verdict.kind == Kind::Darken && result, "a pattern gets a shader");
    // WebKit's tiles with a gap: a picture that shows the image.
    SkPictureRecorder recorder;
    recorder.beginRecording(80, 80)->drawImage(paper, 0, 0);
    auto picture = recorder.finishRecordingAsPicture();
    auto turned = SkMatrix::Translate(3, 5);
    auto spaced = picture->makeShader(SkTileMode::kRepeat, SkTileMode::kRepeat, SkFilterMode::kNearest, &turned, nullptr);
    verdict = mlxDarkImageShader(*spaced, place, result);
    expect(verdict.kind == Kind::Darken && result, "a pattern with gaps gets a shader");
    if (result) {
        SkBitmap page;
        page.allocPixels(SkImageInfo::MakeN32Premul(100, 100));
        page.eraseColor(SK_ColorTRANSPARENT);
        SkPaint paint;
        paint.setShader(result);
        SkCanvas(page).drawPaint(paint);
        expect(page.getColor(3 + 70, 5 + 70) == 0, "a pattern's gap stays one");
        expect(SkColorGetA(page.getColor(10, 10)) == 255 && tone(page.getColor(10, 10)).l < 0.4f, "a pattern with gaps is dark", tone(page.getColor(10, 10)).l, 0.4);
    }
    judged("tiled-photo", photo(128, 128), { Kind::Leave }, place);

    // A section's pale ground, one colour running into the next.
    auto gradient = made(900, 300, SK_ColorWHITE, [](SkCanvas& canvas) {
        for (int x = 0; x < 900; ++x) {
            for (int y = 0; y < 300; y += 4) {
                float part = std::clamp((x + y - 300) / 900.f, 0.f, 1.f);
                canvas.drawRect(SkRect::MakeXYWH(x, y, 1, 4), ink(SkColorSetRGB(255 - part * 4, 255 - part * 34, 255 - part * 12)));
            }
        }
    });
    shown = judged("gradient", gradient, { Kind::Darken, Kind::Turn });
    float brightest = std::max(tone(shown.at(10, 10)).l, tone(shown.at(890, 290)).l);
    expect(brightest < 0.4f, "a pale gradient is dark", brightest, 0.4);

    // Shadows stay shadows; the page's white fading out is the ground.
    auto fade = [](SkColor color) {
        return made(40, 120, SK_ColorTRANSPARENT, [=](SkCanvas& canvas) {
            for (int y = 0; y < 120; ++y) {
                SkPaint paint;
                paint.setColor(SkColorSetA(color, y * 2));
                canvas.drawRect(SkRect::MakeXYWH(0, y, 40, 1), paint);
            }
        });
    };
    judged("shadow", fade(SK_ColorBLACK), { Kind::Leave });
    shown = judged("veil", fade(SK_ColorWHITE), { Kind::Tint });
    expect(contrast(shown.at(20, 118), darkGround) < 1.05f, "a white veil is the ground's", contrast(shown.at(20, 118), darkGround), 1.05);

    auto plain = judged("plain", made(8, 8, 0xffeeeeee, [](SkCanvas&) { }), { Kind::Flat });
    expect(plain.verdict.authorColor.toSkColor() == 0xffeeeeee, "one colour is told");
    judged("empty", made(1, 1, SK_ColorTRANSPARENT, [](SkCanvas&) { }), { Kind::Leave });
}

// A scanner's view: the grey half way between the darkest and the lightest
// divides the modules as they were made, dark on light, with a light rim of
// four modules round it.
static void codes()
{
    constexpr float module = 6;
    constexpr int side = static_cast<int>((modules + 8) * module);
    auto readable = [&](const Shown& shown, const std::string& name) {
        int wrong = 0;
        float darkest = 1, lightest = 0;
        for (int pass = 0; pass < 2; ++pass) {
            for (int y = -4; y < modules + 4; ++y) {
                for (int x = -4; x < modules + 4; ++x) {
                    float light = tone(shown.at(static_cast<int>((x + 4.5f) * module), static_cast<int>((y + 4.5f) * module))).luminance;
                    if (!pass) {
                        darkest = std::min(darkest, light);
                        lightest = std::max(lightest, light);
                        continue;
                    }
                    bool black = x >= 0 && y >= 0 && x < modules && y < modules && moduleAt(x, y);
                    wrong += (light < (darkest + lightest) / 2) != black;
                }
            }
        }
        expect(!wrong, name + " is read by a scanner", wrong, 0);
        expect((lightest + 0.05f) / (darkest + 0.05f) > 12, name + " has its contrast", (lightest + 0.05f) / (darkest + 0.05f), 12);
    };
    readable(judged("qr", made(side, side, SK_ColorWHITE, code(module, 4)), { Kind::Leave }), "a QR code");
    readable(judged("qr-open", made(side, side, SK_ColorTRANSPARENT, code(module, 4)), { Kind::Plate }), "a QR code without a ground");
    auto shown = judged("bars", made(280, 104, SK_ColorWHITE, bars), { Kind::Leave });
    expect(shown.at(4, 50) == SK_ColorWHITE, "a bar code keeps its white");
    judged("bars-open", made(280, 104, SK_ColorTRANSPARENT, bars), { Kind::Plate });
}

// --- How often it is looked at -----------------------------------------------

static void onceOnly()
{
    mlxDarkImagesForget();
    auto image = made(260, 48, SK_ColorTRANSPARENT, wordmark(SK_ColorBLACK, SK_ColorBLACK));
    auto start = mlxDarkImagesCount();
    // Where the ground did not turn, not at all.
    for (auto ground : { SK_ColorWHITE, 0xff101010u })
        expect(shownAt(image, placeOn(ground, ground)).verdict.kind == Kind::Leave, "a picture on a ground that stays");
    expect(mlxDarkImagesCount().looks == start.looks, "no look where the ground stays");
    auto verdict = mlxDarkImage(*image, SkRect::Make(image->bounds()), placeOn());
    expect(mlxDarkImagesCount().looks == start.looks + 1, "one look");
    expect(mlxDarkImagesCount().changes == start.changes, "not changed before it is painted");
    std::vector<std::thread> threads;
    for (int i = 0; i < 4; ++i)
        threads.emplace_back([&] { shownAt(image, placeOn()); });
    for (auto& thread : threads)
        thread.join();
    for (int i = 0; i < 20; ++i)
        shownAt(image, placeOn());
    auto end = mlxDarkImagesCount();
    expect(end.looks == start.looks + 1, "one look for many paints", end.looks - start.looks, 1);
    expect(end.changes == start.changes + 1, "one change for many paints", end.changes - start.changes, 1);

    // What is remembered is bounded.
    for (int i = 0; i < 1500; ++i)
        mlxDarkImage(*made(20, 20, SK_ColorTRANSPARENT, [&](SkCanvas& canvas) { icon(canvas, 20, SK_ColorBLACK); }), SkRect::MakeWH(20, 20), placeOn());
    expect(mlxDarkImagesCount().remembered <= 1024, "a bounded memory", mlxDarkImagesCount().remembered, 1024);
    mlxDarkImagesForget();
    expect(!mlxDarkImagesCount().remembered && !mlxDarkImagesCount().rememberedBytes, "forgotten");
}

// Canvases: another image each time, of one id.
static void canvases()
{
    auto place = placeOn();
    place.kind = MlxDarkNote::Canvas;
    auto paint = [&](uint64_t id, const Draw& draw, SkColor ground = SK_ColorTRANSPARENT) {
        place.id = id;
        return shownAt(made(400, 230, ground, draw), place).verdict.kind;
    };
    auto start = mlxDarkImagesCount();
    // A chart that grows: the same from its first paint on.
    int changes = 0;
    for (int i = 0; i < 60; ++i) {
        changes += paint(1, [&](SkCanvas& canvas) {
            chart(true)(canvas);
            canvas.drawCircle(60 + i * 5.f, 100, 4, ink(0xff2f9e44));
        }) != Kind::Turn;
    }
    expect(!changes, "a chart's canvas is turned, always", changes, 0);
    auto end = mlxDarkImagesCount();
    expect(end.looks - start.looks <= 12, "a canvas is looked at seldom", end.looks - start.looks, 12);
    // A game: never.
    changes = 0;
    for (int i = 0; i < 40; ++i) {
        changes += paint(2, [&](SkCanvas& canvas) {
            canvas.drawImage(photo(200, 115), 0, 0);
            canvas.drawImage(photo(200, 230), 200, 0);
            canvas.drawImage(photo(200, 115), 0, 115);
            canvas.drawRect(SkRect::MakeXYWH(i * 9.f, 150, 30, 40), ink(0xffd62728));
        }, SK_ColorBLACK) != Kind::Leave;
    }
    expect(!changes, "a game's canvas is left, always", changes, 0);
    // A product in an editor is not cut out.
    expect(paint(3, [&](SkCanvas& canvas) { canvas.drawImage(product({ 0.85f, 0.35f, 0.2f, 1 }), 40, -30); }, SK_ColorWHITE) == Kind::Leave, "a photo editor's canvas is left");
    // Empty at first, then drawn on.
    paint(4, [](SkCanvas&) { });
    std::this_thread::sleep_for(std::chrono::milliseconds(80));
    expect(paint(4, chart(false)) == Kind::Lift, "a canvas that was empty is looked at soon");
    // One odd frame does not turn it round.
    paint(5, chart(true));
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    auto odd = paint(5, [](SkCanvas& canvas) { canvas.drawImage(photo(400, 230), 0, 0); });
    std::this_thread::sleep_for(std::chrono::milliseconds(300));
    expect(odd == Kind::Turn && paint(5, chart(true)) == Kind::Turn, "one odd frame does not turn a canvas round");
    // A video: never, and not looked at.
    start = mlxDarkImagesCount();
    place.kind = MlxDarkNote::Video;
    expect(paint(0, chart(true)) == Kind::Leave && mlxDarkImagesCount().looks == start.looks, "a video is never touched");
}

static void vectors()
{
    auto remember = [](uint64_t key, int width, int height, const Draw& draw) {
        auto bitmap = copyOf(*made(width, height, SK_ColorTRANSPARENT, draw));
        return mlxDarkRememberVectorImage(key, { bitmap.getAddr32(0, 0), width, height, static_cast<int>(bitmap.rowBytes() / 4) });
    };
    expect(!mlxDarkVectorImageKnown(1234), "an SVG image is new");
    uint64_t logo = remember(1234, 260, 48, wordmark(0xffe8590c, 0xff222222));
    expect(logo && mlxDarkVectorImageKnown(1234) == logo, "an SVG image is known");
    auto* verdict = mlxDarkVectorImage(logo, placeOn());
    expect(verdict && verdict->kind == Kind::Lift, "an SVG logo is lifted");
    if (verdict) {
        SkColor dark = verdict->changed(SkColor4f::FromColor(0xff222222)).toSkColor();
        expect(contrast(dark, darkGround) > 7, "an SVG logo's letters are light", contrast(dark, darkGround), 7);
        expect(verdict->changed(SkColor4f::FromColor(0xffe8590c)).toSkColor() == 0xffe8590c, "an SVG logo's sign stays");
        expect(!!verdict->filter(), "an SVG logo's gradients have a filter");
        expect(mlxDarkVectorImage(logo, placeOn()) == verdict, "an SVG image's verdict is remembered");
    }
    verdict = mlxDarkVectorImage(logo, placeOn(0xff101010, 0xff101010));
    expect(verdict && verdict->kind == Kind::Leave, "an SVG logo on a ground that stays");
    expect(!mlxDarkVectorImage(99, placeOn()), "an SVG image nothing is known of");

    // The black of a flag's stripe is the letters' too.
    uint64_t office = remember(79, 236, 86, officeLogo);
    verdict = mlxDarkVectorImage(office, placeOn());
    expect(verdict && verdict->kind == Kind::Lift, "an SVG logo with a flag is lifted");
    if (verdict) {
        // (Where it is painted: twice as large, somewhere.)
        SkRect picture = SkRect::MakeXYWH(300, 40, 472, 172);
        auto black = [&](const SkRect& shape) {
            SkRect there = SkRect::MakeLTRB(300 + shape.fLeft * 2, 40 + shape.fTop * 2, 300 + shape.fRight * 2, 40 + shape.fBottom * 2);
            return verdict->changed(SkColor4f::FromColor(flagBlack), there, picture).toSkColor();
        };
        float stripe = contrast(black(flagStripe), darkGround), letters = contrast(black(flagLetters), darkGround);
        expect(stripe > 1.3f && stripe < 3, "an SVG flag's black stripe is dark", stripe, 3);
        expect(letters > 7, "an SVG logo's letters beside a flag are light", letters, 7);
        expect(verdict->changed(SkColor4f::FromColor(flagRed)).toSkColor() == flagRed, "an SVG flag's red stays");
    }
    uint64_t figure = remember(80, 140, 240, someone);
    verdict = mlxDarkVectorImage(figure, placeOn());
    if (verdict) {
        auto black = [&](const SkRect& shape) { return verdict->changed(SkColor4f::FromColor(0xff17130f), shape, SkRect::MakeWH(140, 240)).toSkColor(); };
        expect(black(SkRect::MakeXYWH(45, 9, 50, 46)) == 0xff17130f, "an SVG figure's black hair stays");
        float shoe = contrast(black(SkRect::MakeXYWH(40, 220, 28, 12)), darkGround);
        expect(shoe > 1.3f && shoe < 3, "an SVG figure's black shoe is seen, and dark", shoe, 3);
    }

    uint64_t diagram = remember(77, 400, 230, chart(true));
    verdict = mlxDarkVectorImage(diagram, placeOn());
    expect(verdict && verdict->kind == Kind::Turn, "an SVG chart is turned");
    if (verdict) {
        SkColor paper = verdict->changed(SkColors::kWhite).toSkColor(), text = verdict->changed(SkColors::kBlack).toSkColor();
        expect(contrast(paper, darkGround) < 1.05f, "an SVG chart's paper is the ground", contrast(paper, darkGround), 1.05);
        expect(contrast(text, darkGround) > 9, "an SVG chart's writing is light", contrast(text, darkGround), 9);
    }
    auto bitmap = copyOf(*photo(128, 96));
    uint64_t poster = mlxDarkRememberVectorImage(78, { bitmap.getAddr32(0, 0), 128, 96, static_cast<int>(bitmap.rowBytes() / 4) });
    verdict = mlxDarkVectorImage(poster, placeOn());
    expect(verdict && verdict->kind == Kind::Leave, "an SVG picture full of shades is left");
}

static void browsersOwn()
{
    auto favicon = [](SkColor color) { return copyOf(*made(32, 32, SK_ColorTRANSPARENT, [&](SkCanvas& canvas) { icon(canvas, 32, color); })); };
    auto black = favicon(SK_ColorBLACK);
    int stride = static_cast<int>(black.rowBytes() / 4);
    auto copy = favicon(SK_ColorBLACK);
    expect(!mlxDarkIcon(copy.getAddr32(0, 0), 32, 32, stride, 0xfff0f0f0), "a black icon on a light bar stays");
    expect(!memcmp(copy.getPixels(), black.getPixels(), black.computeByteSize()), "and is not touched");
    expect(mlxDarkIcon(copy.getAddr32(0, 0), 32, 32, stride, darkGround), "a black icon on a dark bar is lifted");
    SkColor now = copy.getColor(21, 13);
    expect(contrast(SkColorSetA(now, 255), darkGround) > 8, "a black icon on a dark bar is light", contrast(SkColorSetA(now, 255), darkGround), 8);
    auto orange = favicon(0xffe8590c);
    expect(!mlxDarkIcon(orange.getAddr32(0, 0), 32, 32, stride, darkGround), "an orange icon stays");

    // An image with a layer of its own.
    std::atomic<bool> dark { true };
    expect(!MlxDarkCompositedImages::current(), "no layer's image is made");
    {
        MlxDarkCompositedImages following(dark);
        expect(MlxDarkCompositedImages::current() == &dark, "a layer's image follows the page");
    }
    expect(!MlxDarkCompositedImages::current(), "and none after it");
    expect(!!MlxDarkCompositedImages::changed(made(260, 48, SK_ColorTRANSPARENT, wordmark(SK_ColorBLACK, SK_ColorBLACK))), "a layer's logo is changed");
    expect(!MlxDarkCompositedImages::changed(photo(320, 240)), "a layer's photo stays");
    // On a yellow banner that stays yellow it stays, on the page it is lifted.
    auto logo = made(260, 48, SK_ColorTRANSPARENT, wordmark(SK_ColorBLACK, SK_ColorBLACK));
    auto yellow = SkColor4f::FromColor(0xffffcc00);
    MlxDarkCompositedImages::liesOn(logo->uniqueID(), yellow, yellow);
    unsigned said = MlxDarkCompositedImages::grounds();
    expect(!MlxDarkCompositedImages::changed(logo), "a layer's logo on a banner that stays, stays");
    MlxDarkCompositedImages::liesOn(logo->uniqueID(), yellow, yellow);
    expect(MlxDarkCompositedImages::grounds() == said, "a layer's ground said again is nothing new");
    MlxDarkCompositedImages::liesOn(logo->uniqueID(), SkColors::kWhite, SkColor4f::FromColor(darkGround));
    expect(MlxDarkCompositedImages::grounds() != said, "another one is");
    auto shown = MlxDarkCompositedImages::changed(logo);
    expect(!!shown, "a layer's logo is changed when its ground is");
    SkPixmap map;
    expect(shown && shown->peekPixels(&map), "a layer's image is pixels, for the GPU's compositor");
    expect(shown && MlxDarkCompositedImages::changed(logo) == shown, "and asked again the same");
}

// --- What it costs -----------------------------------------------------------

static void times()
{
    struct { const char* name; sk_sp<SkImage> image; } pictures[] = {
        { "icon 24x24", made(24, 24, SK_ColorTRANSPARENT, [](SkCanvas& canvas) { icon(canvas, 24, SK_ColorBLACK); }) },
        { "logo 260x48", made(260, 48, SK_ColorTRANSPARENT, wordmark(SK_ColorBLACK, SK_ColorBLACK)) },
        { "chart 400x230", made(400, 230, SK_ColorWHITE, chart(true)) },
        { "product 300x300", product({ 0.85f, 0.35f, 0.2f, 1 }) },
        { "photo 320x240", photo(320, 240) },
        { "photo 1600x1000", photo(1600, 1000) },
        { "flowers 1600x1000", flowers(1600, 1000) },
        { "text 1600x1000", made(1600, 1000, SK_ColorWHITE, [](SkCanvas& canvas) { paragraph(canvas, SkRect::MakeLTRB(24, 24, 1576, 980), 11, 0xff202020); }) },
    };
    printf("%-18s %10s %10s %10s\n", "", "look us", "change ms", "again us");
    for (auto& picture : pictures) {
        auto place = placeOn();
        double look = 1e9, change = 1e9, again = 1e9;
        for (int i = 0; i < 9; ++i) {
            mlxDarkImagesForget();
            auto before = mlxDarkImagesCount();
            auto shown = shownAt(picture.image, place);
            auto after = mlxDarkImagesCount();
            look = std::min(look, (after.lookMilliseconds - before.lookMilliseconds) * 1000);
            change = std::min(change, after.changeMilliseconds - before.changeMilliseconds);
            auto start = std::chrono::steady_clock::now();
            for (int j = 0; j < 100; ++j)
                mlxDarkImage(*picture.image, SkRect::Make(picture.image->bounds()), place);
            again = std::min(again, std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - start).count() / 100);
        }
        printf("%-18s %10.0f %10.2f %10.2f\n", picture.name, look, change, again);
    }
    // A colour of a vector picture's shape.
    SkBitmap office;
    office.allocPixels(SkImageInfo::MakeN32Premul(236, 86));
    office.eraseColor(SK_ColorTRANSPARENT);
    SkCanvas canvas(office);
    officeLogo(canvas);
    MlxDarkPixels pixels { office.getAddr32(0, 0), 236, 86, 236 };
    if (auto* verdict = mlxDarkVectorImage(mlxDarkRememberVectorImage(1, pixels), placeOn())) {
        double best = 1e9;
        float sum = 0;
        for (int i = 0; i < 100; ++i) {
            auto start = std::chrono::steady_clock::now();
            for (int j = 0; j < 100; ++j)
                sum += verdict->changed({ (j & 7) / 7.f, 0, 0, 1 }, flagStripe, SkRect::MakeWH(236, 86)).fR;
            best = std::min(best, std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - start).count() / 100);
        }
        printf("%-18s %10s %10s %10.2f (%.0f)\n", "a shape's colour", "", "", best, sum);
    }
}

int main(int count, char** arguments)
{
    if (count > 1 && !strcmp(arguments[1], "--times")) {
        times();
        return 0;
    }
    if (count > 2 && !strcmp(arguments[1], "--pictures"))
        picturesDirectory = arguments[2];
    logos();
    flagsAndFigures();
    icons();
    drawings();
    photos();
    textures();
    codes();
    onceOnly();
    canvases();
    vectors();
    browsersOwn();
    printf("%d demands, %d not met\n", checked, failures);
    return failures ? 1 : 0;
}

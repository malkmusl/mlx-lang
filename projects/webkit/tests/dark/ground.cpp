// The pass that paints a recording dark (port/platform/graphics/mlx/
// MlxDarkGround.h), on small scenes painted as WebCore paints them: each
// is recorded, changed, painted and its pixels are looked at. Also: a page
// painted again piece by piece looks as it did in one, and --times: what
// the pass costs. colors.sh builds and runs it.
#include "config.h"
#include "MlxDarkGround.h"
#include "MlxDarkPixels.h"
#include "MlxDarkImages.h"

#include "include/core/SkBitmap.h"
#include "include/core/SkBlendMode.h"
#include "include/core/SkCanvas.h"
#include "include/core/SkColorFilter.h"
#include "include/core/SkFont.h"
#include "include/core/SkImage.h"
#include "include/core/SkImageFilter.h"
#include "include/core/SkPath.h"
#include "include/core/SkPathBuilder.h"
#include "include/core/SkPicture.h"
#include "include/core/SkPictureRecorder.h"
#include "include/core/SkShader.h"
#include "include/utils/SkNWayCanvas.h"
#include "include/core/SkRRect.h"
#include "include/core/SkTextBlob.h"
#include "include/effects/SkGradient.h"
#include "include/effects/SkImageFilters.h"
#include "include/utils/SkCustomTypeface.h"
#include <algorithm>
#include <chrono>
#include <cmath>
#include <functional>
#include <random>
#include <stdio.h>
#include <string.h>

using namespace WebCore;

// (MlxDarkImages.cpp's: the pass links without it.)
namespace WebCore {
SkColor4f MlxDarkImageVerdict::changed(const SkColor4f& color, const SkRect&, const SkRect&) const { return kind == Kind::Leave ? color : SkColor4f { 1 - color.fR, 1 - color.fG, 1 - color.fB, color.fA }; }
sk_sp<SkColorFilter> MlxDarkImageVerdict::filter() const { return nullptr; }
// (Its right half is a pale yellow, the left one is transparent.)
bool MlxDarkImageVerdict::at(float x, float, SkColor4f& author, SkColor4f& now) const
{
    if (!cells)
        return false;
    author = now = { 1, 0.9f, 0.5f, x < 0.5f ? 0.f : 1.f };
    return true;
}
}

static int failures;
static int checked;

static void expect(bool holds, const char* what, double value = 0, double wanted = 0)
{
    ++checked;
    if (holds)
        return;
    if (++failures <= 60)
        printf("FAIL %s: %.3f, wanted %.3f\n", what, value, wanted);
}

static MlxDarkTone tone(SkColor color) { return mlxDarkTone(SkColor4f::FromColor(color)); }
static float contrast(SkColor one, SkColor other) { return tone(one).contrast(tone(other)); }

// A picture is a photo here, but for the ones as wide as this.
static constexpr int flatSize = 7;
static MlxDarkImagePlace lastPlace;
static MlxDarkImageVerdict photo(const SkImage& image, const SkRect&, const MlxDarkImagePlace& place)
{
    lastPlace = place;
    MlxDarkImageVerdict verdict;
    if (image.width() == flatSize)
        verdict.kind = MlxDarkImageVerdict::Kind::Flat;
    SkBitmap pixel;
    pixel.allocPixels(SkImageInfo::MakeN32Premul(1, 1));
    image.readPixels(nullptr, pixel.pixmap(), image.width() / 2, image.height() / 2);
    verdict.authorColor = verdict.color = SkColor4f::FromColor(pixel.getColor(0, 0));
    verdict.spread = 0.2f;
    return verdict;
}

static MlxDarkImageVerdict pattern(const SkShader& shader, const MlxDarkImagePlace& place, sk_sp<SkShader>&)
{
    if (auto* image = shader.isAImage(nullptr, static_cast<SkTileMode*>(nullptr)); image && image->width() == flatSize)
        return photo(*image, SkRect::Make(image->bounds()), place);
    return { };
}

static const MlxDarkPictures pictures { photo, pattern, nullptr };

// A font whose every glyph is a box as high as an x, 0.8 em wide.
static sk_sp<SkTypeface> face(bool bold)
{
    static sk_sp<SkTypeface> faces[2];
    if (!faces[bold]) {
        SkCustomTypefaceBuilder builder;
        SkFontMetrics metrics { };
        metrics.fTop = metrics.fAscent = -0.8f;
        metrics.fBottom = metrics.fDescent = 0.2f;
        metrics.fXMax = 1;
        builder.setMetrics(metrics);
        builder.setFontStyle(bold ? SkFontStyle::Bold() : SkFontStyle::Normal());
        for (int glyph = 0; glyph < 4; ++glyph)
            builder.setGlyph(glyph, 1, SkPath::Rect(SkRect::MakeLTRB(0, -0.55f, 0.8f, 0)));
        faces[bold] = builder.detach();
    }
    return faces[bold];
}

struct Page {
    using Painter = std::function<void(SkCanvas&, const SkRect& piece)>;

    Page(int width, int height, float scale = 1)
        : scale(scale)
        , width(width)
        , height(height)
    {
        pixels.allocPixels(SkImageInfo::MakeN32Premul(std::lround(width * scale), std::lround(height * scale)));
        pixels.eraseColor(SK_ColorTRANSPARENT);
        where.scale = scale;
        where.layer = SkRect::MakeWH(width * scale, height * scale);
        where.ground = &ground;
        where.pictures = &pictures;
    }

    // Paints RECT (CSS pixels) as SkiaPaintingEngine::record does.
    MlxDarkOutcome paint(const Painter& painter, SkRect rect, bool dark = true)
    {
        SkIRect piece;
        SkRect::MakeLTRB(rect.fLeft * scale, rect.fTop * scale, rect.fRight * scale, rect.fBottom * scale).roundOut(&piece);
        SkPictureRecorder recorder;
        auto& canvas = *recorder.beginRecording(piece.width(), piece.height());
        SkPaint clear;
        clear.setColor(SK_ColorTRANSPARENT);
        clear.setBlendMode(SkBlendMode::kSrc);
        canvas.clipRect(SkRect::MakeWH(piece.width(), piece.height()));
        canvas.translate(-piece.fLeft, -piece.fTop);
        canvas.scale(scale, scale);
        canvas.drawRect(rect, clear);
        painter(canvas, rect);
        where.rect = SkRect::Make(piece);
        MlxDarkOutcome outcome;
        if (dark)
            outcome = mlxDarkenRecording(recorder, where, palette);
        auto picture = recorder.finishRecordingAsPicture();
        SkCanvas target(pixels);
        target.clipRect(SkRect::Make(piece));
        target.translate(piece.fLeft, piece.fTop);
        target.drawPicture(picture);
        return outcome;
    }
    MlxDarkOutcome paint(const Painter& painter) { return paint(painter, SkRect::MakeWH(width, height)); }
    void paintAsItIs(const Painter& painter) { paint(painter, SkRect::MakeWH(width, height), false); }

    SkColor at(float x, float y) const { return pixels.getColor(std::lround(x * scale), std::lround(y * scale)); }

    float scale;
    int width;
    int height;
    MlxDarkGround ground;
    MlxDarkPalette palette;
    MlxDarkRecording where;
    SkBitmap pixels;
};

// WebCore's ways to paint.
static void fill(SkCanvas& canvas, const SkRect& piece, SkRect rect, SkColor color)
{
    // (BackgroundPainter cuts a background to what is painted again.)
    if (!rect.intersect(piece))
        return;
    SkPaint paint;
    paint.setColor(color);
    canvas.drawRect(rect, paint);
}

static void rounded(SkCanvas& canvas, const SkRect& rect, SkColor color, float radius = 6)
{
    SkPaint paint;
    paint.setAntiAlias(true);
    paint.setColor(color);
    canvas.drawRRect(SkRRect::MakeRectXY(rect, radius, radius), paint);
}

static void text(SkCanvas& canvas, float x, float y, float size, SkColor color, int letters = 10, bool bold = false)
{
    SkFont font(face(bold), size);
    std::vector<SkGlyphID> glyphs(letters, 1);
    std::vector<SkScalar> places;
    for (int i = 0; i < letters; ++i)
        places.push_back(i * size);
    auto blob = SkTextBlob::MakeFromPosTextH(glyphs.data(), glyphs.size() * sizeof(SkGlyphID), { places.data(), places.size() }, 0, font, SkTextEncoding::kGlyphID);
    SkPaint paint;
    paint.setAntiAlias(true);
    paint.setColor(color);
    canvas.drawTextBlob(blob, x, y, paint);
}
// (Its ink: in the middle of the first letter.)
static SkColor ink(const Page& page, float x, float y, float size) { return page.at(x + size * 0.4f, y - size * 0.27f); }

static sk_sp<SkImage> picture(SkColor color, int width = 60, int height = 40)
{
    SkBitmap pixels;
    pixels.allocPixels(SkImageInfo::MakeN32Premul(width, height));
    pixels.eraseColor(color);
    return pixels.asImage();
}

static sk_sp<SkShader> fade(SkPoint from, SkPoint to, std::vector<SkColor4f> colors)
{
    SkPoint points[2] { from, to };
    return SkShaders::LinearGradient(points, SkGradient { { { colors.data(), colors.size() }, SkTileMode::kClamp }, { } });
}

static bool same(const SkBitmap& one, const SkBitmap& other)
{
    for (int y = 0; y < one.height(); ++y) {
        if (memcmp(one.getAddr32(0, y), other.getAddr32(0, y), one.width() * 4))
            return false;
    }
    return true;
}

static SkRect box(float x, float y, float width, float height) { return SkRect::MakeXYWH(x, y, width, height); }

constexpr SkColor white = 0xFFFFFFFF;
constexpr SkColor black = 0xFF000000;

static void lightPage(float scale)
{
    Page page(800, 600, scale);
    page.paint([](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), 0xFFF0F2F5);
        text(canvas, 20, 40, 16, 0xFF333333);
        rounded(canvas, box(40, 60, 300, 200), white);
        text(canvas, 60, 100, 16, black);
        text(canvas, 60, 140, 14, 0xFF0645AD);
        text(canvas, 60, 180, 14, 0xFF767676);
        rounded(canvas, box(60, 200, 120, 36), 0xFF1A73E8); // a button
        text(canvas, 70, 224, 14, white, 5);
        rounded(canvas, box(360, 60, 300, 40), 0xFFF8D7DA); // an alarm
        text(canvas, 370, 86, 14, 0xFF721C24);
        fill(canvas, piece, box(40, 280, 300, 1), 0xFFDDDDDD);
        fill(canvas, piece, box(0, 400, 800, 200), 0xFF1D2733); // a dark footer
        text(canvas, 20, 440, 16, 0xFFE8E8E8);
        text(canvas, 20, 480, 16, 0xFF9FB3C8);
        rounded(canvas, box(600, 440, 120, 36), white);
        text(canvas, 626, 464, 14, 0xFF1D2733, 5);
    });
    SkColor ground = page.at(5, 5), card = page.at(50, 70), alarm = page.at(365, 65);
    expect(tone(ground).l < 0.3f, "a light page is dark", tone(ground).l, 0.3);
    expect(tone(card).l > tone(ground).l + 0.015f && tone(card).l < 0.35f, "a white card lies above the page", tone(card).l, tone(ground).l);
    expect(contrast(ink(page, 20, 40, 16), ground) >= 7, "dark grey text", contrast(ink(page, 20, 40, 16), ground), 7);
    expect(contrast(ink(page, 60, 100, 16), card) >= 10, "black text on the card", contrast(ink(page, 60, 100, 16), card), 10);
    expect(contrast(ink(page, 60, 140, 14), card) >= 4.5f, "a link", contrast(ink(page, 60, 140, 14), card), 4.5);
    expect(tone(ink(page, 60, 140, 14)).b < -0.05f, "a link is blue still", tone(ink(page, 60, 140, 14)).b, -0.05);
    expect(contrast(ink(page, 60, 180, 14), card) >= 4.5f, "grey text", contrast(ink(page, 60, 180, 14), card), 4.5);
    expect(contrast(ink(page, 60, 180, 14), card) < contrast(ink(page, 60, 100, 16), card), "grey text stays behind black");
    expect(page.at(64, 218) == 0xFF1A73E8 && ink(page, 70, 224, 14) == white, "a blue button with white text stays");
    expect(contrast(ink(page, 370, 86, 14), alarm) >= 4.5f, "text on a tint", contrast(ink(page, 370, 86, 14), alarm), 4.5);
    expect(tone(alarm).a > 0.03f && tone(alarm).l < 0.45f, "an alarm is red and dark", tone(alarm).a, 0.03);
    float line = contrast(page.at(100, 280.4f), ground);
    expect(line > 1.1f && line < 2, "a line is a fine line", line, 1.3);
    expect(page.at(5, 410) == 0xFF1D2733, "a dark footer stays");
    expect(ink(page, 20, 440, 16) == 0xFFE8E8E8 && ink(page, 20, 480, 16) == 0xFF9FB3C8, "its text stays");
    expect(page.at(604, 458) == white && ink(page, 626, 464, 14) == 0xFF1D2733, "a white button on it stays, with its text");
}

static void darkPage()
{
    auto painter = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), 0xFF0D1117);
        rounded(canvas, box(20, 20, 300, 200), 0xFF161B22);
        text(canvas, 40, 60, 14, 0xFFC9D1D9);
        text(canvas, 40, 90, 14, 0xFF58A6FF);
        text(canvas, 40, 120, 14, 0xFF484F58);
        fill(canvas, piece, box(20, 230, 300, 1), 0xFF30363D);
        rounded(canvas, box(40, 160, 90, 30), 0xFFF0F6FC);
        text(canvas, 50, 180, 12, 0xFF24292F, 4);
        SkPaint paint;
        paint.setShader(fade({ 0, 300 }, { 0, 400 }, { SkColor4f::FromColor(0xFF161B22), SkColor4f::FromColor(0xFF0D1117) }));
        canvas.drawRect(box(0, 300, 800, 100), paint);
        fill(canvas, piece, box(0, 420, 800, 60), 0x14FFFFFF);
    };
    Page before(800, 600), page(800, 600);
    before.paintAsItIs(painter);
    auto outcome = page.paint(painter);
    expect(!outcome.changed && same(before.pixels, page.pixels), "a dark page stays, to the bit", outcome.changed, 0);
    expect(outcome.turned == 0, "nothing of it turned", outcome.turned, 0);

    // Dark text that its author forgot on it is made readable, not that of
    // the ground's own colour, nor a faint one.
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        painter(canvas, piece);
        text(canvas, 400, 60, 16, 0xFF1F2937);
        text(canvas, 400, 90, 16, 0xFF0D1117);
        text(canvas, 400, 120, 16, 0x20FFFFFF);
    });
    expect(contrast(ink(page, 400, 60, 16), page.at(390, 50)) >= 4.45f, "dark text forgotten on a dark page", contrast(ink(page, 400, 60, 16), page.at(390, 50)), 4.5);
    expect(ink(page, 400, 90, 16) == 0xFF0D1117, "text of the ground's colour stays hidden");
    expect(contrast(ink(page, 400, 120, 16), page.at(390, 50)) < 2, "faint text stays faint");

    // A light part of it is darkened.
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        painter(canvas, piece);
        fill(canvas, piece, box(350, 20, 400, 260), white);
        text(canvas, 370, 60, 16, black);
    });
    expect(tone(page.at(360, 30)).l < 0.35f, "a large white part of a dark page turns", tone(page.at(360, 30)).l, 0.35);
    expect(contrast(ink(page, 370, 60, 16), page.at(360, 30)) >= 7, "and its text");
    expect(ink(page, 40, 60, 14) == 0xFFC9D1D9, "the rest stays");
}

static void photos()
{
    auto image = picture(0xFF8899AA);
    auto light = picture(0xFFF4F0EA);
    auto painter = [&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        canvas.drawImageRect(image, box(0, 0, 400, 300), SkSamplingOptions());
        text(canvas, 20, 100, 32, white, 6, true);
        fill(canvas, piece, box(0, 150, 400, 150), 0xB3FFFFFF); // a veil
        text(canvas, 20, 200, 32, black, 6, true); // the headline on it
        text(canvas, 20, 250, 14, 0xFF222222);
        SkPaint paint;
        paint.setShader(fade({ 0, 0 }, { 0, 100 }, { { 1, 1, 1, 0.9f }, { 1, 1, 1, 0 } }));
        canvas.drawRect(box(200, 0, 200, 100), paint);
        rounded(canvas, box(300, 200, 80, 30), white);
        text(canvas, 310, 220, 12, black, 4);
        // A light photo, black text on it.
        canvas.drawImageRect(light, box(400, 0, 400, 300), SkSamplingOptions());
        text(canvas, 420, 100, 32, black, 6, true);
        // A card on the photo that covers it.
        fill(canvas, piece, box(420, 140, 300, 140), white);
        text(canvas, 440, 200, 16, black);
        text(canvas, 20, 400, 16, black);
    };
    Page before(800, 600), page(800, 600);
    before.paintAsItIs(painter);
    page.paint(painter);
    bool kept = true;
    for (int y = 0; y < 300; ++y)
        kept &= !memcmp(before.pixels.getAddr32(0, y), page.pixels.getAddr32(0, y), 400 * 4);
    expect(kept, "a photo with veil, gradient, headline and button stays to the bit");
    expect(ink(page, 420, 100, 32) == black, "black text on a light photo stays");
    expect(tone(page.at(430, 150)).l < 0.35f && contrast(ink(page, 440, 200, 16), page.at(430, 150)) > 7, "a large card on a photo turns", tone(page.at(430, 150)).l, 0.35);
    expect(contrast(ink(page, 20, 400, 16), page.at(5, 390)) > 7, "text beneath the photo turns");
}

static void choices()
{
    const SkColor shirts[] = { 0xFFD32F2F, 0xFF1976D2, 0xFF388E3C, 0xFFFFEB3B, 0xFFFFFFFF, 0xFF212121 };
    const SkColor days[] = { 0xFFEBEDF0, 0xFF9BE9A8, 0xFF40C463, 0xFF9BE9A8, 0xFFEBEDF0, 0xFFEBEDF0, 0xFF30A14E, 0xFFEBEDF0 };
    Page page(800, 600);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        for (int i = 0; i < 6; ++i)
            rounded(canvas, box(20 + i * 40, 20, 28, 28), shirts[i], 14);
        for (int i = 0; i < 8; ++i)
            fill(canvas, piece, box(20 + i * 14, 100, 10, 10), days[i]);
        // Tags of one line with their words are no such choice.
        for (int i = 0; i < 4; ++i) {
            rounded(canvas, box(20 + i * 90, 200, 80, 24), shirts[i] | 0xFFCCCCCC, 12);
            text(canvas, 30 + i * 90, 216, 10, black, 5);
        }
    });
    for (int i = 0; i < 6; ++i)
        expect(page.at(34 + i * 40, 34) == shirts[i], "a choice of colours is shown true", i, i);
    expect(page.at(25, 105) != days[0] && tone(page.at(25, 105)).l < 0.5f, "a calendar's empty day is dark", tone(page.at(25, 105)).l, 0.5);
    for (int i = 0; i < 4; ++i)
        expect(contrast(ink(page, 30 + i * 90, 216, 10), page.at(24 + i * 90, 212)) >= 4.5f, "a tag's words", contrast(ink(page, 30 + i * 90, 216, 10), page.at(24 + i * 90, 212)), 4.5);
}

// A palette of one colour, a colour picker, a row of all hues; and dark
// parts of a light page.
static void content()
{
    const SkColor blues[] = { 0xFFE3F2FD, 0xFF90CAF9, 0xFF1E88E5, 0xFF0D47A1 };
    auto painter = [&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        for (int i = 0; i < 4; ++i) {
            fill(canvas, piece, box(20 + i * 100, 20, 90, 56), blues[i]);
            text(canvas, 20 + i * 100, 90, 12, 0xFF222222, 6);
        }
        auto field = box(20, 120, 220, 130);
        SkPaint paint;
        paint.setShader(fade({ 20, 0 }, { 240, 0 }, { SkColors::kWhite, SkColor4f::FromColor(0xFF0088FF) }));
        canvas.drawRect(field, paint);
        paint.setShader(fade({ 0, 250 }, { 0, 120 }, { SkColors::kBlack, SkColors::kTransparent }));
        canvas.drawRect(field, paint);
        paint.setShader(fade({ 20, 0 }, { 240, 0 }, { SkColors::kRed, SkColors::kYellow, SkColors::kGreen, SkColors::kCyan, SkColors::kBlue, SkColors::kMagenta, SkColors::kRed }));
        canvas.drawRect(box(20, 260, 220, 16), paint);
        // A legend of small boxes.
        for (int i = 0; i < 4; ++i)
            fill(canvas, piece, box(300 + i * 13, 130, 10, 10), blues[i]);
        // Round choices, each with a white ring that is a path.
        const SkColor rounds[] = { 0xFFF5F5DC, 0xFFE0F2E9, 0xFF36454F };
        for (int i = 0; i < 3; ++i) {
            rounded(canvas, box(301 + i * 40, 161, 28, 28), rounds[i], 14);
            SkPaint paint;
            paint.setAntiAlias(true);
            paint.setColor(white);
            canvas.drawPath(SkPathBuilder(SkPathFillType::kEvenOdd).addOval(box(300 + i * 40, 160, 30, 30)).addOval(box(302 + i * 40, 162, 26, 26)).detach(), paint);
        }
        fill(canvas, piece, box(0, 300, 800, 50), 0xFF111111);
        text(canvas, 20, 330, 16, 0xFFEEEEEE);
        fill(canvas, piece, box(20, 370, 350, 54), 0xFF1E1B4B);
        fill(canvas, piece, box(20, 450, 90, 32), 0xFF1F2028);
        text(canvas, 30, 470, 14, white, 4);
    };
    Page author(800, 600), page(800, 600);
    author.paintAsItIs(painter);
    page.paint(painter);
    auto kept = [&](SkRect rect) {
        for (int y = rect.fTop; y < rect.fBottom; ++y) {
            if (memcmp(author.pixels.getAddr32(rect.fLeft, y), page.pixels.getAddr32(rect.fLeft, y), rect.width() * 4))
                return false;
        }
        return true;
    };
    for (int i = 0; i < 4; ++i)
        expect(page.at(60 + i * 100, 50) == blues[i], "a palette's colour is shown true", i, i);
    expect(contrast(ink(page, 20, 90, 12), page.at(5, 5)) >= 7, "its names are read");
    expect(kept(box(20, 120, 220, 130)), "a colour picker's field is shown true");
    expect(kept(box(20, 260, 220, 16)), "a row of all hues is shown true");
    expect(page.at(315, 175) == 0xFFF5F5DC && page.at(355, 175) == 0xFFE0F2E9 && page.at(395, 175) == 0xFF36454F, "round choices with a ring are shown true");
    expect(tone(page.at(305, 135)).l < 0.5f, "a legend's small box is not", tone(page.at(305, 135)).l, 0.5);
    expect(kept(box(0, 300, 800, 50)), "a black band stays, and what lies on it");
    expect(kept(box(20, 370, 350, 54)), "a dark panel stays");
    expect(tone(page.at(100, 455)).distance(tone(page.at(5, 5))) >= 0.04f, "a small dark button is seen on the dark page", tone(page.at(100, 455)).distance(tone(page.at(5, 5))), 0.04);
}

// A dialog's white veil fades into the page's ground: into the dark one,
// also with a banner that stays dark in the middle of it, and in pieces.
static void veils()
{
    auto painter = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 1280, 800), white);
        fill(canvas, piece, box(60, 80, 1160, 440), 0xFF4A2C1F);
        fill(canvas, piece, box(0, 0, 1280, 800), 0xA6FFFFFF);
        fill(canvas, piece, box(440, 300, 340, 160), white);
    };
    Page page(1280, 800);
    page.paint(painter);
    auto whole = page.at(20, 20), banner = page.at(100, 100);
    expect(tone(whole).l < 0.35f && tone(banner).l < 0.4f, "a veil over a page with a dark banner is dark", tone(whole).l, tone(banner).l);
    auto dialog = page.at(600, 380);
    expect(tone(dialog).l > tone(page.at(400, 380)).l && tone(dialog).l > tone(whole).l && tone(dialog).l < 0.35f, "the dialog lies above it and above the banner", tone(dialog).l, tone(page.at(400, 380)).l);
    page.paint(painter, box(200, 100, 200, 100));
    expect(page.at(220, 120) == banner, "and in a piece over the banner", tone(page.at(220, 120)).l, tone(banner).l);

    // Over the banner alone it belongs to that.
    auto bannered = [](bool open) {
        return [open](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 1280, 800), white);
            fill(canvas, piece, box(60, 80, 1160, 640), 0xFF4A2C1F);
            if (open)
                fill(canvas, piece, box(100, 100, 400, 300), 0xA6FFFFFF);
        };
    };
    Page panel(1280, 800);
    panel.paint(bannered(true));
    expect(tone(panel.at(300, 200)).l > 0.75f, "a light panel on a dark banner stays", tone(panel.at(300, 200)).l, 0.75);
    Page opened(1280, 800);
    opened.paint(bannered(false));
    opened.paint(bannered(true), box(100, 100, 400, 300));
    expect(opened.at(300, 200) == panel.at(300, 200), "and one that opens on it", tone(opened.at(300, 200)).l, tone(panel.at(300, 200)).l);
}

// Pale waves behind a header, and one of white at a quarter over them and
// over the bare page, where nobody sees it.
static void films()
{
    Page page(1280, 400);
    page.paint([](SkCanvas& canvas, const SkRect& piece) {
        SkPaint base;
        base.setColor(white);
        base.setBlendMode(SkBlendMode::kSrc);
        canvas.drawRect(piece, base);
        fill(canvas, piece, box(0, 0, 400, 80), 0x59C9B6DE);
        fill(canvas, piece, box(0, 0, 300, 200), 0x59C9B6DE);
        // (A shape, as a drawing has it.)
        SkPaint paint;
        paint.setAntiAlias(true);
        paint.setColor(0x40FFFFFF);
        canvas.drawPath(SkPathBuilder().moveTo(-20, -10).lineTo(620, -10).quadTo(620, 90, 500, 90).lineTo(100, 90).quadTo(-20, 90, -20, -10).close().detach(), paint);
        // (A shop's menu lies on it, at some places of its way.)
        text(canvas, 420, 30, 15, black);
        fill(canvas, piece, box(20, 120, 240, 60), 0x90FFFFFF);
        text(canvas, 40, 150, 15, black);
    });
    auto bare = page.at(900, 300);
    expect(page.at(500, 50) == bare, "a film of the page's colour is not seen on the page", tone(page.at(500, 50)).l, tone(bare).l);
    auto covered = tone(page.at(350, 85)), tint = tone(page.at(280, 150)), both = tone(page.at(350, 40));
    expect(covered.distance(tone(bare)) < 0.004f && both.distance(tone(bare)) > 0.01f && both.chroma() > tone(bare).chroma(), "a wave under it is still one", both.l, tone(bare).l);
    expect(tone(page.at(230, 130)).distance(tint) > 0.03f && tone(page.at(230, 130)).l < 0.35f, "a light card with words on a wave is a card", tone(page.at(230, 130)).l, tint.l);

    // What lies on the film, with its middle beside the wave, lies on the page:
    // its shade does not change as the film moves beneath it.
    SkColor strips[3];
    for (int at = 0; at < 3; ++at) {
        Page moving(1280, 400);
        moving.paint([&](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 1280, 400), white);
            fill(canvas, piece, box(0, 0, 400, 80), 0x59C9B6DE);
            if (at) {
                SkPaint paint;
                paint.setAntiAlias(true);
                if (at == 1)
                    paint.setColor(0x40FFFFFF);
                else
                    paint.setShader(fade({ 0, 0 }, { 700, 0 }, { SkColor4f { 1, 1, 1, 1 }, SkColor4f { 1, 1, 1, 0 } }));
                canvas.drawPath(SkPathBuilder().moveTo(-20, -10).lineTo(700, -10).quadTo(700, 90, 500, 90).lineTo(100, 90).quadTo(-20, 90, -20, -10).close().detach(), paint);
            }
            fill(canvas, piece, box(0, 0, 1280, 42), 0xFFF0F3F7);
        });
        strips[at] = moving.at(900, 20);
    }
    expect(strips[1] == strips[0], "a strip over a moving film keeps its shade", tone(strips[1]).l, tone(strips[0]).l);
    expect(strips[2] == strips[0], "and over a fading one", tone(strips[2]).l, tone(strips[0]).l);

    // The same wave as an SVG has it often: a box of its colour, cut to its
    // shape. A white band below it, on nothing but the page, is the page.
    Page cut(1280, 400);
    cut.paint([](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 1280, 400), white);
        canvas.save();
        canvas.clipPath(SkPathBuilder().moveTo(0, 0).lineTo(760, 0).quadTo(300, 60, 0, 220).close().detach(), true);
        fill(canvas, piece, box(0, 0, 760, 220), 0x59C9B6DE);
        canvas.restore();
        fill(canvas, piece, box(0, 180, 1280, 44), white);
        text(canvas, 600, 208, 15, black);
        fill(canvas, piece, box(20, 20, 200, 60), white);
    });
    expect(cut.at(1000, 200) == bare && cut.at(700, 150) == bare, "a band beside a wave is not on it", tone(cut.at(1000, 200)).l, tone(bare).l);
    expect(tone(cut.at(300, 20)).distance(tone(bare)) > 0.02f && cut.at(100, 50) != cut.at(300, 20), "a wave cut to its shape is still one", tone(cut.at(300, 20)).l, tone(bare).l);

    // And one filled with a gradient: its curve's control points reach down
    // to the middle of the band, what is seen of it does not.
    Page curve(1280, 400);
    curve.paint([](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 1280, 400), white);
        SkPaint paint;
        paint.setShader(fade({ 0, 0 }, { 760, 0 }, { SkColor4f::FromColor(0x59C9B6DE), SkColor4f::FromColor(0x59BDCDEF) }));
        canvas.drawPath(SkPathBuilder().moveTo(0, 0).lineTo(760, 0).quadTo(300, 60, 0, 220).close().detach(), paint);
        fill(canvas, piece, box(0, 180, 1280, 44), white);
        text(canvas, 600, 208, 15, black);
    });
    expect(curve.at(1000, 200) == bare && curve.at(700, 150) == bare, "a band beside a wave with a gradient is not on it", tone(curve.at(1000, 200)).l, tone(bare).l);
    expect(tone(curve.at(300, 20)).distance(tone(bare)) > 0.02f, "a wave with a gradient is still one", tone(curve.at(300, 20)).l, tone(bare).l);

    // A border with a gradient is not what lies in it.
    for (bool strokes : { false, true }) {
        Page ring(400, 300);
        ring.paint([&](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 400, 300), white);
            SkPaint paint;
            paint.setAntiAlias(true);
            paint.setShader(fade({ 50, 0 }, { 350, 0 }, { SkColor4f::FromColor(0xFF101040), SkColor4f::FromColor(0xFF402010) }));
            auto outer = SkRRect::MakeRectXY(box(50, 50, 300, 100), 12, 12);
            if (strokes) {
                paint.setStyle(SkPaint::kStroke_Style);
                paint.setStrokeWidth(3);
                canvas.drawRRect(outer, paint);
            } else {
                auto inner = outer;
                inner.inset(3, 3);
                canvas.drawDRRect(outer, inner, paint);
            }
            SkPaint ink;
            ink.setColor(black);
            canvas.drawPath(SkPathBuilder().moveTo(100, 80).lineTo(130, 95).lineTo(100, 110).close().detach(), ink);
        });
        expect(tone(ring.at(106, 95)).l > 0.6f, strokes ? "a sign within a line with a gradient" : "a sign within a border with a gradient", tone(ring.at(106, 95)).l, 0.6f);
    }
}

// How many of a recording's draws read a picture's pixels or change colours
// one by one while they are painted.
struct DearDraws : SkNWayCanvas {
    DearDraws()
        : SkNWayCanvas(1280, 400)
    {
    }
    void look(const SkPaint* paint) { count += paint && (paint->getColorFilter() || paint->getShader()); }
    void onDrawImage2(const SkImage*, SkScalar, SkScalar, const SkSamplingOptions&, const SkPaint*) override { ++count; }
    void onDrawImageRect2(const SkImage*, const SkRect&, const SkRect&, const SkSamplingOptions&, const SkPaint*, SrcRectConstraint) override { ++count; }
    void onDrawRect(const SkRect&, const SkPaint& paint) override { look(&paint); }
    void onDrawPaint(const SkPaint& paint) override { look(&paint); }
    int count { 0 };
};

// Pictures of one colour all over (what stands where a picture is still to
// come, a tile of one pixel): areas of their new colour, and painted so.
static void placeholders()
{
    auto image = [](SkColor color) {
        SkBitmap bitmap;
        bitmap.allocPixels(SkImageInfo::MakeN32Premul(flatSize, flatSize));
        bitmap.eraseColor(color);
        return bitmap.asImage();
    };
    auto grey = image(0xFFD9D9D9), pale = image(0xFFEEF2F7), film = image(0x80D9D9D9);
    auto painter = [&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 1280, 400), white);
        SkPaint paint;
        canvas.drawImageRect(grey, SkRect::MakeWH(flatSize, flatSize), box(20, 20, 200, 200), SkSamplingOptions(SkFilterMode::kLinear), &paint, SkCanvas::kStrict_SrcRectConstraint);
        canvas.drawImageRect(grey, SkRect::MakeWH(flatSize, flatSize), box(240, 20, 200, 200), SkSamplingOptions(SkFilterMode::kLinear), nullptr, SkCanvas::kStrict_SrcRectConstraint);
        fill(canvas, piece, box(460, 20, 200, 200), 0xFFD9D9D9);
        paint.setAlphaf(0.5f);
        canvas.drawImage(grey, 700, 20, SkSamplingOptions(), &paint);
        SkPaint tiles;
        tiles.setShader(pale->makeShader(SkTileMode::kRepeat, SkTileMode::kRepeat, SkSamplingOptions()));
        canvas.drawRect(box(800, 0, 400, 300), tiles);
        text(canvas, 820, 60, 16, 0xFF333333);
    };
    Page page(1280, 400);
    page.paint(painter);
    auto area = tone(page.at(560, 120));
    expect(area.l < 0.4f && tone(page.at(120, 120)).distance(area) < 0.01f, "a flat picture is an area of its colour", tone(page.at(120, 120)).l, area.l);
    expect(tone(page.at(340, 120)).distance(area) < 0.01f, "one drawn without a paint as well", tone(page.at(340, 120)).l, area.l);
    auto thin = tone(page.at(703, 23)), ground = tone(page.at(750, 23));
    expect(thin.distance(ground) > 0.002f && thin.distance(ground) < area.distance(ground), "its half see-through picture is half seen", thin.l, area.l);
    expect(tone(page.at(1100, 200)).l < 0.35f && contrast(page.at(1100, 200), page.at(823, 57)) > 4.5f, "a tile of one colour is a ground for text", tone(page.at(1100, 200)).l, 0.35f);

    auto costs = [&](const Page::Painter& what) {
        SkPictureRecorder recorder;
        what(*recorder.beginRecording(1280, 400), box(0, 0, 1280, 400));
        mlxDarkenRecording(recorder, page.where, page.palette);
        DearDraws draws;
        recorder.finishRecordingAsPicture()->playback(&draws);
        return draws.count;
    };
    int dear = costs(painter);
    expect(!dear, "they are painted without reading a pixel", dear, 0);

    // What is not simply its colour everywhere stays a picture.
    Page part(1280, 400);
    auto odd = [&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 1280, 400), white);
        SkPaint paint;
        canvas.drawImageRect(film, SkRect::MakeWH(flatSize, flatSize), box(20, 20, 200, 200), SkSamplingOptions(), &paint, SkCanvas::kStrict_SrcRectConstraint);
        SkPaint once;
        once.setShader(grey->makeShader(SkTileMode::kDecal, SkTileMode::kDecal, SkSamplingOptions()));
        canvas.drawRect(box(0, 300, 1280, 100), once);
        once.setShader(grey->makeShader(SkTileMode::kDecal, SkTileMode::kDecal, SkSamplingOptions(), SkMatrix::Translate(900, 320)));
        canvas.drawRect(box(800, 300, 400, 100), once);
    };
    part.paint(odd);
    auto bare = part.at(600, 100);
    expect(part.at(1100, 380) == bare && part.at(903, 323) != bare, "a picture painted once is not spread", tone(part.at(1100, 380)).l, tone(bare).l);
    auto see = tone(part.at(120, 120));
    expect(see.distance(tone(bare)) > 0.002f && see.distance(tone(bare)) < area.distance(tone(bare)), "a film stays a film", see.l, tone(bare).l);
}

// A logo in two pictures, one over the other: the second lies on the page,
// not on the first; on a photo it lies on that.
static void layeredLogos()
{
    auto part = [](SkColor color, bool whole) {
        SkBitmap bitmap;
        bitmap.allocPixels(SkImageInfo::MakeN32Premul(40, 30));
        bitmap.eraseColor(whole ? color : SK_ColorTRANSPARENT);
        SkCanvas canvas(bitmap);
        SkPaint paint;
        paint.setColor(color);
        canvas.drawRect(box(15, 10, 10, 10), paint);
        return bitmap.asImage();
    };
    for (bool whole : { false, true }) {
        auto lower = part(0x50D0A060, whole), upper = part(SK_ColorWHITE, false);
        if (whole)
            lower = part(0xFFD0A060, true);
        Page page(400, 300);
        page.paint([&](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 400, 300), white);
            SkPaint paint;
            for (auto& image : { lower, upper })
                canvas.drawImageRect(image, SkRect::MakeWH(40, 30), box(20, 20, 40, 30), SkSamplingOptions(), &paint, SkCanvas::kStrict_SrcRectConstraint);
        });
        bool onPage = lastPlace.authorGround.toSkColor() == white && lastPlace.ground.toSkColor() == page.at(300, 200);
        expect(onPage == !whole, whole ? "a sign on a photo lies on that" : "a logo's second layer lies on the page", tone(lastPlace.authorGround.toSkColor()).l, 1);
    }
}

// A stack of colours, each sheet a little shorter than the one it lies on,
// two of them layers of their own while they move.
static void stacks()
{
    const SkColor colors[] = { 0xFFCA6180, 0xFFFCB7C7, 0xFFF7FFE0, 0xFF9ED3DC };
    const float heights[] = { 215, 183, 144, 88 };
    auto painter = [&](int count) {
        return [&, count](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 800, 600), white);
            for (int i = 0; i < count; ++i)
                fill(canvas, piece, box(100, 50, 215, heights[i]), colors[i]);
        };
    };
    auto isTrue = [&](Page& page, int count, const char* what) {
        for (int i = 0; i < count; ++i)
            expect(page.at(200, 50 + heights[i] - 5) == colors[i], what, i, i);
    };
    Page page(800, 600);
    page.paint(painter(4));
    isTrue(page, 4, "a stack of colours is shown true");
    page.paint(painter(4), box(100, 50, 215, 88));
    page.paint(painter(4), box(0, 0, 200, 120));
    isTrue(page, 4, "and painted again in pieces");

    // The upper two came back from layers of their own.
    Page two(800, 600);
    two.paint(painter(2));
    expect(two.at(200, 220) != colors[1], "two are none");
    two.paint(painter(4), box(100, 50, 215, 144));
    expect(two.at(200, 60) == colors[3] && two.at(200, 180) == colors[2], "a stack is known by what is left of it beyond the piece");
    auto again = two.ground.takeAgain();
    expect(again == box(100, 50, 215, 215), "all of it is to be painted again", again.height(), 215);
    two.paint(painter(4), again);
    isTrue(two, 4, "then it is shown true");
    expect(two.ground.takeAgain().isEmpty(), "and that was all");

    // As layers.
    Page base(800, 600), upper(215, 144), top(215, 88);
    base.paint(painter(2));
    auto sheet = [&](Page& page, SkPoint offset) {
        page.where.sheet = [&, offset](SkPoint point, MlxDarkGround::Area& area) {
            point += offset;
            const MlxDarkGround::Area* found = &page == &top && point.fY < 144 ? upper.ground.at(point.fX, point.fY) : nullptr;
            if (found) {
                area = *found;
                area.rect.offset(-offset.fX, -offset.fY);
                return true;
            }
            found = base.ground.at(point.fX + 100, point.fY + 50);
            if (!found)
                return false;
            area = *found;
            area.rect.offset(-100 - offset.fX, -50 - offset.fY);
            return true;
        };
        page.where.choose = [&](const SkRect& rect) { base.ground.choose(rect.makeOffset(100, 50)); };
    };
    sheet(upper, { 0, 0 });
    sheet(top, { 0, 0 });
    upper.paint([&](SkCanvas& canvas, const SkRect& piece) { fill(canvas, piece, box(0, 0, 215, 144), colors[2]); });
    top.paint([&](SkCanvas& canvas, const SkRect& piece) { fill(canvas, piece, box(0, 0, 215, 88), colors[3]); });
    expect(upper.at(100, 100) == colors[2] && top.at(100, 50) == colors[3], "sheets that are layers are shown true over the others");
    again = base.ground.takeAgain();
    expect(again == box(100, 50, 215, 215), "which are to be painted again", again.height(), 215);
    base.paint(painter(2), again);
    isTrue(base, 2, "and are shown true then");
    base.paint(painter(2));
    isTrue(base, 2, "and stay so");

    // A card with a head of its own colour is no choice.
    Page card(800, 600), head(300, 40);
    card.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), 0xFFF0F0F0);
        fill(canvas, piece, box(100, 50, 300, 200), white);
    });
    head.where.sheet = [&](SkPoint point, MlxDarkGround::Area& area) {
        auto* found = card.ground.at(point.fX + 100, point.fY + 50);
        if (!found)
            return false;
        area = *found;
        area.rect.offset(-100, -50);
        return true;
    };
    head.paint([&](SkCanvas& canvas, const SkRect& piece) { fill(canvas, piece, box(0, 0, 300, 40), 0xFFDCEBFF); });
    expect(tone(head.at(100, 20)).l < 0.5f, "a card's head is no choice of colours", tone(head.at(100, 20)).l, 0.5);
}

// Boxes as WebKit draws them: a rounded border is a fill of the whole box
// with the box within it cut out, each side for itself; an arrow is two
// turned strokes; a hairline is a path. Buttons, a veil, colours in a stack.
// White on a coloured band of a light page and on a dark page: a field to
// write in turns, a button stays.
static void fields()
{
    auto draw = [](SkCanvas& canvas, const SkRect& piece, SkColor paper) {
        fill(canvas, piece, box(0, 0, 800, 300), paper);
        fill(canvas, piece, box(0, 0, 800, 80), 0xFF1D70B8);
        fill(canvas, piece, box(20, 20, 290, 36), white);
        text(canvas, 28, 43, 14, 0xFF404040, 8);
        rounded(canvas, box(330, 20, 200, 36), white);
        rounded(canvas, box(560, 20, 130, 36), white);
        text(canvas, 590, 43, 14, 0xFF1D70B8, 5);
        // (One nearly filled by its words.)
        fill(canvas, piece, box(20, 84, 146, 40), paper == white ? SkColor(0xFF1D70B8) : paper);
        fill(canvas, piece, box(20, 86, 146, 36), white);
        text(canvas, 30, 109, 16, 0xFF115E92, 7);
    };
    Page page(800, 300);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) { draw(canvas, piece, white); });
    expect(page.at(5, 5) == 0xFF1D70B8, "a coloured band stays");
    expect(tone(page.at(300, 25)).l < 0.35f && tone(page.at(340, 30)).l < 0.35f, "a white field on it is dark", tone(page.at(300, 25)).l, 0.35);
    expect(contrast(ink(page, 28, 43, 14), page.at(300, 25)) >= 7, "what stands in it", contrast(ink(page, 28, 43, 14), page.at(300, 25)), 7);
    expect(page.at(570, 30) == white && ink(page, 590, 43, 14) == 0xFF1D70B8, "a white button on it stays");
    Page dark(800, 300);
    dark.paint([&](SkCanvas& canvas, const SkRect& piece) { draw(canvas, piece, 0xFF16181D); });
    expect(tone(dark.at(300, 25)).l < 0.35f && tone(dark.at(340, 30)).l < 0.35f && contrast(ink(dark, 28, 43, 14), dark.at(300, 25)) >= 7, "a dark page's white fields turn too", tone(dark.at(300, 25)).l, 0.35);
    expect(dark.at(570, 30) == white && dark.at(5, 5) == 0xFF1D70B8, "its white button stays");
    expect(tone(dark.at(23, 90)).l < 0.35f, "a field nearly filled by its words", tone(dark.at(23, 90)).l, 0.35);
}

static void boxes()
{
    const SkColor stack[] = { 0xFF9FD3DD, 0xFFF9FFDF, 0xFFFFB7C9, 0xFFCF6283 };
    Page page(800, 600);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        SkPaint paint;
        paint.setAntiAlias(true);
        paint.setColor(0xFF515560);
        const SkRect sides[] = { box(20, 20, 336, 41), box(20, 27, 336, 41), box(20, 20, 41, 48), box(315, 20, 41, 48) };
        for (auto& side : sides) {
            canvas.save();
            canvas.clipRect(side);
            canvas.clipRRect(SkRRect::MakeRectXY(box(21, 21, 334, 46), 3, 3), SkClipOp::kDifference, true);
            canvas.drawRRect(SkRRect::MakeRectXY(box(20, 20, 336, 48), 4, 4), paint);
            canvas.restore();
        }
        rounded(canvas, box(21, 21, 334, 46), white, 3);
        text(canvas, 40, 48, 16, 0xFF404040);
        paint.setColor(black);
        canvas.save();
        canvas.translate(500, 40);
        canvas.rotate(45);
        canvas.drawRect(box(0, 0, 8, 2), paint);
        canvas.drawRect(box(0, 0, 2, 8), paint);
        canvas.restore();
        paint.setColor(0x14000000);
        canvas.drawPath(SkPath::Rect(box(0, 100, 800, 1)), paint);
        fill(canvas, piece, box(0, 104, 800, 5), 0xFFDDDDDD);
        rounded(canvas, box(20, 120, 90, 32), 0xFFEFEFEF, 4);
        text(canvas, 30, 140, 14, 0xFF202020, 5);
        rounded(canvas, box(130, 116, 150, 48), 0xFFE4E4E4, 4);
        text(canvas, 136, 132, 14, 0xFF202020, 5);
        fill(canvas, piece, box(0, 170, 800, 40), 0xFFEFEFEF);
        text(canvas, 30, 195, 14, 0xFF202020, 5);
        float y = 230;
        for (int i = 0; i < 4; ++i) {
            float height = i ? 32 - 4 * i : 80;
            fill(canvas, piece, box(20, y, 215, height), stack[i]);
            y += height;
        }
        // (The same, each on the one before and shorter.)
        for (int i = 0; i < 4; ++i)
            rounded(canvas, box(560, 116, 100, 80 - 16 * i), stack[3 - i], 6);
        fill(canvas, piece, box(400, 230, 400, 200), 0x806A6A6B);
        // A rule painted as a box's shadow (box-shadow: 0 1px).
        {
            SkPaint shadow;
            shadow.setImageFilter(SkImageFilters::DropShadowOnly(0, 1, 0, 0, SkColor4f::FromColor(0xFFC8CCD1), nullptr, nullptr));
            canvas.save();
            canvas.clipRect(box(420, 180, 120, 16), SkClipOp::kDifference);
            canvas.drawRect(box(420, 180, 120, 16), shadow);
            canvas.restore();
        }
        // A table's row: its second cell is empty.
        for (int i = 0; i < 3; ++i) {
            fill(canvas, piece, box(20 + i * 100, 385, 100, 24), 0xFFF3F3F3);
            if (i != 1)
                text(canvas, 26 + i * 100, 401, 13, black, 4);
        }
        // A flag, a pale word behind the page, a thin circle, a large drawing.
        const SkColor stripes[] = { black, 0xFFDD0000, 0xFFFFCE00 };
        for (int i = 0; i < 3; ++i)
            fill(canvas, piece, box(260, 230 + i * 6, 30, 6), stripes[i]);
        // The same as a drawing has it: thin, each a path of its own.
        canvas.save();
        canvas.translate(290, 228);
        canvas.scale(0.7f, 1.95f);
        for (int i = 0; i < 3; ++i) {
            paint.setColor(stripes[i]);
            canvas.drawPath(SkPathBuilder().moveTo(51.5f, 12.57f + i * 11).lineTo(46.13f, 12.57f + i * 11).lineTo(46.13f, 1.57f + i * 11).lineTo(51.50001f, 1.57f + i * 11).close().detach(), paint);
        }
        canvas.restore();
        text(canvas, 260, 330, 80, 0xFFE8E8F0, 2);
        paint.setColor(0xFFB9C0E0);
        paint.setStyle(SkPaint::kStroke_Style);
        paint.setStrokeWidth(1.5f);
        canvas.drawPath(SkPath::Oval(box(20, 440, 140, 140)), paint);
        paint.setStyle(SkPaint::kFill_Style);
        paint.setColor(0xFF0000EE);
        canvas.drawPath(SkPathBuilder(SkPathFillType::kEvenOdd).addOval(box(200, 440, 500, 150)).addOval(box(230, 460, 440, 110)).detach(), paint);
    });
    auto ground = page.at(700, 50);
    expect(page.at(150, 60) == ground, "a white field within a border that is painted by its sides", tone(page.at(150, 60)).l, tone(ground).l);
    expect(contrast(ink(page, 40, 48, 16), page.at(30, 30)) >= 7, "what is typed in it");
    float rim = contrast(page.at(150, 20), ground);
    expect(rim >= 1.5f && rim <= 4 && page.at(20, 44) == page.at(150, 20) && page.at(355, 44) == page.at(150, 20), "its border", rim, 1.5);
    expect(contrast(page.at(502, 43), ground) >= 7, "an arrow of two strokes", contrast(page.at(502, 43), ground), 7);
    float hair = contrast(page.at(300, 100), ground);
    expect(hair > 1.05f && hair < 1.4f, "a hairline that is a path", hair, 1.2);
    expect(tone(page.at(300, 106)).l > tone(ground).l + 0.03f && contrast(page.at(300, 106), ground) < 1.6f, "a thick rule is a line", contrast(page.at(300, 106), ground), 1.3);
    expect(tone(page.at(24, 145)).l > tone(ground).l + 0.02f, "a grey button is lifted", tone(page.at(24, 145)).l, tone(ground).l);
    expect(tone(page.at(140, 155)).l < tone(ground).l, "a hollow with words at its top lies below", tone(page.at(140, 155)).l, tone(ground).l);
    expect(tone(page.at(24, 200)).l < tone(ground).l, "a grey band lies below", tone(page.at(24, 200)).l, tone(ground).l);
    expect(page.at(30, 240) == stack[0] && page.at(30, 320) == stack[1] && page.at(30, 350) == stack[2] && page.at(30, 368) == stack[3], "a stack of colours is shown true");
    expect(page.at(610, 190) == stack[3] && page.at(610, 174) == stack[2] && page.at(610, 158) == stack[1] && page.at(610, 130) == stack[0], "a sheaf of colours is shown true");
    float cast = contrast(page.at(500, 196), ground);
    expect(tone(page.at(500, 196)).l > tone(ground).l && cast > 1.2f && cast < 1.8f, "a rule that is a shadow", cast, 1.6);
    {
        // A layer of one colour: an icon by its mask, a veil by its opacity.
        MlxDarkPalette palette;
        MlxDarkPlace place { SkColors::kWhite, SkColor4f::FromColor(ground), false };
        auto icon = mlxDarkFill({ SkColor4f::FromColor(0xFF404244), { 20, 20 }, 1280, 1, true, true }, place, palette);
        expect(contrast(icon.toSkColor(), ground) >= 4.5f, "an icon that is a layer with a mask", contrast(icon.toSkColor(), ground), 4.5);
        auto veil = mlxDarkFill({ SkColor4f::FromColor(0xFF6A6A6B), { 1280, 800 }, 1280, 0.5f }, place, palette);
        expect(tone(veil.toSkColor()).l < tone(ground).l, "a veil that is a layer", tone(veil.toSkColor()).l, tone(ground).l);
    }
    expect(page.at(22, 390) == page.at(170, 390) && page.at(170, 390) == page.at(222, 390), "the cells of a row are alike");
    expect(page.at(270, 233) == black && page.at(270, 239) == 0xFFDD0000 && page.at(270, 245) == 0xFFFFCE00, "a flag keeps its black");
    expect(page.at(324, 240) == black && page.at(324, 262) == 0xFFDD0000 && page.at(324, 284) == 0xFFFFCE00, "a thin one of paths too");
    float pale = contrast(ink(page, 260, 330, 80), ground);
    expect(pale > 1.1f && pale < 1.6f, "a huge pale word stays pale", pale, 1.25);
    float circle = 1;
    for (float x = 18; x < 24; x += 0.5f)
        circle = std::max(circle, contrast(page.at(x, 510), ground));
    expect(circle > 1.2f && circle < 2.6f, "a thin circle stays thin", circle, 1.8);
    expect(contrast(page.at(215, 515), ground) >= 2.9f, "a large drawing's dark shape is seen", contrast(page.at(215, 515), ground), 3);
    expect(tone(page.at(600, 300)).l < tone(ground).l - 0.03f, "a grey veil dims", tone(page.at(600, 300)).l, tone(ground).l);
}

static void fades()
{
    Page page(800, 600);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        SkPaint paint;
        // A page's light gradient, one from light to dark, one cut to text.
        paint.setShader(fade({ 0, 0 }, { 0, 200 }, { SkColor4f::FromColor(0xFFF8FBFF), SkColor4f::FromColor(0xFFDCE9F7) }));
        canvas.drawRect(box(0, 0, 800, 200), paint);
        text(canvas, 20, 100, 16, black);
        paint.setShader(fade({ 0, 0 }, { 800, 0 }, { SkColor4f::FromColor(0xFFFFFFFF), SkColor4f::FromColor(0xFF102040) }));
        canvas.drawRect(box(0, 200, 800, 100), paint);
        text(canvas, 20, 250, 16, black, 4);
        text(canvas, 700, 250, 16, white, 4);
        // From a colour to nothing, as CSS has it: no grey in the middle.
        SkColor4f stops[] = { SkColor4f::FromColor(0xFFD7D9E2), { 0, 0, 0, 0 } };
        SkGradient::Interpolation css;
        css.fInPremul = SkGradient::Interpolation::InPremul::kYes;
        const SkPoint ends[] = { { 0, 500 }, { 0, 580 } };
        paint.setShader(SkShaders::LinearGradient(ends, { { stops, SkTileMode::kClamp }, css }));
        canvas.drawRect(box(0, 500, 800, 80), paint);
        text(canvas, 20, 545, 15, 0xFF0035C7);
        canvas.save();
        canvas.clipShader(fade({ 0, 380 }, { 0, 390 }, { { 0, 0, 0, 0 }, { 0, 0, 0, 1 } }));
        paint.setShader(fade({ 0, 0 }, { 300, 0 }, { SkColor4f::FromColor(0xFF301060), SkColor4f::FromColor(0xFF601030) }));
        canvas.drawRect(box(20, 400, 300, 40), paint);
        canvas.restore();
    });
    expect(tone(page.at(5, 5)).l < 0.35f && tone(page.at(5, 190)).l < 0.4f, "a light gradient is dark", tone(page.at(5, 190)).l, 0.4);
    expect(contrast(ink(page, 20, 100, 16), page.at(15, 95)) >= 7, "text on it");
    expect(contrast(ink(page, 20, 250, 16), page.at(15, 245)) >= 7, "text on the light end", contrast(ink(page, 20, 250, 16), page.at(15, 245)), 7);
    expect(contrast(ink(page, 700, 250, 16), page.at(695, 245)) >= 7, "text on the dark end", contrast(ink(page, 700, 250, 16), page.at(695, 245)), 7);
    float link = contrast(ink(page, 20, 545, 15), page.at(15, 540));
    expect(link >= 6, "a link on a gradient to nothing", link, 6);
    float cut = std::min(contrast(page.at(30, 420), page.at(5, 420)), contrast(page.at(310, 420), page.at(5, 420)));
    expect(cut >= 3, "a gradient cut to text is read", cut, 3);
}

// The farthest that a colour is from what it is in the other.
static int apart(const SkBitmap& one, const SkBitmap& other)
{
    int most = 0;
    for (int y = 0; y < one.height(); ++y) {
        auto *first = reinterpret_cast<const uint8_t*>(one.getAddr32(0, y)), *second = reinterpret_cast<const uint8_t*>(other.getAddr32(0, y));
        for (int x = 0; x < one.width() * 4; ++x)
            most = std::max(most, first[x] > second[x] ? first[x] - second[x] : second[x] - first[x]);
    }
    return most;
}

// What the pointer is over is painted again alone, in another colour, and
// again as it was: each time as in the whole page (a remembered ground is
// one of whole bytes: 2 off).
static void hovered()
{
    struct {
        const char* what;
        SkRect rect;
        SkColor ground, color, other;
    } boxes[] = {
        { "a table's row", box(20, 40, 700, 36), white, 0xFFF9FAFB, 0xFFEFF6FF },
        { "a button", box(20, 100, 120, 32), white, 0xFFF3F4F6, 0xFFE5E7EB },
        { "a link in a bar", box(200, 100, 90, 28), white, white, 0xFFEEF2FF },
        { "a card", box(20, 220, 260, 160), 0xFFF3F4F6, white, 0xFFFAFAFA },
        { "a tile", box(320, 220, 160, 90), 0xFFF3F4F6, 0xFFE5E7EB, 0xFFDBEAFE },
        { "a white button", box(520, 220, 140, 40), 0xFF1D4ED8, white, 0xFFDBEAFE },
    };
    for (float scale : { 1.f, 1.5f }) {
        for (auto& hovered : boxes) {
            auto painter = [&](bool over) {
                return [&, over](SkCanvas& canvas, const SkRect& piece) {
                    fill(canvas, piece, box(0, 0, 800, 600), white);
                    fill(canvas, piece, box(0, 200, 500, 300), 0xFFF3F4F6);
                    fill(canvas, piece, box(500, 200, 300, 300), 0xFF1D4ED8);
                    for (auto& each : boxes) {
                        auto color = over && &each == &hovered ? each.other : each.color;
                        if (each.rect.width() == 700) { // (A row is painted by its cells.)
                            fill(canvas, piece, box(20, 40, 350, 36), color);
                            fill(canvas, piece, box(370, 40, 350, 36), color);
                            text(canvas, 380, 64, 14, 0xFF374151, 3);
                        } else
                            fill(canvas, piece, each.rect, color);
                        text(canvas, each.rect.fLeft + 12, each.rect.fTop + 22, 14, 0xFF374151, 3);
                    }
                };
            };
            Page page(800, 600, scale), over(800, 600, scale), out(800, 600, scale);
            out.paint(painter(false));
            over.paint(painter(true));
            page.paint(painter(false));
            for (int turn = 0; turn < 3; ++turn) {
                page.paint(painter(true), hovered.rect);
                expect(apart(page.pixels, over.pixels) <= 2, hovered.what, apart(page.pixels, over.pixels), 2);
                page.paint(painter(false), hovered.rect);
                expect(apart(page.pixels, out.pixels) <= 2, hovered.what, apart(page.pixels, out.pixels), 2);
            }
        }
    }
}

// A view transition: a picture of the page as it was, taken dark, and over
// it the page as it is now, each added to the other (plus-lighter).
static void transitions()
{
    constexpr SkColor old = 0xFF1E2028, oldInk = 0xFFE0E4EC;
    auto taken = [](SkCanvas& canvas) {
        mlxDarkNoteBegin(canvas, box(0, 0, 300, 100), MlxDarkNote::Taken, 1);
        canvas.drawImage(picture(old, 300, 100), 0, 0);
        canvas.drawImage(picture(oldInk, 20, 20), 200, 40);
        mlxDarkNoteEnd(canvas);
    };
    auto now = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 300, 100), white);
        text(canvas, 20, 60, 16, 0xFF1F2937, 6);
        rounded(canvas, box(150, 20, 100, 60), 0xFFF3F4F6);
    };
    Page before(300, 100), plain(300, 100), page(300, 100), added(300, 100);
    before.paint([&](SkCanvas& canvas, const SkRect&) { taken(canvas); });
    expect(before.at(5, 5) == old && before.at(210, 50) == oldInk, "a picture taken of the dark page stays as it is");
    expect(before.ground.isEmpty(), "and is nobody's ground");
    plain.paint(now);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        taken(canvas);
        now(canvas, piece);
    });
    expect(same(plain.pixels, page.pixels), "the page over it is as without it");
    added.paint([&](SkCanvas& canvas, const SkRect& piece) {
        SkPaint paint;
        paint.setBlendMode(SkBlendMode::kPlus);
        canvas.saveLayer(nullptr, &paint);
        now(canvas, piece);
        canvas.restore();
    });
    expect(same(plain.pixels, added.pixels), "and when it is added to it");
}

static void groups()
{
    Page page(800, 600);
    auto within = [](SkCanvas& canvas, SkBlendMode mode, float alpha, auto&& paints) {
        SkPaint paint;
        paint.setBlendMode(mode);
        paint.setAlphaf(alpha);
        canvas.saveLayer(nullptr, &paint);
        paints();
        canvas.restore();
    };
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        within(canvas, SkBlendMode::kMultiply, 1, [&] { text(canvas, 20, 40, 20, 0xFF203080, 4); });
        within(canvas, SkBlendMode::kDifference, 1, [&] { text(canvas, 20, 80, 20, white, 4); });
        within(canvas, SkBlendMode::kScreen, 1, [&] { text(canvas, 20, 120, 20, 0xFF804020, 4); });
        within(canvas, SkBlendMode::kDarken, 1, [&] { text(canvas, 20, 160, 20, 0xFF404040, 4); });
        within(canvas, SkBlendMode::kSrcOver, 0.6f, [&] { text(canvas, 20, 200, 20, black, 4); });
        // A mask cuts a dark box to a sign.
        within(canvas, SkBlendMode::kSrcOver, 1, [&] {
            rounded(canvas, box(20, 220, 60, 60), 0xFF202020, 0);
            within(canvas, SkBlendMode::kDstIn, 1, [&] { rounded(canvas, box(30, 230, 40, 40), black, 0); });
        });
        // background-clip: text: a gradient under a mask of letters.
        within(canvas, SkBlendMode::kSrcOver, 1, [&] {
            SkPaint paint;
            paint.setShader(fade({ 120, 0 }, { 500, 0 }, { SkColor4f::FromColor(0xFF7C2D12), SkColor4f::FromColor(0xFF1E3A8A) }));
            canvas.drawRect(box(120, 220, 400, 60), paint);
            within(canvas, SkBlendMode::kDstIn, 1, [&] { text(canvas, 120, 260, 30, black, 12); });
        });
        // The same as WebKit's own drawing of it: letters, then the gradient
        // in their shape; and a sign's colour in a box's.
        within(canvas, SkBlendMode::kSrcOver, 1, [&] {
            text(canvas, 120, 560, 30, black, 12);
            within(canvas, SkBlendMode::kSrcIn, 1, [&] {
                SkPaint paint;
                paint.setShader(fade({ 120, 0 }, { 500, 0 }, { SkColor4f::FromColor(0xFF7C2D12), SkColor4f::FromColor(0xFF1E3A8A) }));
                canvas.drawRect(box(120, 520, 400, 60), paint);
            });
        });
        within(canvas, SkBlendMode::kSrcOver, 1, [&] {
            rounded(canvas, box(30, 530, 40, 40), black, 0);
            within(canvas, SkBlendMode::kSrcIn, 1, [&] { rounded(canvas, box(20, 520, 60, 60), 0xFF303030, 0); });
        });
        // difference on a dark header
        fill(canvas, piece, box(0, 300, 800, 60), 0xFF101820);
        within(canvas, SkBlendMode::kDifference, 1, [&] { text(canvas, 20, 340, 20, white, 4); });
        fill(canvas, piece, box(0, 400, 800, 100), 0xFFFFD54F);
        within(canvas, SkBlendMode::kMultiply, 1, [&] { text(canvas, 20, 440, 20, 0xFF333333, 4); });
    });
    SkColor ground = page.at(5, 5);
    struct {
        const char* what;
        float y;
        float least;
    } texts[] = { { "multiply", 40, 4.5f }, { "difference", 80, 7 }, { "screen", 120, 1.5f }, { "darken", 160, 4.5f }, { "a faded group", 200, 4.5f } };
    for (auto& each : texts)
        expect(contrast(ink(page, 20, each.y, 20), ground) >= each.least, each.what, contrast(ink(page, 20, each.y, 20), ground), each.least);
    expect(contrast(page.at(50, 250), ground) >= 3 && page.at(24, 224) == ground, "a sign cut by a mask", contrast(page.at(50, 250), ground), 3);
    float letters = std::min(contrast(ink(page, 120, 260, 30), ground), contrast(ink(page, 450, 260, 30), ground));
    expect(letters >= 3 && page.at(300, 225) == ground, "a gradient seen through letters", letters, 3);
    letters = std::min(contrast(ink(page, 120, 560, 30), ground), contrast(ink(page, 450, 560, 30), ground));
    expect(letters >= 3 && page.at(300, 525) == ground, "a gradient laid into letters", letters, 3);
    expect(contrast(page.at(50, 550), ground) >= 3 && page.at(24, 524) == ground, "a colour laid into a sign", contrast(page.at(50, 550), ground), 3);
    expect(contrast(ink(page, 20, 340, 20), page.at(5, 340)) >= 7, "difference on a dark header");
    expect(contrast(ink(page, 20, 440, 20), page.at(5, 440)) >= 4.5f, "multiply on a coloured field", contrast(ink(page, 20, 440, 20), page.at(5, 440)), 4.5);
}

static void shadows()
{
    auto painter = [](SkColor color, float blur) {
        return [=](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 400, 300), 0xFFF0F0F0);
            SkPaint paint;
            paint.setAntiAlias(true);
            paint.setImageFilter(SkImageFilters::DropShadowOnly(0, 0, blur, blur, color, nullptr));
            canvas.drawRRect(SkRRect::MakeRectXY(box(100, 100, 200, 100), 6, 6), paint);
            rounded(canvas, box(100, 100, 200, 100), white);
        };
    };
    Page page(400, 300);
    page.paint(painter(0x80000000, 6));
    expect(tone(page.at(200, 95)).l <= tone(page.at(5, 5)).l, "a shadow is a shadow", tone(page.at(200, 95)).l, tone(page.at(5, 5)).l);
    page.paint(painter(0xFFFFFFFF, 6));
    expect(tone(page.at(200, 95)).l <= tone(page.at(5, 5)).l + 0.01f, "a white shadow does not glow", tone(page.at(200, 95)).l, tone(page.at(5, 5)).l);

    // A grey one is a black one then, moved and blurred as it was, and not
    // painted through a filter more than that.
    auto moved = [](SkColor color, bool within) {
        return [=](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 400, 300), 0xFFF0F0F0);
            SkPaint paint;
            paint.setAntiAlias(true);
            if (within)
                paint.setImageFilter(SkImageFilters::ColorFilter(SkColorFilters::Blend(color, SkBlendMode::kSrcIn), SkImageFilters::DropShadowOnly(3, 11, 6, 6, SK_ColorBLACK, nullptr)));
            else
                paint.setImageFilter(SkImageFilters::DropShadowOnly(3, 11, 6, 6, color, nullptr));
            canvas.drawRRect(SkRRect::MakeRectXY(box(100, 100, 200, 100), 6, 6), paint);
        };
    };
    struct Filters : SkNWayCanvas {
        Filters()
            : SkNWayCanvas(400, 300)
        {
        }
        void onDrawRRect(const SkRRect&, const SkPaint& paint) override
        {
            for (auto* filter = paint.getImageFilter(); filter; filter = filter->countInputs() ? filter->getInput(0) : nullptr)
                ++count;
        }
        int count { 0 };
    };
    for (bool within : { false, true }) {
        Page grey(400, 300), black(400, 300);
        grey.paint(moved(0x80909090, within));
        black.paint(moved(0x80000000, within));
        int differing = 0;
        for (int y = 0; y < 300; ++y) {
            for (int x = 0; x < 400; ++x)
                differing += grey.at(x, y) != black.at(x, y);
        }
        expect(!differing && black.at(203, 161) != black.at(5, 5), "a grey shadow is a black one", differing, 0);
        auto stages = [&](bool dark) {
            SkPictureRecorder recorder;
            moved(0x80909090, within)(*recorder.beginRecording(400, 300), box(0, 0, 400, 300));
            if (dark)
                mlxDarkenRecording(recorder, grey.where, grey.palette);
            Filters filters;
            recorder.finishRecordingAsPicture()->playback(&filters);
            return filters.count;
        };
        int before = stages(false), after = stages(true);
        expect(before >= 3 && after == before, "through no filter more", after, before);
    }
}

// White on white, told from it by its shadow alone (a menu, a dialog): what
// floats is lighter than the page in the dark, and stays so when a piece is
// painted again.
static void floating()
{
    auto painter = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 600, 400), white);
        SkPaint paint;
        paint.setAntiAlias(true);
        paint.setImageFilter(SkImageFilters::DropShadowOnly(0, 6, 9, 9, 0x59000000, nullptr));
        canvas.drawRect(box(40, 60, 200, 160), paint);
        fill(canvas, piece, box(40, 60, 200, 160), white);
        text(canvas, 60, 100, 15, 0xFF282D37, 6);
        // (The same without one: one with the page.)
        fill(canvas, piece, box(320, 60, 200, 160), white);
    };
    Page page(600, 400);
    page.paint(painter);
    SkColor menu = page.at(60, 80), ground = page.at(5, 5);
    expect(tone(menu).l > tone(ground).l + 0.03f && tone(menu).l < 0.36f, "a menu on the page is above it", tone(menu).l, tone(ground).l + 0.03);
    expect(contrast(ink(page, 60, 100, 15), menu) >= 7, "what stands in it", contrast(ink(page, 60, 100, 15), menu), 7);
    expect(page.at(420, 140) == ground, "a white box without a shadow is the page");
    page.paint(painter, box(100, 150, 300, 200));
    expect(page.at(160, 190) == menu && page.at(300, 190) == ground, "a menu painted again in part");

    // One that begins on a photo.
    auto photograph = picture(0xFF6A4E4D);
    Page other(600, 400);
    other.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 600, 400), white);
        canvas.drawImageRect(photograph, box(0, 0, 600, 160), SkSamplingOptions());
        SkPaint paint;
        paint.setAntiAlias(true);
        paint.setImageFilter(SkImageFilters::DropShadowOnly(0, 2, 5, 5, 0x40000000, nullptr));
        canvas.drawRect(box(40, 20, 200, 240), paint);
        fill(canvas, piece, box(40, 20, 200, 240), white);
    });
    expect(tone(other.at(100, 220)).l > tone(other.at(300, 300)).l + 0.03f, "a menu over a photo and the page is above both", tone(other.at(100, 220)).l, tone(other.at(300, 300)).l + 0.03);

    // One with a grey shadow, from a dark band (which stays) to the page: no
    // glow on either. And a box right over a sign lies on the page.
    Page third(600, 400);
    third.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 600, 400), white);
        fill(canvas, piece, box(0, 0, 600, 180), 0xFF1D0C36);
        SkPaint paint;
        paint.setAntiAlias(true);
        paint.setImageFilter(SkImageFilters::DropShadowOnly(0, 0, 9, 9, 0xFF888888, nullptr));
        canvas.drawRect(box(300, 60, 200, 240), paint);
        fill(canvas, piece, box(300, 60, 200, 240), white);
        rounded(canvas, box(60, 260, 16, 16), 0xFF333333, 2);
        fill(canvas, piece, box(53, 253, 30, 30), white);
        rounded(canvas, box(60, 260, 16, 16), 0xFF333333, 2);
    });
    expect(tone(third.at(296, 120)).l <= tone(third.at(5, 5)).l + 0.01f, "a grey shadow does not glow on a dark band", tone(third.at(296, 120)).l, tone(third.at(5, 5)).l);
    expect(tone(third.at(296, 250)).l <= tone(third.at(5, 390)).l + 0.01f, "nor on the page", tone(third.at(296, 250)).l, tone(third.at(5, 390)).l);
    expect(tone(third.at(56, 256)).l < 0.4f && contrast(third.at(68, 268), third.at(56, 256)) >= 3, "a box over a sign", tone(third.at(56, 256)).l, 0.4);
}

// The rim of a white card on a photo; a white button on a band that became
// deeper; a line painted as a gradient.
static void rims()
{
    auto photograph = picture(0xFF6A4E4D);
    Page page(800, 600);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        canvas.drawImageRect(photograph, box(0, 0, 800, 200), SkSamplingOptions());
        rounded(canvas, box(460, 40, 300, 134), 0xFFD7DCE1);
        rounded(canvas, box(461, 41, 298, 132), white);
        text(canvas, 480, 80, 15, 0xFF282D37, 8);
        SkPaint paint;
        SkColor4f grey = SkColor4f::FromColor(0xFFD1D6DB), none = grey;
        none.fA = 0;
        paint.setShader(fade({ 400, 220 }, { 400, 380 }, { none, grey, none }));
        canvas.drawRect(box(400, 220, 1, 160), paint);
        fill(canvas, piece, box(0, 400, 800, 200), 0xFFFF7A1A);
        rounded(canvas, box(30, 440, 150, 40), white, 20);
        text(canvas, 63, 465, 14, black, 6);
        // (A disc nobody saw; the strip that a search field lies in.)
        rounded(canvas, box(300, 440, 44, 44), 0xFFFF7A1A, 22);
        fill(canvas, piece, box(0, 540, 800, 42), white);
        rounded(canvas, box(8, 544, 784, 34), white, 17);
    });
    expect(tone(page.at(700, 100)).l < 0.35f, "a card on a photo is dark", tone(page.at(700, 100)).l, 0.35);
    float rim = contrast(page.at(460, 100), page.at(700, 100));
    expect(rim > 1.05f && rim < 2, "its rim is a fine one", rim, 2);
    float line = contrast(page.at(400, 300), page.at(300, 300));
    expect(line > 1.05f && line < 2, "a line that is a gradient stays a line", line, 2);
    expect(tone(page.at(400, 500)).l < 0.55f, "a glaring band is deeper", tone(page.at(400, 500)).l, 0.55);
    expect(page.at(50, 450) == white && ink(page, 63, 465, 14) == black, "a white button on it stays");
    expect(page.at(322, 462) == page.at(400, 500), "what is of its colour is still not seen");
    expect(tone(page.at(2, 541)).l < 0.4f && tone(page.at(400, 560)).l < 0.4f, "a white strip across it is dark", tone(page.at(2, 541)).l, 0.4);
}

// A slider's dots: the filled one has a border of its own colour, and is
// seen no less than the empty one beside it.
static void dots()
{
    Page page(200, 100);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 200, 100), white);
        for (int i : { 0, 1 }) {
            float left = 40 + 40 * i;
            rounded(canvas, box(left, 40, 16, 16), i ? 0xFFF0F3F7 : 0xFF192F50, 8);
            SkPaint paint;
            paint.setAntiAlias(true);
            paint.setStyle(SkPaint::kStroke_Style);
            paint.setStrokeWidth(2);
            paint.setColor(0xFF192F50);
            canvas.drawCircle(left + 8, 48, 8, paint);
        }
    });
    float full = contrast(page.at(48, 48), page.at(5, 5)), border = contrast(page.at(48, 41), page.at(5, 5));
    expect(full >= 3 && border >= 3, "a dot with a border of its own colour is seen", std::min(full, border), 3);
}

// A coloured shape behind a header, faded out to the page's white at its
// side; a white strip that begins on it and goes on across the page.
static void shape()
{
    const SkColor tint = 0xFFC6D2F6;
    Page page(1200, 400);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 1200, 400), white);
        rounded(canvas, box(-40, -40, 740, 260), tint, 40);
        SkPaint paint;
        paint.setShader(fade({ 0, 0 }, { 300, 0 }, { SkColor4f::FromColor(white), SkColor4f { 1, 1, 1, 0 } }));
        canvas.drawRect(box(0, 0, 400, 180), paint);
        fill(canvas, piece, box(0, 190, 1200, 60), white);
        text(canvas, 100, 225, 14, black);
    });
    SkColor ground = page.at(1100, 380);
    expect(tone(page.at(600, 100)).l < 0.45f && page.at(600, 100) != ground, "a tint behind a header", tone(page.at(600, 100)).l, 0.45);
    float apart = tone(page.at(1, 100)).distance(tone(ground));
    expect(apart < 0.01f, "it is faded out to the page", apart, 0.01);
    expect(page.at(20, 240) == ground, "a white strip across its end is the page's");
}

// A control painted light on a page that is dark by itself, its words made
// for the dark: dark too. A white button with dark words stays.
static void controls()
{
    Page page(600, 200);
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 600, 200), 0xFF202224);
        rounded(canvas, box(50, 40, 206, 28), 0xFFE2E4EA);
        text(canvas, 56, 60, 14, 0xFFF0F1F2, 8);
        rounded(canvas, box(300, 40, 206, 28), 0xFFF4F4F4);
        text(canvas, 370, 60, 14, 0xFF202224, 6);
    });
    float words = contrast(ink(page, 56, 60, 14), page.at(240, 54));
    expect(tone(page.at(240, 54)).l < 0.4f && words >= 7, "a light control's pale words on a dark page", words, 7);
    expect(page.at(310, 54) == 0xFFF4F4F4, "a white button on a dark page stays");
}

// A header's picture with nothing on its left: what is written there lies on
// the page, what is written on the right on the picture.
static void partly()
{
    static const MlxDarkPictures halves { [](const SkImage&, const SkRect&, const MlxDarkImagePlace&) {
        MlxDarkImageVerdict verdict;
        verdict.authorColor = verdict.color = { 1, 0.9f, 0.5f, 0.45f };
        verdict.spread = 0.2f;
        verdict.cells = std::make_shared<const MlxDarkCells>();
        return verdict;
    }, pattern, nullptr };
    SkBitmap pixels;
    pixels.allocPixels(SkImageInfo::MakeN32Premul(100, 20));
    pixels.eraseColor(SK_ColorTRANSPARENT);
    pixels.erase(0xFFFFE680, SkIRect::MakeXYWH(50, 0, 50, 20));
    pixels.setImmutable();
    auto header = pixels.asImage();
    Page page(600, 200);
    page.where.pictures = &halves;
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 600, 200), white);
        canvas.drawImageRect(header, box(0, 0, 600, 120), SkSamplingOptions());
        text(canvas, 40, 60, 16, black, 8);
        text(canvas, 420, 60, 16, black, 8);
    });
    expect(contrast(ink(page, 40, 60, 16), page.at(20, 20)) >= 7, "written beside a header's picture", contrast(ink(page, 40, 60, 16), page.at(20, 20)), 7);
    expect(ink(page, 420, 60, 16) == black, "written on it");
}

// A page of all kinds, for the pieces and the times.
struct Item {
    int kind;
    SkRect rect;
    SkColor color;
    float size;
};

static std::vector<Item> manyItems(unsigned seed, int width, int height, int count)
{
    std::mt19937 random(seed);
    auto pick = [&](int from, int to) { return from + static_cast<int>(random() % (to - from + 1)); };
    const SkColor papers[] = { white, 0xFFF5F5F5, 0xFFFAFAFA, 0xFFEEF2F7, 0xFFFFF3CD, 0xFF222831, 0xFFE8F5E9 };
    const SkColor inks[] = { black, 0xFF333333, 0xFF666666, 0xFF0645AD, 0xFFB00020, 0xFF00695C };
    const SkColor accents[] = { 0xFF1A73E8, 0xFFFF6A00, 0xFF2E7D32, 0xFFF8D7DA, 0xFFD1ECF1, 0xFFEEEEEE };
    std::vector<Item> items;
    items.push_back({ 0, SkRect::MakeWH(width, height), 0xFFFAFAFA, 0 });
    for (int i = 0; i < count; ++i) {
        int kind = pick(0, 9);
        float x = pick(0, width - 40), y = pick(0, height - 40);
        if (kind == 0)
            items.push_back({ 0, box(x, y, pick(200, 700), pick(100, 500)), papers[pick(0, 6)], 0 });
        else if (kind <= 2)
            items.push_back({ 1, box(x, y, pick(20, 200), pick(16, 60)), accents[pick(0, 5)], 0 });
        else if (kind == 3)
            items.push_back({ 0, box(x, y, pick(50, 600), 1), 0xFFDDDDDD, 0 });
        else
            items.push_back({ 2, box(x, y, 100, 20), inks[pick(0, 5)], static_cast<float>(pick(11, 30)) });
    }
    return items;
}

static Page::Painter painterOf(const std::vector<Item>& items)
{
    return [&items](SkCanvas& canvas, const SkRect& piece) {
        for (auto& item : items) {
            SkRect reach = item.rect;
            reach.outset(0, 0);
            if (item.kind == 2)
                reach = box(item.rect.fLeft, item.rect.fTop, 10 * item.size, item.size * 1.3f);
            if (!SkRect::Intersects(reach, piece))
                continue;
            if (item.kind == 0)
                fill(canvas, piece, item.rect, item.color);
            else if (item.kind == 1)
                rounded(canvas, item.rect, item.color);
            else
                text(canvas, item.rect.fLeft, item.rect.fTop + item.size, item.size, item.color);
        }
    };
}

static void pieces()
{
    // Painted again in pieces, a page looks as it did in one.
    std::mt19937 random(7);
    long wrong = 0, looked = 0;
    int bad = 0;
    for (unsigned seed = 1; seed <= 6; ++seed) {
        auto items = manyItems(seed, 1200, 900, 60);
        auto painter = painterOf(items);
        Page whole(1200, 900), page(1200, 900);
        whole.paint(painter);
        page.paint(painter);
        for (int i = 0; i < 40; ++i) {
            float x = random() % 1100, y = random() % 850;
            auto rect = box(x, y, 20 + random() % 500, 16 + random() % 300);
            rect.intersect(SkRect::MakeWH(1200, 900));
            page.paint(painter, rect);
            bool piece = true;
            for (int row = rect.fTop; row < rect.fBottom; ++row) {
                for (int column = rect.fLeft; column < rect.fRight; ++column) {
                    ++looked;
                    auto apart = tone(whole.pixels.getColor(column, row)).distance(tone(page.pixels.getColor(column, row)));
                    if (apart > 0.02f) {
                        ++wrong;
                        piece = false;
                    }
                }
            }
            bad += !piece;
        }
    }
    expect(wrong * 1000 < looked, "a page painted again in pieces looks the same (wrong of 1000 pixels)", 1000. * wrong / looked, 1);
    printf("     pieces: %d of 240 with a pixel that differs, %.3f %% of the pixels\n", bad, 100. * wrong / looked);
}

static void layersApart()
{
    // A layer without a ground of its own: what lies in the one beneath.
    auto painter = [](SkCanvas& canvas, const SkRect&) {
        text(canvas, 20, 40, 16, black);
        text(canvas, 420, 40, 16, white);
    };
    Page page(800, 60);
    page.where.beneath = [](SkPoint point, MlxDarkPlace& place) {
        place.author = SkColor4f::FromColor(point.fX < 400 ? white : 0xFF102030);
        place.shown = SkColor4f::FromColor(point.fX < 400 ? 0xFF1E2028 : 0xFF102030);
        return true;
    };
    page.paint(painter);
    expect(contrast(ink(page, 20, 40, 16), 0xFF1E2028) >= 10, "text over a layer that turned", contrast(ink(page, 20, 40, 16), 0xFF1E2028), 10);
    expect(ink(page, 420, 40, 16) == white, "text over a layer that stayed");
    expect(page.ground.foreign().size() == 2, "the places are remembered", page.ground.foreign().size(), 2);

    // A header that stays while the page moves beneath it: one shade,
    // whichever section it is painted again over.
    Page header(800, 60);
    SkColor beneath = white, turned = 0xFF1E2028;
    header.where.beneath = [&](SkPoint, MlxDarkPlace& place) {
        place = { SkColor4f::FromColor(beneath), SkColor4f::FromColor(turned) };
        return true;
    };
    auto band = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 60), white);
        text(canvas, 20, 40, 16, black);
    };
    header.paint(band);
    SkColor shade = header.at(400, 5);
    beneath = 0xFFC5D0D3;
    turned = 0xFF05171E;
    header.paint(band);
    expect(shade != white && header.at(400, 5) == shade, "a header keeps its shade while the page moves");
}

// What a whole layer is laid by, and seen through: a filter or a blend mode
// that the compositor does, on a ground that turned.
static bool turnedBeneath(SkPoint, MlxDarkPlace& place)
{
    place.author = SkColor4f::FromColor(white);
    place.shown = SkColor4f::FromColor(0xFF1E2028);
    return true;
}
static SkColor inverted(SkColor color) { return color ^ 0x00FFFFFF; }

static void wholeLayers()
{
    auto words = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 300, 60), 0xFF000000);
        text(canvas, 20, 40, 16, white);
    };
    {
        // filter: invert(1) on white words on black: black on white is
        // seen, so light on dark is wanted, through the filter.
        Page page(800, 60);
        page.where.beneath = turnedBeneath;
        page.where.seen = MlxDarkRecording::Seen::Inverted;
        auto outcome = page.paint(words);
        auto paper = inverted(page.at(280, 10)), letters = inverted(ink(page, 20, 40, 16));
        expect(tone(paper).l < 0.4f, "an inverted layer's paper is dark as seen", tone(paper).l, 0.4);
        expect(contrast(paper, letters) >= 7, "an inverted layer's words can be read", contrast(paper, letters), 7);
        expect(!outcome.invert, "its filter stays");
    }
    {
        // With a photo in it, it is the caller who inverts.
        Page page(800, 60);
        page.where.beneath = turnedBeneath;
        page.where.seen = MlxDarkRecording::Seen::Inverted;
        auto outcome = page.paint([](SkCanvas& canvas, const SkRect&) { canvas.drawImage(picture(0xFF806040), 20, 10); });
        expect(page.at(40, 30) == 0xFF806040, "an inverted photo stays as recorded");
        expect(outcome.invert && outcome.pictures, "and is inverted once more by the caller");
    }
    for (bool turns : { true, false }) {
        // filter: brightness(0): a black shape of a logo.
        Page page(800, 60);
        if (turns)
            page.where.beneath = turnedBeneath;
        else {
            page.where.beneath = [](SkPoint, MlxDarkPlace& place) {
                place.author = place.shown = SkColor4f::FromColor(0xFF9AB0C0);
                return true;
            };
        }
        page.where.seen = MlxDarkRecording::Seen::Black;
        auto outcome = page.paint([](SkCanvas& canvas, const SkRect&) { rounded(canvas, box(20, 10, 60, 30), 0xFF3070D0); });
        expect(page.at(40, 30) == 0xFF3070D0, "what a filter makes black stays as recorded");
        expect(outcome.invert == turns, "and is inverted where its ground turned");
    }
    {
        // mix-blend-mode: multiply: the picture stays, the caller lays it
        // over; difference: nothing changes.
        Page page(800, 60);
        page.where.beneath = turnedBeneath;
        page.where.laid = MlxDarkRecording::Laid::Darkening;
        auto outcome = page.paint([](SkCanvas& canvas, const SkRect&) { text(canvas, 20, 40, 16, black); });
        expect(outcome.groundTurned && !outcome.pictures, "a multiplied layer's ground turned, and there is no picture in it");
        expect(tone(ink(page, 20, 40, 16)).l > 0.7f, "its words are light", tone(ink(page, 20, 40, 16)).l, 0.7);
        Page other(800, 60);
        other.where.beneath = turnedBeneath;
        other.where.laid = MlxDarkRecording::Laid::Kept;
        other.paint([](SkCanvas& canvas, const SkRect&) { text(canvas, 20, 40, 16, white); });
        expect(ink(other, 20, 40, 16) == white, "a difference layer keeps its white");
    }
}

// WebCore paints a box's shadow far beside it, the filter moves it there. In a
// layer of its own the shadow lies on what is beneath the layer at its place.
static void shadowFarBeside()
{
    bool isWithin = true;
    Page page(60, 90);
    page.where.beneath = [&](SkPoint point, MlxDarkPlace& place) {
        isWithin &= point.fX >= 1 && point.fY >= 1 && point.fX <= 59 && point.fY <= 89;
        place.author = place.shown = SkColor4f::FromColor(0xFF080808);
        return true;
    };
    page.paint([](SkCanvas& canvas, const SkRect& piece) {
        canvas.save();
        canvas.clipRect(box(0, 4, 56, 82));
        canvas.clipRect(box(0, 10, 50, 70), SkClipOp::kDifference);
        SkPaint paint;
        paint.setImageFilter(SkImageFilters::DropShadowOnly(4000, 0, 1, 1, 0xFFA0A0A0, nullptr));
        canvas.drawRect(box(-4000, 10, 50, 70), paint);
        canvas.restore();
        fill(canvas, piece, box(0, 10, 50, 70), black);
    });
    expect(isWithin, "a layer's shadow is looked for beneath the layer");
    expect((page.at(25, 9) & 0xFF) >= 0x40, "a light rim on a dark page stays light", page.at(25, 9) & 0xFF, 0x40);
}

// color-scheme: only light on a part of the page.
static void keptParts()
{
    auto painter = [](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 800, 600), white);
        text(canvas, 20, 40, 16, black);
        fill(canvas, piece, box(100, 100, 400, 200), 0xFFFFF8E0);
        text(canvas, 120, 140, 16, 0xFF402000);
        canvas.drawImage(picture(0xFFFFFFFF), 200, 200);
    };
    Page page(800, 600), author(800, 600);
    page.where.kept = { box(100, 100, 400, 200) };
    author.paintAsItIs(painter);
    page.paint(painter);
    expect(tone(page.at(50, 80)).l < 0.4f, "the page round a part kept light is dark");
    bool all = true;
    for (int y = 100; y < 300; ++y)
        all &= !memcmp(page.pixels.getAddr32(100, y), author.pixels.getAddr32(100, y), 400 * 4);
    expect(all, "a part that wants only light is as the author made it, to the bit");
}

// The notes round a picture made of shapes.
static std::shared_ptr<const MlxDarkImageVerdict> logo(uint64_t id, const MlxDarkImagePlace& place)
{
    if (id != 7)
        return nullptr;
    auto verdict = std::make_shared<MlxDarkImageVerdict>();
    verdict->kind = mlxDarkTone(place.authorGround).distance(mlxDarkTone(place.ground)) < 0.2f ? MlxDarkImageVerdict::Kind::Leave : MlxDarkImageVerdict::Kind::Lift;
    return verdict;
}

static void drawings()
{
    static const MlxDarkPictures some { photo, pattern, logo };
    auto shape = [](SkCanvas& canvas, uint64_t id) {
        mlxDarkNoteBegin(canvas, box(20, 20, 60, 60), MlxDarkNote::VectorImage, id);
        SkPaint paint;
        paint.setColor(0xFF203040);
        canvas.drawRect(box(20, 20, 60, 60), paint);
        paint.setColor(0xFFF8F8F8);
        canvas.drawRect(box(30, 30, 20, 20), paint);
        mlxDarkNoteEnd(canvas);
        text(canvas, 100, 60, 16, black);
    };
    for (SkColor ground : { white, SkColor(0xFF203050) }) {
        Page page(300, 100);
        page.where.pictures = &some;
        page.paint([&](SkCanvas& canvas, const SkRect& piece) {
            fill(canvas, piece, box(0, 0, 300, 100), ground);
            shape(canvas, 7);
        });
        bool turned = ground == white;
        // (The stub's changed(): the opposite colour.)
        expect((page.at(25, 25) == 0xFF203040) == !turned, "a logo of shapes follows its verdict on a ground that turned, only there");
        expect((page.at(35, 35) == 0xFFF8F8F8) == !turned, "all of its shapes do");
    }
    Page page(300, 100);
    page.where.pictures = &some;
    page.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 300, 100), white);
        shape(canvas, 8);
    });
    expect(contrast(ink(page, 100, 60, 16), page.at(250, 50)) >= 7, "the words after a drawing are the page's again");

    // A drawing's gradient: each of its colours by the verdict.
    Page other(300, 100);
    other.where.pictures = &some;
    other.paint([&](SkCanvas& canvas, const SkRect& piece) {
        fill(canvas, piece, box(0, 0, 300, 100), white);
        mlxDarkNoteBegin(canvas, box(20, 20, 200, 60), MlxDarkNote::VectorImage, 7);
        SkPaint paint;
        paint.setShader(fade({ 20, 0 }, { 220, 0 }, { SkColor4f::FromColor(0xFFC00A0F), SkColor4f::FromColor(0xFF203040) }));
        canvas.drawRect(box(20, 20, 200, 60), paint);
        mlxDarkNoteEnd(canvas);
    });
    expect(contrast(other.at(21, 50), 0xFF3FF5F0) < 1.05f && contrast(other.at(218, 50), 0xFFDFCFBF) < 1.05f, "a drawing's gradient follows its verdict, colour by colour", contrast(other.at(21, 50), 0xFF3FF5F0), 1);
}

static void times()
{
    printf("  draws  record us  pass us  play us  pass/play\n");
    for (int count : { 100, 1000, 10000 }) {
        auto items = manyItems(3, 1280, count * 4 + 800, count);
        auto painter = painterOf(items);
        double record = 1e9, pass = 1e9, play = 1e9;
        MlxDarkOutcome outcome;
        for (int turn = 0; turn < 15; ++turn) {
            using clock = std::chrono::steady_clock;
            auto since = [](clock::time_point from) { return std::chrono::duration<double, std::micro>(clock::now() - from).count(); };
            int width = 1280, height = count * 4 + 800;
            MlxDarkGround ground;
            static MlxDarkPalette palette;
            MlxDarkRecording where;
            where.rect = where.layer = SkRect::MakeWH(width, height);
            where.ground = &ground;
            where.pictures = &pictures;
            SkPictureRecorder recorder;
            auto start = clock::now();
            auto& canvas = *recorder.beginRecording(width, height);
            painter(canvas, where.rect);
            record = std::min(record, since(start));
            start = clock::now();
            outcome = mlxDarkenRecording(recorder, where, palette);
            pass = std::min(pass, since(start));
            auto picture = recorder.finishRecordingAsPicture();
            if (turn >= (count > 1000 ? 1 : 3))
                continue;
            SkBitmap tile;
            tile.allocPixels(SkImageInfo::MakeN32Premul(width, 800));
            start = clock::now();
            for (int y = 0; y < height; y += 800) {
                SkCanvas target(tile);
                target.translate(0, -y);
                target.drawPicture(picture);
            }
            play = std::min(play, since(start));
        }
        printf("%7u %10.0f %8.0f %8.0f %8.2f %%\n", outcome.draws, record, pass, play, 100 * pass / play);
    }
}

int main(int count, char** arguments)
{
    if (count > 1 && !strcmp(arguments[1], "--times")) {
        times();
        return 0;
    }
    lightPage(1);
    lightPage(2);
    darkPage();
    photos();
    choices();
    stacks();
    veils();
    films();
    placeholders();
    layeredLogos();
    content();
    fields();
    boxes();
    fades();
    groups();
    transitions();
    hovered();
    shadows();
    floating();
    rims();
    partly();
    controls();
    dots();
    shape();
    pieces();
    layersApart();
    wholeLayers();
    shadowFarBeside();
    keptParts();
    drawings();
    printf("%d checks, %d failed\n", checked, failures);
    return failures ? 1 : 0;
}

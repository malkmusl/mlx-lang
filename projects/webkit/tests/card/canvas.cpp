// The card canvas (port/embed/MlxCardCanvas.cpp) without a page: frames as
// MlxLayerTreeHost has them painted (two frames' pixels in turn, only the
// damage of a frame painted, what the target lacks of the last one copied),
// with the calls that SkiaCompositingLayer makes, by the canvas and by Skia
// alone, and held against each other whole after each frame.
//
//     canvas [CASE] [NUMBER]
//
// The cases one by one: what each is for stands before it. NUMBER is how
// many frames `chance` (300) and `seams` (240) paint; `lost` is for
// MLX_VULKAN_CARD_LOSE=N, frames that a card's loss must not show in.
// tools/check_webkit_mlx_canvas.sh builds it (it needs Skia and WTF, not
// WebCore) and runs it over the machine's Vulkan driver and over ours.
#include "config.h"
#include "port/embed/MlxCardCanvas.h"

#include <skia/core/SkBitmap.h>
#include <skia/core/SkCanvas.h>
#include <skia/core/SkColorFilter.h>
#include <skia/core/SkImage.h>
#include <skia/core/SkPathBuilder.h>
#include <skia/core/SkPicture.h>
#include <skia/core/SkPixmap.h>
#include <skia/core/SkRRect.h>
#include <skia/core/SkShader.h>
#include <skia/core/SkSurface.h>
#include <stdio.h>
#include <stdlib.h>
#include <wtf/MainThread.h>

using namespace WebCore;

static int s_wrong;

static void expect(bool holds, const char* what)
{
    if (holds)
        return;
    printf("not as expected: %s\n", what);
    ++s_wrong;
}

static uint64_t s_seed = 0x9E3779B97F4A7C15;

static unsigned chance(unsigned below)
{
    s_seed ^= s_seed << 13;
    s_seed ^= s_seed >> 7;
    s_seed ^= s_seed << 17;
    return static_cast<unsigned>(s_seed >> 33) % below;
}

static float between(float from, float to) { return from + (to - from) * (chance(1 << 16) / 65536.0f); }

// A host: what MlxLayerTreeHost keeps of its frames.
class Host {
public:
    // A frame of SIZE that paints DAMAGE of it (null: all) with DRAW. The
    // most that a channel is from Skia's own.
    int paint(const IntSize& size, const SkRegion* damage, const Function<void(SkCanvas&)>& draw, const char* what, int allowed = 0, size_t strays = 0, const bool* turned = nullptr)
    {
        if (size != m_size) {
            m_size = size;
            m_frame = { };
            m_target = MlxFramePixels(count());
            m_stale.setRect(all());
            m_right = SkSurfaces::Raster(SkImageInfo::MakeN32Premul(size.width(), size.height()));
            m_excused.fill(false, count());
            m_valid = false;
        }
        const SkRegion* region = m_valid ? damage : nullptr;
        if (region) {
            for (SkRegion::Iterator each(*region); !each.done(); each.next()) {
                for (int y = each.rect().fTop; y < each.rect().fBottom; ++y)
                    memset(m_excused.mutableSpan().data() + static_cast<size_t>(y) * size.width() + each.rect().fLeft, 0, each.rect().width());
            }
        } else
            m_excused.fill(false, count());
        auto play = [&](SkCanvas& canvas) {
            if (region) {
                SkPaint white;
                white.setColor(SK_ColorWHITE);
                white.setBlendMode(SkBlendMode::kSrc);
                canvas.drawRegion(*region, white);
            } else
                canvas.clear(SK_ColorWHITE);
            SkAutoCanvasRestore restore(&canvas, true);
            if (region)
                canvas.clipRegion(*region);
            draw(canvas);
        };
        play(*m_right->getCanvas());
        Function<void(const SkRegion*)> willPaint = [&](const SkRegion* painted) {
            SkRegion whole(all());
            if (painted) {
                m_stale.op(*painted, SkRegion::kDifference_Op);
                for (SkRegion::Iterator each(m_stale); !each.done(); each.next()) {
                    for (int y = each.rect().fTop; y < each.rect().fBottom; ++y) {
                        size_t at = static_cast<size_t>(y) * m_size.width() + each.rect().fLeft;
                        memcpy(m_target.mutableSpan().data() + at, m_frame.span().data() + at, each.rect().width() * 4);
                    }
                }
                whole.op(*painted, SkRegion::kIntersect_Op);
            }
            m_stale = whole;
        };
        auto surface = SkSurfaces::WrapPixels(SkImageInfo::MakeN32Premul(size.width(), size.height()), m_target.mutableSpan().data(), size.width() * 4);
        if (m_card->ready()) {
            play(m_card->begin(size));
            m_card->finish(m_target.mutableSpan().data(), true, region ? m_frame.span().data() : nullptr, willPaint, [&](const SkPicture& picture) {
                willPaint(region);
                picture.playback(surface->getCanvas());
            });
        } else {
            willPaint(region);
            play(*surface->getCanvas());
        }
        m_valid = true;
        // (Held against the processor's, a frame shows that one's picture,
        // and the card's own stray pixels with a later frame.)
        m_turned = (region && m_turned) || (turned && *turned);
        int most = compare(what, allowed, m_turned ? 260 : strays);
        std::swap(m_frame, m_target);
        if (!m_target.span().data()) {
            m_target = MlxFramePixels(count());
            m_stale.setRect(all());
        }
        return most;
    }

    bool composed() const { return m_card->composed(); }
    bool ready() { return m_card->ready(); }

    // Of the last frame, the pixels that are not COLOR though Skia's are,
    // and all around them for two pixels.
    size_t gaps(uint32_t color) const
    {
        SkPixmap right;
        m_right->peekPixels(&right);
        size_t found = 0;
        for (int y = 2; y < m_size.height() - 2; ++y) {
            for (int x = 2; x < m_size.width() - 2; ++x) {
                if (m_frame.span()[static_cast<size_t>(y) * m_size.width() + x] == color)
                    continue;
                bool inside = true;
                for (int k = 0; k < 25 && inside; ++k)
                    inside = *right.addr32(x - 2 + k % 5, y - 2 + k / 5) == color;
                found += inside;
            }
        }
        return found;
    }

private:
    size_t count() const { return static_cast<size_t>(m_size.width()) * m_size.height(); }
    SkIRect all() const { return SkIRect::MakeWH(m_size.width(), m_size.height()); }

    int compare(const char* what, int allowed, size_t strays)
    {
        SkPixmap right;
        m_right->peekPixels(&right);
        int most = 0;
        size_t beyond = 0;
        SkIPoint worst { 0, 0 };
        for (int y = 0; y < m_size.height(); ++y) {
            const uint32_t* a = m_target.span().data() + static_cast<size_t>(y) * m_size.width();
            const uint32_t* b = right.addr32(0, y);
            if (!memcmp(a, b, m_size.width() * 4))
                continue;
            for (int x = 0; x < m_size.width(); ++x) {
                auto& excused = m_excused[static_cast<size_t>(y) * m_size.width() + x];
                if (a[x] == b[x] || excused)
                    continue;
                int here = 0;
                for (unsigned shift = 0; shift < 32; shift += 8)
                    here = std::max(here, std::abs(static_cast<int>(a[x] >> shift & 255) - static_cast<int>(b[x] >> shift & 255)));
                beyond += here > allowed;
                excused = here > allowed;
                if (here > most) {
                    most = here;
                    worst = { x, y };
                }
            }
        }
        if (beyond > strays) {
            printf("not as expected: %s: %zu pixels are not Skia's, by %d at %d,%d (%08x for %08x)%s\n", what, beyond, most, worst.fX, worst.fY, m_target.span()[static_cast<size_t>(worst.fY) * m_size.width() + worst.fX], *right.addr32(worst.fX, worst.fY), m_card->composed() ? ", the card's" : ", the processor's");
            ++s_wrong;
        }
        return most;
    }

    IntSize m_size;
    std::unique_ptr<MlxCardCompositor> m_card { MlxCardCompositor::create(false) };
    MlxFramePixels m_frame;
    MlxFramePixels m_target;
    SkRegion m_stale;
    sk_sp<SkSurface> m_right;
    // (Pixels a frame before was off by and allowed to: they stay until
    // they are painted again.)
    Vector<bool> m_excused;
    bool m_turned { false };
    bool m_valid { false };
};

// A picture of WIDTH x HEIGHT: noise in fields, so that a pixel beside the
// right one shows.
static sk_sp<SkImage> picture(int width, int height, bool opaque, SkColorType type = kN32_SkColorType)
{
    SkBitmap bitmap;
    bitmap.allocPixels(SkImageInfo::Make(width, height, type, opaque ? kOpaque_SkAlphaType : kPremul_SkAlphaType));
    for (int y = 0; y < height; y += 1) {
        for (int x = 0; x < width; x += 1) {
            uint32_t field = ((x / 6) * 2654435761u ^ (y / 5) * 40503u) + width * 77;
            unsigned alpha = opaque ? 255 : (field >> 3 & 3) * 85;
            uint32_t color = SkPreMultiplyARGB(alpha, field >> 8 & 255, field >> 16 & 255, field >> 24 & 255);
            *bitmap.getAddr32(x, y) = type == kN32_SkColorType ? color : (color & 0xFF00FF00) | (color >> 16 & 255) | (color & 255) << 16;
        }
    }
    bitmap.setImmutable();
    return bitmap.asImage();
}

static SkRegion regionOf(std::initializer_list<SkIRect> rects)
{
    SkRegion region;
    for (auto& rect : rects)
        region.op(rect, SkRegion::kUnion_Op);
    return region;
}

static void fill(SkCanvas& canvas, const SkRect& rect, SkColor color)
{
    SkPaint paint;
    paint.setColor(color);
    canvas.drawRect(rect, paint);
}

// (What the canvas does not know: the frame goes to the processor.)
static void unknown(SkCanvas& canvas, const SkRect& rect, SkColor color)
{
    SkPaint paint;
    paint.setColor(color);
    paint.setAntiAlias(true);
    canvas.drawOval(rect, paint);
}

// More coverage than a frame's first data buffer holds (2 MiB), so that
// this frame does not go on the card though all of its calls would.
static void coverage(SkCanvas& canvas, const SkIRect& where, SkColor color)
{
    for (int i = 0; i < 400; ++i) {
        SkAutoCanvasRestore restore(&canvas, true);
        canvas.clipRRect(SkRRect::MakeRectXY(SkRect::Make(where).makeInset(i / 64.0f, 1), 20, 20), true);
        fill(canvas, SkRect::MakeXYWH(where.fLeft + i % 40, where.fTop + i / 40, 1, 1), color);
    }
}

// Pixels of the last frame that the card was given for a frame that then
// did not go: the next one that lacks as many asks for them again, and by
// then they are others.
static void stale()
{
    constexpr IntSize size(640, 400);
    auto a = SkIRect::MakeXYWH(40, 40, 200, 160);
    auto b = SkIRect::MakeXYWH(300, 100, 240, 200);
    Host host;
    host.paint(size, nullptr, [](SkCanvas& canvas) { fill(canvas, SkRect::MakeWH(640, 400), 0xFFDDEEFF); }, "a frame, whole");
    expect(host.composed(), "the first frame is the card's");
    SkRegion inA(a), inB(b);
    host.paint(size, &inA, [&](SkCanvas& canvas) { unknown(canvas, SkRect::Make(a), 0xFFCC0000); }, "a part by the processor");
    expect(!host.composed(), "a frame of what the card does not know is the processor's");
    host.paint(size, &inB, [&](SkCanvas& canvas) { coverage(canvas, b, 0xFF00AA00); }, "a part with too much coverage");
    expect(!host.composed(), "a frame larger than the card's data is the processor's");
    host.paint(size, &inA, [&](SkCanvas& canvas) { unknown(canvas, SkRect::Make(a), 0xFF0000CC); }, "the first part again, another");
    host.paint(size, &inB, [&](SkCanvas& canvas) { fill(canvas, SkRect::Make(b), 0xFF888800); }, "the second part, by the card");
    expect(host.composed(), "the next frame is the card's again");
    // Many small places across the first part: the card writes their box.
    SkRegion many;
    for (int i = 0; i < 48; ++i)
        many.op(SkIRect::MakeXYWH(a.fLeft + i % 8 * 24, a.fTop + i / 8 * 25, 5, 5), SkRegion::kUnion_Op);
    host.paint(size, &many, [&](SkCanvas& canvas) { fill(canvas, SkRect::Make(a), 0xFFFFFFFF); }, "small places over the first part");
    expect(host.composed(), "and is the card's");
}

// Pictures the card has no room for, or no numbers: the frames with them
// are the processor's, those after them the card's again.
static void large()
{
    constexpr IntSize size(320, 200);
    Host host;
    auto draws = [](sk_sp<SkImage> image, float x, float y) {
        return Function<void(SkCanvas&)>([image, x, y](SkCanvas& canvas) {
            SkPaint paint;
            canvas.drawImageRect(image, SkRect::Make(image->bounds()), SkRect::MakeXYWH(x, y, image->width(), image->height()), SkSamplingOptions(SkFilterMode::kLinear), &paint, SkCanvas::kFast_SrcRectConstraint);
        });
    };
    auto small = picture(300, 180, true);
    host.paint(size, nullptr, draws(small, 4, 4), "a frame of the card's");
    expect(host.composed(), "a small picture is the card's");
    host.paint(size, nullptr, draws(picture(20000, 24, true), -9000, 10), "a picture 20000 pixels wide", 3);
    expect(host.ready(), "and the canvas goes on after it");
    host.paint(size, nullptr, draws(picture(6000, 4000, true), -900, -1000), "a picture of 96 MB", 3);
    expect(host.ready(), "and the canvas goes on after it");
    host.paint(size, nullptr, draws(small, 7, 9), "the next frame");
    expect(host.composed(), "is the card's");
    // A page's ground 60000 pixels high, on no whole pixel.
    host.paint(size, nullptr, [](SkCanvas& canvas) {
        SkPaint paint;
        paint.setColor(0xFF336699);
        paint.setAntiAlias(true);
        canvas.drawRect(SkRect::MakeXYWH(10.25, -31000.5, 280.5, 60000), paint);
    }, "a ground 60000 pixels high", 1);
    expect(host.composed(), "is the card's");
}

// Two windows and tabs that come and go: each frame right, and what a host
// had on the card gone with it.
static void hosts()
{
    auto image = picture(200, 120, true);
    auto draw = [&](int x) {
        return Function<void(SkCanvas&)>([x, image](SkCanvas& canvas) { canvas.drawImage(image, x, 5); });
    };
    Host first, second;
    for (int i = 0; i < 6; ++i) {
        first.paint(IntSize(500, 300), nullptr, draw(i), "the first window");
        second.paint(IntSize(300, 500), nullptr, draw(40 - i), "the second window");
        expect(first.composed() && second.composed(), "both are the card's");
    }
    size_t before = MlxCardCompositor::held();
    for (int i = 0; i < 12; ++i) {
        Host tab;
        tab.paint(IntSize(1200, 700), nullptr, draw(i), "a tab opened and closed");
        // (Its window small and large again.)
        tab.paint(IntSize(400 + 16 * i, 300), nullptr, draw(i), "made small");
        tab.paint(IntSize(1200, 700), nullptr, draw(i), "made large");
    }
    expect(MlxCardCompositor::held() == before, "a closed tab and a size that was keep nothing on the card");
}

// Tiles that meet, turned and scaled: no pixel between them is left.
static void seams(int frames)
{
    SkBitmap pixels;
    pixels.allocPixels(SkImageInfo::MakeN32(64, 64, kOpaque_SkAlphaType));
    pixels.eraseColor(0xFF305070);
    pixels.setImmutable();
    auto tile = pixels.asImage();
    Host host;
    size_t gaps = 0;
    for (int i = 0; i < frames; ++i) {
        float angle = i < frames / 3 ? i * 1.125f : between(-180, 180);
        float scale = i & 1 ? 1 : between(0.3, 2.2);
        host.paint(IntSize(300, 300), nullptr, [&](SkCanvas& canvas) {
            canvas.translate(150 + i / 7.0f, 150 - i / 11.0f);
            if (i % 5)
                canvas.rotate(angle);
            canvas.scale(scale, scale);
            std::array<SkCanvas::ImageSetEntry, 16> set;
            for (int k = 0; k < 16; ++k)
                set[k] = SkCanvas::ImageSetEntry(tile, SkRect::MakeWH(64, 64), SkRect::MakeXYWH(k % 4 * 64 - 128, k / 4 * 64 - 128, 64, 64), -1, 1, SkCanvas::kNone_QuadAAFlags, false);
            canvas.experimental_DrawEdgeAAImageSet(set.data(), 16, nullptr, nullptr, SkSamplingOptions(SkFilterMode::kLinear), nullptr, SkCanvas::kFast_SrcRectConstraint);
        }, "tiles turned", 1, i % 5 ? 90 : 0);
        gaps += host.gaps(SkPreMultiplyColor(0xFF305070));
    }
    expect(!gaps, "tiles that meet leave no gap");
    expect(host.composed(), "they are the card's");
}

// The frames of one window at chance: every kind of drawing that the
// compositor makes, partial frames, tiles painted again in part.
static void atChance(unsigned frames)
{
    auto opaque = picture(256, 256, true);
    auto clear = picture(180, 90, false);
    auto other = picture(130, 110, true, kRGBA_8888_SkColorType);
    auto pattern = picture(37, 23, false);
    SkBitmap maskPixels;
    maskPixels.allocPixels(SkImageInfo::MakeN32Premul(160, 160));
    for (int y = 0; y < 160; ++y) {
        for (int x = 0; x < 160; ++x)
            *maskPixels.getAddr32(x, y) = static_cast<uint32_t>((x * 255 / 159)) << 24;
    }
    maskPixels.setImmutable();
    auto mask = maskPixels.asImage();
    auto tile = SkSurfaces::Raster(SkImageInfo::MakeN32Premul(256, 256));
    tile->getCanvas()->clear(0xFF99AACC);
    auto tileImage = tile->makeImageSnapshot();
    Host host;
    unsigned composed = 0;
    int most = 0;
    for (unsigned frame = 0; frame < frames && !s_wrong; ++frame) {
        IntSize size = frame / 60 & 1 ? IntSize(420, 700) : IntSize(720, 450);
        // A tile painted again in part.
        if (!chance(3)) {
            int top = chance(200);
            int bottom = top + 1 + chance(256 - top);
            uint32_t before = tileImage->uniqueID();
            tileImage = nullptr;
            SkAutoCanvasRestore restore(tile->getCanvas(), true);
            tile->getCanvas()->clipRect(SkRect::MakeLTRB(0, top, 256, bottom));
            tile->getCanvas()->drawColor(SkColorSetARGB(255, chance(256), chance(256), chance(256)));
            tileImage = tile->makeImageSnapshot();
            mlxCardImageFollows(before, tileImage->uniqueID(), top, bottom);
        }
        SkRegion damage;
        unsigned rects = chance(4) ? 1 + chance(6) : 30 + chance(20);
        for (unsigned i = 0; i < rects; ++i)
            damage.op(SkIRect::MakeXYWH(chance(size.width()), chance(size.height()), 1 + chance(rects > 6 ? 30 : 300), 1 + chance(rects > 6 ? 30 : 200)), SkRegion::kUnion_Op);
        damage.op(SkIRect::MakeWH(size.width(), size.height()), SkRegion::kIntersect_Op);
        uint64_t seed = s_seed;
        bool turned = false;
        bool tells = false;
        unsigned only = ~0u;
        Function<void(SkCanvas&)> draw = [&](SkCanvas& canvas) {
            // (The same for each canvas it is asked of.)
            s_seed = seed;
            unsigned count = 1 + chance(5);
            for (unsigned i = 0; i < count; ++i) {
                SkAutoCanvasRestore restore(&canvas, true);
                if (only != ~0u && i != only)
                    canvas.clipRect(SkRect::MakeEmpty());
                unsigned matrix = chance(6);
                turned |= matrix == 3;
                if (!matrix)
                    canvas.translate(chance(300), chance(200));
                else if (matrix == 1)
                    canvas.translate(between(-50, 300), between(-50, 200));
                else if (matrix == 2) {
                    canvas.translate(between(0, 300), between(0, 200));
                    canvas.scale(between(0.4, 2.5), between(0.4, 2.5));
                } else if (matrix == 3) {
                    canvas.translate(between(100, 400), between(100, 300));
                    canvas.rotate(between(-180, 180));
                }
                unsigned clip = chance(8);
                if (!clip)
                    canvas.clipRRect(SkRRect::MakeRectXY(SkRect::MakeXYWH(between(0, 40), between(0, 40), between(60, 220), between(60, 200)), between(2, 40), between(2, 40)), true);
                else if (clip == 1)
                    canvas.clipRect(SkRect::MakeXYWH(between(0, 40), between(0, 40), between(60, 220), between(60, 200)), true);
                else if (clip == 2)
                    canvas.clipShader(mask->makeShader(SkTileMode::kDecal, SkTileMode::kDecal, SkSamplingOptions(SkFilterMode::kLinear)));
                SkPaint paint;
                paint.setAntiAlias(chance(2));
                if (!chance(3))
                    paint.setAlphaf(between(0, 1));
                if (!chance(6)) {
                    float amount = between(0, 1);
                    float values[20] = { 1 - amount, amount / 2, amount / 2, 0, 0, amount / 2, 1 - amount, amount / 2, 0, 0, amount / 2, amount / 2, 1 - amount, 0, 0, 0, 0, 0, 1, 0 };
                    paint.setColorFilter(SkColorFilters::Matrix(values));
                }
                SkSamplingOptions linear(SkFilterMode::kLinear);
                unsigned kind = chance(6);
                if (tells) {
                    auto m = canvas.getTotalMatrix();
                    printf("  matrix %u [%.5f %.5f %.5f; %.5f %.5f %.5f], clip %u, drawing %u, %s, opacity %.4f%s\n", matrix, m.getScaleX(), m.getSkewX(), m.getTranslateX(), m.getSkewY(), m.getScaleY(), m.getTranslateY(), clip, kind, paint.isAntiAlias() ? "soft" : "hard", paint.getAlphaf(), paint.getColorFilter() ? ", colours" : "");
                }
                switch (kind) {
                case 0:
                    paint.setColor(SkColorSetARGB(chance(2) ? 255 : chance(256), chance(256), chance(256), chance(256)));
                    canvas.drawRect(SkRect::MakeXYWH(chance(30), chance(30), 20 + chance(200), 20 + chance(150)), paint);
                    break;
                case 1:
                    canvas.drawImageRect(tileImage, SkRect::MakeWH(256, 256), SkRect::MakeWH(256, 256), linear, &paint, SkCanvas::kFast_SrcRectConstraint);
                    break;
                case 2:
                    canvas.drawImageRect(clear, SkRect::Make(clear->bounds()), SkRect::MakeXYWH(chance(20), 0, 180, 90), linear, &paint, SkCanvas::kStrict_SrcRectConstraint);
                    break;
                case 3:
                    canvas.drawImageRect(other, SkRect::MakeXYWH(10, 10, 100, 90), SkRect::MakeWH(200, 135), linear, &paint, SkCanvas::kStrict_SrcRectConstraint);
                    break;
                case 4: {
                    // The tiles of a layer, as the compositor's batches.
                    std::array<SkCanvas::ImageSetEntry, 4> set;
                    for (int k = 0; k < 4; ++k)
                        set[k] = SkCanvas::ImageSetEntry(k == 1 ? tileImage : opaque, SkRect::MakeWH(256, 256), SkRect::MakeXYWH(k % 2 * 256, k / 2 * 256, 256, 256), -1, paint.getAlphaf(), SkCanvas::kNone_QuadAAFlags, false);
                    canvas.experimental_DrawEdgeAAImageSet(set.data(), 4, nullptr, nullptr, SkSamplingOptions(chance(2) ? SkFilterMode::kNearest : SkFilterMode::kLinear), nullptr, SkCanvas::kFast_SrcRectConstraint);
                    break;
                }
                case 5: {
                    SkMatrix local = SkMatrix::Translate(chance(20), chance(20));
                    paint.setShader(pattern->makeShader(SkTileMode::kRepeat, SkTileMode::kRepeat, linear, local));
                    canvas.drawRect(SkRect::MakeXYWH(0, 0, 60 + chance(200), 60 + chance(150)), paint);
                    break;
                }
                }
                if (!chance(40))
                    unknown(canvas, SkRect::MakeXYWH(20, 20, 60, 40), 0xFF123456);
            }
        };
        char what[80];
        snprintf(what, sizeof(what), "frame %u at chance", frame);
        // (Drawing over drawing: what each is off by adds up. Of a turned
        // edge some pixels may be on the other side, or a corner covered
        // otherwise: PORT.md.)
        most = std::max(most, host.paint(size, chance(5) ? &damage : nullptr, draw, what, 40, 0, &turned));
        expect(host.ready(), "the canvas goes on");
        composed += host.composed();
        if (s_wrong) {
            // Which drawing it is: each alone, on a frame that was right.
            tells = true;
            draw(*SkSurfaces::Null(size.width(), size.height())->getCanvas());
            tells = false;
            for (only = 0; only < 6; ++only) {
                snprintf(what, sizeof(what), "drawing %u alone, all of it", only);
                host.paint(size, nullptr, draw, what, 24);
                snprintf(what, sizeof(what), "drawing %u alone, that damage", only);
                host.paint(size, &damage, draw, what, 24);
            }
        }
    }
    printf("%u frames at chance, %u of them the card's; the most a channel was off by: %d\n", frames, composed, most);
    expect(composed > frames / 2, "most frames are the card's");
}

int main(int count, char** arguments)
{
    setvbuf(stdout, nullptr, _IONBF, 0);
    setenv("MLX_COMPOSITING", "card", 0);
    WTF::initializeMainThread();
    const char* which = count > 1 ? arguments[1] : "";
    unsigned number = count > 2 ? atoi(arguments[2]) : 300;
    bool lost = !strcmp(which, "lost");
    auto runs = [&](const char* name) { return !*which || !strcmp(which, name); };
    if (lost) {
        // (Only that every frame is right, whoever's it is.)
        Host host;
        auto image = picture(120, 90, true);
        for (int i = 0; i < 8; ++i) {
            SkRegion damage(SkIRect::MakeXYWH(i * 5, 10, 90, 70));
            host.paint(IntSize(160, 120), i % 3 ? &damage : nullptr, [&](SkCanvas& canvas) {
                canvas.clipRRect(SkRRect::MakeRectXY(SkRect::MakeWH(150, 110), 12, 12), i & 1);
                canvas.drawImage(image, i * 5, 7);
            }, "a frame around the loss", 12);
        }
        printf("%s\n", host.ready() ? "the card composes" : "the processor composes");
        printf(s_wrong ? "FAILED\n" : "right\n");
        return s_wrong ? 1 : 0;
    }
    if (runs("stale"))
        stale();
    if (runs("large"))
        large();
    if (runs("hosts"))
        hosts();
    if (runs("seams"))
        seams(count > 2 ? number : 240);
    if (runs("chance"))
        atChance(number);
    printf(s_wrong ? "FAILED\n" : "right\n");
    return s_wrong ? 1 : 0;
}

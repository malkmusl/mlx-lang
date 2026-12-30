// The pictures of a page that is painted dark (MlxDarkImages.h).
#include "config.h"
#include "MlxDarkImages.h"

#include "MlxDarkColors.h"
#include "MlxDarkPixels.h"
#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <list>
#include <mutex>
#include <optional>
#include <unordered_map>
#include <vector>

WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_BEGIN
#include <skia/core/SkBitmap.h>
#include <skia/core/SkCanvas.h>
#include <skia/core/SkImageGenerator.h>
#include <skia/core/SkPicture.h>
#include <skia/core/SkPictureRecorder.h>
#include <skia/core/SkPixmap.h>
#include <skia/utils/SkNWayCanvas.h>
#include "src/shaders/SkImageShader.h"
#include "src/shaders/SkLocalMatrixShader.h"
#include "src/shaders/SkPictureShader.h"
#include "src/shaders/SkShaderBase.h"
WTF_IGNORE_WARNINGS_IN_THIRD_PARTY_CODE_END

namespace WebCore {

using Kind = MlxDarkImageVerdict::Kind;
using Way = MlxDarkRecipe::Way;
using Clock = std::chrono::steady_clock;

// --- Counters ------------------------------------------------------------

static std::atomic<uint64_t> looks;
static std::atomic<uint64_t> lookNanoseconds;
static std::atomic<uint64_t> changes;
static std::atomic<uint64_t> changeNanoseconds;

class Timed {
public:
    Timed(std::atomic<uint64_t>& count, std::atomic<uint64_t>& time)
        : m_time(time)
        , m_start(Clock::now())
    {
        count.fetch_add(1, std::memory_order_relaxed);
    }
    ~Timed() { m_time.fetch_add(static_cast<uint64_t>(std::chrono::nanoseconds(Clock::now() - m_start).count()), std::memory_order_relaxed); }

private:
    std::atomic<uint64_t>& m_time;
    Clock::time_point m_start;
};

// --- Pixels --------------------------------------------------------------

static std::atomic<SkBitmap (*)(const SkImage&)> picturePixels;

void mlxDarkSetPicturePixels(SkBitmap (*pixels)(const SkImage&)) { picturePixels.store(pixels); }

// The pixels of IMAGE, when they are in memory as 8-bit colours, or can be
// at once (a picture of a file's): they are there as long as KEPT and IMAGE
// are.
static bool pixelsOf(const SkImage& image, MlxDarkPixels& result, SkBitmap& kept)
{
    SkPixmap map;
    auto* ofPicture = image.isLazyGenerated() ? picturePixels.load() : nullptr;
    if (ofPicture)
        kept = ofPicture(image);
    if (ofPicture ? !kept.peekPixels(&map) : !image.peekPixels(&map))
        return false;
    if (map.width() < 1 || map.height() < 1 || map.rowBytes() % 4)
        return false;
    if (map.colorType() != kBGRA_8888_SkColorType && map.colorType() != kRGBA_8888_SkColorType)
        return false;
    result = { static_cast<const uint32_t*>(map.addr()), map.width(), map.height(), static_cast<int>(map.rowBytes() / 4), map.colorType() == kRGBA_8888_SkColorType, map.alphaType() != kUnpremul_SkAlphaType, map.isOpaque() };
    return true;
}

static uint32_t wordOf(const SkColor4f& color) { return color.toSkColor() & 0xffffff; }
static SkColor4f colorOf(uint32_t word) { return SkColor4f::FromColor(0xff000000 | word); }

// --- A changed picture ---------------------------------------------------

// Made on the thread that needs it first; the others wait. The original is
// let go then.
class Changed : public SkRefCnt {
public:
    Changed(sk_sp<const SkImage> source, const MlxDarkRecipe& recipe)
        : m_info(SkImageInfo::Make(source->dimensions(), source->colorType(), recipe.sheet && source->isOpaque() ? kOpaque_SkAlphaType : kPremul_SkAlphaType, source->refColorSpace()))
        , m_source(std::move(source))
        , m_recipe(recipe)
    {
    }

    const SkImageInfo& info() const { return m_info; }
    size_t bytes() const { return m_info.computeMinByteSize(); }
    bool isMade() const { return m_made.load(std::memory_order_acquire); }

    // Empty when there is no memory for it.
    const SkBitmap& pixels()
    {
        if (isMade())
            return m_pixels;
        std::lock_guard lock(m_lock);
        if (isMade())
            return m_pixels;
        Timed timed(changes, changeNanoseconds);
        MlxDarkPixels source;
        SkBitmap kept;
        if (pixelsOf(*m_source, source, kept) && m_pixels.tryAllocPixels(m_info)) {
            mlxCookDarkPixels(source, m_recipe, m_pixels.getAddr32(0, 0), static_cast<int>(m_pixels.rowBytes() / 4));
            m_pixels.setImmutable();
        }
        m_source = nullptr;
        m_made.store(true, std::memory_order_release);
        return m_pixels;
    }

private:
    SkImageInfo m_info;
    sk_sp<const SkImage> m_source;
    MlxDarkRecipe m_recipe;
    std::mutex m_lock;
    std::atomic<bool> m_made { false };
    SkBitmap m_pixels;
};

class ChangedGenerator final : public SkImageGenerator {
public:
    explicit ChangedGenerator(sk_sp<Changed> changed)
        : SkImageGenerator(changed->info())
        , m_changed(std::move(changed))
    {
    }

private:
    bool onGetPixels(const SkImageInfo& info, void* pixels, size_t rowBytes, const Options&) override
    {
        SkPixmap map;
        return m_changed->pixels().peekPixels(&map) && map.readPixels(info, pixels, rowBytes);
    }

    sk_sp<Changed> m_changed;
};

// The image to paint: its pixels themselves once they are there.
static sk_sp<SkImage> imageOf(const sk_sp<Changed>& changed)
{
    if (changed->isMade())
        return changed->pixels().isNull() ? nullptr : changed->pixels().asImage();
    return SkImages::DeferredFromGenerator(std::make_unique<ChangedGenerator>(changed));
}

// --- What is remembered --------------------------------------------------

struct MlxDarkImageVerdict::Shapes {
    MlxDarkRecipe recipe;
    MlxDarkInks inks;
    uint32_t ground;
    // The colours asked for already, each with what it became (a picture
    // has few, and many shapes), guarded by the memory's lock.
    mutable std::vector<std::pair<uint32_t, uint32_t>> known { };
};

// A canvas (or an animated picture) is looked at again, ever more seldom
// while it stays what it is.
struct Watch {
    unsigned paints { 0 };
    unsigned nextLook { 0 };
    unsigned lookStep { 1 };
    Clock::time_point lastLook;
    Clock::time_point lastPaint;
    // Paints that came soon after the one before.
    unsigned hurried { 0 };
    // What the last look said other than what holds.
    MlxDarkNature doubt { MlxDarkNature::Unknown };
};

struct Entry {
    uint64_t key;
    MlxDarkLook look;
    MlxDarkInks inks;
    Watch watch;
    struct Made {
        MlxDarkRecipe recipe;
        sk_sp<Changed> changed;
        sk_sp<SkImage> image;
    };
    // The last used at the end.
    std::vector<Made> made;
    Clock::time_point lastMade;
    // Copies that came soon after the one before.
    unsigned hurried { 0 };
    // The last answer: a page is painted again mostly as it was.
    struct Answer {
        SkColor4f authorGround;
        SkColor4f ground;
        bool tiled;
        bool multiplied;
        bool part;
        int made; // in MADE, or -1
        MlxDarkImageVerdict verdict;
    };
    std::optional<Answer> answer;
    // A vector image's verdicts, by the ground it lies on.
    struct Shown {
        uint32_t authorGround;
        uint32_t ground;
        std::shared_ptr<const MlxDarkImageVerdict> verdict;
    };
    std::vector<Shown> shown;
};

// The kinds of keys, in the upper bits.
static constexpr uint64_t bitmapKey = 0;
static constexpr uint64_t canvasKey = 1ull << 62;
static constexpr uint64_t vectorKey = 1ull << 63;

class Memory {
public:
    static constexpr size_t mostEntries = 1024;
    static constexpr uint64_t mostBytes = 64 << 20;
    // Of one picture's copies (two are kept, whatever their size), and how
    // many grounds a vector image is remembered on.
    static constexpr uint64_t mostBytesOfOne = 16 << 20;
    static constexpr size_t mostCopies = 32;
    static constexpr size_t mostShown = 16;

    std::recursive_mutex lock;

    // The entry of KEY as the last used, null when there is none.
    Entry* find(uint64_t key)
    {
        auto found = m_index.find(key);
        if (found == m_index.end())
            return nullptr;
        m_entries.splice(m_entries.begin(), m_entries, found->second);
        return &*found->second;
    }
    Entry& add(uint64_t key)
    {
        m_entries.push_front({ });
        m_entries.front().key = key;
        m_index[key] = m_entries.begin();
        while (m_entries.size() > mostEntries)
            dropLast();
        return m_entries.front();
    }
    void grew(uint64_t bytes)
    {
        m_bytes += bytes;
        while (m_bytes > mostBytes && m_entries.size() > 1)
            dropLast();
    }
    // The copies of ENTRY that were not used for the longest time let go.
    void trim(Entry& entry)
    {
        uint64_t bytes = 0;
        for (auto& made : entry.made)
            bytes += made.changed->bytes();
        while (entry.made.size() > 2 && (bytes > mostBytesOfOne || entry.made.size() > mostCopies)) {
            uint64_t gone = entry.made.front().changed->bytes();
            bytes -= gone;
            m_bytes -= gone;
            entry.made.erase(entry.made.begin());
        }
    }
    void clear()
    {
        m_entries.clear();
        m_index.clear();
        m_bytes = 0;
    }
    size_t size() const { return m_entries.size(); }
    uint64_t bytes() const { return m_bytes; }

private:
    void dropLast()
    {
        for (auto& made : m_entries.back().made)
            m_bytes -= made.changed->bytes();
        m_index.erase(m_entries.back().key);
        m_entries.pop_back();
    }

    std::list<Entry> m_entries;
    std::unordered_map<uint64_t, std::list<Entry>::iterator> m_index;
    uint64_t m_bytes { 0 };
};

static Memory& memory()
{
    static auto& memory = *new Memory;
    return memory;
}

// --- The verdict -----------------------------------------------------------

static float lightnessOf(const SkColor4f& color)
{
    auto linear = [](float c) { return c <= 0.04045f ? c / 12.92f : std::pow((c + 0.055f) / 1.055f, 2.4f); };
    return std::cbrt(0.2126f * linear(color.fR) + 0.7152f * linear(color.fG) + 0.0722f * linear(color.fB));
}

// Whether the ground was light and is dark.
static bool isTurned(const MlxDarkImagePlace& place)
{
    if (place.authorGround == place.ground)
        return false;
    float author = lightnessOf(place.authorGround);
    float now = lightnessOf(place.ground);
    return now < 0.5f && author - now > 0.2f;
}

static MlxDarkSetting settingOf(const MlxDarkLook& look, const MlxDarkImagePlace& place, bool part)
{
    MlxDarkSetting setting;
    setting.tiled = place.tiled;
    setting.part = part;
    setting.multiplied = place.multiplied;
    setting.turned = true;
    setting.authorGround = wordOf(place.authorGround);
    setting.ground = wordOf(place.ground);
    const SkColor4f mean { look.mean[0], look.mean[1], look.mean[2], 1 };
    setting.meanAsGround = wordOf(mlxDarkColor(mean, MlxDarkRole::Section, place.authorGround, place.ground));
    setting.meanAsLine = wordOf(mlxDarkColor(mean, MlxDarkRole::Line, place.authorGround, place.ground));
    // (White, but for a JPEG's dirt.)
    const SkColor4f paper = std::min({ look.paper[0], look.paper[1], look.paper[2] }) >= 250 ? SkColors::kWhite : SkColor4f { look.paper[0] / 255.f, look.paper[1] / 255.f, look.paper[2] / 255.f, 1 };
    setting.paperAsGround = wordOf(mlxDarkColor(paper, MlxDarkRole::Object, place.authorGround, place.ground));
    return setting;
}

static Kind kindOf(Way way)
{
    switch (way) {
    case Way::Leave:
        return Kind::Leave;
    case Way::Calm:
        return Kind::Calm;
    case Way::Lift:
        return Kind::Lift;
    case Way::Turn:
        return Kind::Turn;
    case Way::CutOut:
        return Kind::CutOut;
    case Way::Darken:
        return Kind::Darken;
    case Way::Tint:
        return Kind::Tint;
    case Way::Plate:
        return Kind::Plate;
    case Way::Flat:
        return Kind::Flat;
    }
    return Kind::Leave;
}

// The verdict without its picture.
static MlxDarkImageVerdict verdictOf(const MlxDarkLook& look, const MlxDarkRecipe& recipe, const MlxDarkImagePlace& place)
{
    MlxDarkImageVerdict verdict;
    verdict.kind = kindOf(recipe.way);
    verdict.spread = look.spread;
    verdict.authorColor = verdict.color = { look.mean[0], look.mean[1], look.mean[2], look.mean[3] };
    if (recipe.way == Way::Leave || recipe.way == Way::Calm || recipe.way == Way::Lift)
        verdict.cells = look.cells;
    auto of = [&](uint32_t word) {
        verdict.color = colorOf(word);
        verdict.color.fA = look.mean[3];
    };
    switch (recipe.way) {
    case Way::Calm:
        verdict.alpha = recipe.alpha;
        verdict.color.fA *= recipe.alpha;
        break;
    case Way::Lift:
        of(mlxCookDarkColor(recipe.mean, recipe, wordOf(place.ground)));
        break;
    case Way::Darken:
    case Way::Tint:
        of(recipe.color);
        break;
    case Way::Turn:
    case Way::CutOut:
        // The paper is gone: what is left lies on the ground.
        if (!recipe.transparent) {
            verdict.authorColor = { look.paper[0] / 255.f, look.paper[1] / 255.f, look.paper[2] / 255.f, 1 };
            verdict.color = recipe.sheet ? colorOf(recipe.sheet) : place.ground;
            verdict.color.fA = recipe.sheet ? 1 : 0;
        }
        break;
    case Way::Plate:
        verdict.color = SkColors::kWhite;
        break;
    case Way::Flat:
        verdict.authorColor.fA = 1;
        break;
    case Way::Leave:
        break;
    }
    return verdict;
}

// What takes too long to change, or too much memory, is only drawn darker.
static void keepWithinReason(MlxDarkRecipe& recipe, int64_t pixels)
{
    int64_t most = recipe.way == Way::CutOut ? 6'000'000 : recipe.way == Way::Lift ? 12'000'000 : 24'000'000;
    if (!recipe.changesPixels() || pixels <= most)
        return;
    if (recipe.way == Way::CutOut || recipe.way == Way::Turn) {
        recipe.way = Way::Calm;
        recipe.alpha = 0.72f;
    } else
        recipe.way = Way::Leave;
}

// A canvas' picture is another each time it is painted, its pixels the
// canvas' own. What it is, is asked at its first paints, then ever more
// seldom, and never more than four times a second; another answer counts
// when it comes twice.
static void lookAgain(Entry& entry, const MlxDarkPixels& pixels, bool isNew)
{
    constexpr std::chrono::milliseconds atLeast { 250 };
    constexpr unsigned longestStep = 64;
    auto& watch = entry.watch;
    auto now = Clock::now();
    if (!isNew && now - watch.lastPaint < std::chrono::milliseconds(100))
        watch.hurried = std::min(watch.hurried + 1, 8u);
    else if (watch.hurried)
        --watch.hurried;
    watch.lastPaint = now;
    ++watch.paints;
    bool blank = entry.look.nature == MlxDarkNature::Empty || entry.look.nature == MlxDarkNature::Plain;
    if (!isNew && !(blank && now - watch.lastLook >= atLeast / 4) && (watch.paints < watch.nextLook || now - watch.lastLook < atLeast))
        return;
    MlxDarkLook look;
    {
        Timed timed(looks, lookNanoseconds);
        look = mlxLookAtPixels(pixels);
    }
    watch.lastLook = now;
    bool same = look.nature == entry.look.nature;
    if (isNew || blank || same || watch.doubt == look.nature) {
        entry.look = look;
        watch.doubt = MlxDarkNature::Unknown;
        watch.lookStep = same ? std::min(watch.lookStep * 2, longestStep) : 1;
    } else {
        watch.doubt = look.nature;
        watch.lookStep = 1;
    }
    watch.nextLook = watch.paints + watch.lookStep;
}

// Whether another copy of the picture is to wait: on a ground whose colour
// is animated each frame would have one of its own, of which only the shade
// is another. Four a second then; the last is painted in between.
static bool isTooSoon(Entry& entry, const MlxDarkRecipe& recipe)
{
    auto now = Clock::now();
    auto since = now - entry.lastMade;
    if (since > std::chrono::seconds(1))
        entry.hurried = 0;
    if (entry.hurried >= 4 && since < std::chrono::milliseconds(250) && entry.made.back().recipe.way == recipe.way)
        return true;
    ++entry.hurried;
    entry.lastMade = now;
    return false;
}

// Its image, no longer a lazy one as soon as it is made.
static sk_sp<SkImage> paintedNow(Entry::Made& made)
{
    if (made.changed->isMade() && made.image && made.image->isLazyGenerated())
        made.image = imageOf(made.changed);
    return made.image;
}

MlxDarkImageVerdict mlxDarkImage(const SkImage& image, const SkRect& source, const MlxDarkImagePlace& place)
{
    MlxDarkImageVerdict unchanged;
    // (No look at the pixels where nothing would come of it.)
    unchanged.authorColor = unchanged.color = { 0.5f, 0.5f, 0.5f, image.isOpaque() ? 1.f : 0.25f };
    unchanged.spread = 0.2f;
    if (place.kind == MlxDarkNote::Video || place.authorGround == place.ground)
        return unchanged;

    auto& memory = WebCore::memory();
    std::lock_guard lock(memory.lock);
    const bool watched = place.kind == MlxDarkNote::Canvas && place.id;
    const bool part = source.width() * source.height() * 2 < static_cast<float>(image.width()) * image.height();
    const uint64_t key = watched ? canvasKey | place.id : bitmapKey | image.uniqueID();
    auto* entry = memory.find(key);
    auto answered = [&](int made, const MlxDarkImageVerdict& verdict) {
        auto result = verdict;
        if (made >= 0)
            result.image = paintedNow(entry->made[made]);
        return result;
    };
    if (entry && entry->answer) {
        auto& last = *entry->answer;
        if (last.authorGround == place.authorGround && last.ground == place.ground && last.tiled == place.tiled && last.multiplied == place.multiplied && last.part == part)
            return answered(last.made, last.verdict);
    }

    if (!isTurned(place))
        return unchanged;
    MlxDarkPixels pixels;
    SkBitmap kept;
    if (!pixelsOf(image, pixels, kept))
        return unchanged;
    if (watched) {
        bool isNew = !entry;
        if (isNew)
            entry = &memory.add(key);
        lookAgain(*entry, pixels, isNew);
    } else if (!entry) {
        entry = &memory.add(key);
        Timed timed(looks, lookNanoseconds);
        entry->look = mlxLookAtPixels(pixels);
    }

    auto& look = entry->look;
    auto recipe = mlxDarkRecipe(look, settingOf(look, place, part));
    if (watched) {
        // A canvas is a page's own drawing, or none of ours: a game's or a
        // photo editor's picture is not cut out, dimmed or painted over.
        if (recipe.way == Way::CutOut || recipe.way == Way::Calm || recipe.way == Way::Plate)
            recipe.way = Way::Leave;
        recipe.quick = recipe.way == Way::Lift && entry->watch.hurried >= 4;
    }
    keepWithinReason(recipe, static_cast<int64_t>(pixels.width) * pixels.height);
    auto verdict = verdictOf(look, recipe, place);
    if (watched) {
        if (recipe.changesPixels())
            verdict.image = imageOf(sk_make_sp<Changed>(sk_ref_sp(&image), recipe));
        return verdict;
    }
    int made = -1;
    if (recipe.changesPixels()) {
        auto& all = entry->made;
        auto found = std::find_if(all.begin(), all.end(), [&](auto& copy) { return copy.recipe == recipe; });
        if (found != all.end())
            std::rotate(found, found + 1, all.end());
        else if (!all.empty() && isTooSoon(*entry, recipe)) {
            // (No answer to remember: the next painting asks again.)
            verdict.image = paintedNow(all.back());
            return verdict;
        } else {
            auto changed = sk_make_sp<Changed>(sk_ref_sp(&image), recipe);
            all.push_back({ recipe, changed, imageOf(changed) });
            memory.grew(changed->bytes());
            memory.trim(*entry);
        }
        made = static_cast<int>(all.size()) - 1;
    }
    entry->answer = { place.authorGround, place.ground, place.tiled, place.multiplied, part, made, verdict };
    return answered(made, verdict);
}

// --- Patterns ------------------------------------------------------------

// A pattern's picture is one image, drawn once or a few times.
class ImageReplacer final : public SkNWayCanvas {
public:
    ImageReplacer(SkCanvas& target, const SkRect& bounds, const MlxDarkImagePlace& place)
        : SkNWayCanvas(sizeOf(bounds.fRight), sizeOf(bounds.fBottom))
        , m_place(place)
    {
        addCanvas(&target);
    }

    MlxDarkImageVerdict verdict;
    bool changed { false };

private:
    // (A tile may be of any size, and none a number.)
    static int sizeOf(float edge) { return edge > 0 ? static_cast<int>(std::ceil(std::min(edge, 32767.f))) : 0; }

    void onDrawImageRect2(const SkImage* image, const SkRect& source, const SkRect& destination, const SkSamplingOptions& sampling, const SkPaint* paint, SrcRectConstraint constraint) override
    {
        verdict = mlxDarkImage(*image, source, m_place);
        changed |= !!verdict.image;
        SkNWayCanvas::onDrawImageRect2(verdict.image ? verdict.image.get() : image, source, destination, sampling, paint, constraint);
    }

    MlxDarkImagePlace m_place;
};

MlxDarkImageVerdict mlxDarkImageShader(const SkShader& shader, const MlxDarkImagePlace& place, sk_sp<SkShader>& result)
{
    result = nullptr;
    const auto* base = as_SB(&shader);
    SkMatrix matrix = SkMatrix::I();
    sk_sp<SkShader> held;
    while (base->type() == SkShaderBase::ShaderType::kLocalMatrix) {
        auto* wrapper = static_cast<const SkLocalMatrixShader*>(base);
        matrix.preConcat(wrapper->localMatrix());
        held = wrapper->wrappedShader();
        base = as_SB(held.get());
    }
    if (base->type() == SkShaderBase::ShaderType::kImage) {
        auto* own = static_cast<const SkImageShader*>(base);
        auto image = own->image();
        auto verdict = mlxDarkImage(*image, SkRect::Make(image->bounds()), place);
        if (verdict.image)
            result = verdict.image->makeShader(own->tileModeX(), own->tileModeY(), own->sampling(), &matrix);
        return verdict;
    }
    if (base->type() == SkShaderBase::ShaderType::kPicture) {
        auto* own = static_cast<const SkPictureShader*>(base);
        auto picture = own->picture();
        if (picture->approximateOpCount() <= 16) {
            SkPictureRecorder recorder;
            auto bounds = picture->cullRect();
            ImageReplacer replacer(*recorder.beginRecording(bounds), bounds, place);
            picture->playback(&replacer);
            auto replaced = recorder.finishRecordingAsPicture();
            if (replacer.changed) {
                auto tile = own->tile();
                result = replaced->makeShader(own->tileModeX(), own->tileModeY(), own->filter(), &matrix, &tile);
            }
            return replacer.verdict;
        }
    }
    MlxDarkImageVerdict unchanged;
    unchanged.authorColor = unchanged.color = { 0.5f, 0.5f, 0.5f, 0.25f };
    unchanged.spread = 0.2f;
    return unchanged;
}

// --- SVG images ------------------------------------------------------------

uint64_t mlxDarkVectorImageKnown(uint64_t key)
{
    auto& memory = WebCore::memory();
    std::lock_guard lock(memory.lock);
    key |= vectorKey;
    return memory.find(key) ? key : 0;
}

uint64_t mlxDarkRememberVectorImage(uint64_t key, const MlxDarkPixels& pixels)
{
    auto& memory = WebCore::memory();
    std::lock_guard lock(memory.lock);
    auto& entry = memory.add(key | vectorKey);
    Timed timed(looks, lookNanoseconds);
    entry.look = mlxLookAtPixels(pixels);
    if (entry.look.nature == MlxDarkNature::Art)
        entry.inks = mlxDarkInks(pixels);
    return entry.key;
}

std::shared_ptr<const MlxDarkImageVerdict> mlxDarkVectorImage(uint64_t id, const MlxDarkImagePlace& place)
{
    static const auto& unchanged = *new std::shared_ptr<const MlxDarkImageVerdict>(std::make_shared<MlxDarkImageVerdict>());
    if (!isTurned(place))
        return unchanged;
    auto& memory = WebCore::memory();
    std::lock_guard lock(memory.lock);
    auto* entry = memory.find(id);
    if (!entry)
        return nullptr;
    uint32_t authorGround = wordOf(place.authorGround);
    uint32_t ground = wordOf(place.ground);
    for (auto& shown : entry->shown) {
        if (shown.authorGround == authorGround && shown.ground == ground)
            return shown.verdict;
    }
    auto& look = entry->look;
    auto recipe = mlxDarkRecipe(look, settingOf(look, place, false));
    // (Shapes have nothing to cut out, and a drawing's one colour is a
    // drawing's.)
    if (recipe.way == Way::CutOut || recipe.way == Way::Calm || recipe.way == Way::Plate)
        recipe.way = Way::Leave;
    if (recipe.way == Way::Flat)
        recipe.way = Way::Turn;
    auto verdict = std::make_shared<MlxDarkImageVerdict>(verdictOf(look, recipe, place));
    if (recipe.way != Way::Leave)
        verdict->shapes = std::make_shared<const MlxDarkImageVerdict::Shapes>(MlxDarkImageVerdict::Shapes { recipe, entry->inks, recipe.sheet ? recipe.sheet & 0xffffff : ground });
    if (entry->shown.size() >= Memory::mostShown)
        entry->shown.erase(entry->shown.begin());
    entry->shown.push_back({ authorGround, ground, verdict });
    return verdict;
}

bool MlxDarkImageVerdict::at(float x, float y, SkColor4f& author, SkColor4f& now) const
{
    if (!cells || !(x >= 0 && x < 1 && y >= 0 && y < 1))
        return false;
    auto& cell = cells->cells[static_cast<int>(y * MlxDarkCells::down)][static_cast<int>(x * MlxDarkCells::across)];
    uint32_t word = static_cast<uint32_t>(cell.r) << 16 | cell.g << 8 | cell.b;
    author = now = colorOf(word);
    if (kind == Kind::Lift) {
        MlxDarkRecipe lift;
        lift.way = Way::Lift;
        now = colorOf(mlxCookDarkColor(word, lift, 0));
    }
    author.fA = cell.a / 255.f;
    now.fA = author.fA * alpha;
    return true;
}

SkColor4f MlxDarkImageVerdict::changed(const SkColor4f& color, const SkRect& shape, const SkRect& picture) const
{
    if (!shapes)
        return color;
    const uint32_t word = 0xff000000 | wordOf(color);
    uint32_t now;
    // (Does the place matter for this colour?)
    auto isNear = [&](const MlxDarkInks::Spot& spot) {
        constexpr int near = 8;
        return std::abs(static_cast<int>(spot.color >> 16 & 255) - static_cast<int>(word >> 16 & 255)) <= near
            && std::abs(static_cast<int>(spot.color >> 8 & 255) - static_cast<int>(word >> 8 & 255)) <= near
            && std::abs(static_cast<int>(spot.color & 255) - static_cast<int>(word & 255)) <= near;
    };
    if (picture.width() > 0 && picture.height() > 0 && std::any_of(shapes->inks.spots.begin(), shapes->inks.spots.end(), isNear)) {
        MlxDarkBox box { (shape.fLeft - picture.fLeft) / picture.width(), (shape.fTop - picture.fTop) / picture.height(),
            (shape.fRight - picture.fLeft) / picture.width(), (shape.fBottom - picture.fTop) / picture.height() };
        now = mlxCookDarkColor(word, shapes->recipe, shapes->ground, &shapes->inks, &box);
    } else {
        constexpr size_t mostKnown = 64;
        std::lock_guard lock(memory().lock);
        auto& known = shapes->known;
        auto found = std::find_if(known.begin(), known.end(), [&](auto& pair) { return pair.first == word; });
        now = found != known.end() ? found->second : mlxCookDarkColor(word, shapes->recipe, shapes->ground, &shapes->inks);
        if (found == known.end() && known.size() < mostKnown)
            known.push_back({ word, now });
    }
    auto result = colorOf(now);
    result.fA = color.fA;
    return result;
}

// (A colour matrix, the nearest to it: the darkest lighter by a part of
// what is missing to white, or lightness turned round, hue kept.)
sk_sp<SkColorFilter> MlxDarkImageVerdict::filter() const
{
    if (!shapes)
        return nullptr;
    if (shapes->recipe.way == Way::Lift) {
        constexpr float more = 0.35f;
        const float matrix[20] = {
            1 - more, 0, 0, 0, more,
            0, 1 - more, 0, 0, more,
            0, 0, 1 - more, 0, more,
            0, 0, 0, 1, 0,
        };
        return SkColorFilters::Matrix(matrix);
    }
    auto ground = colorOf(shapes->recipe.way == Way::Turn ? shapes->ground : shapes->recipe.color);
    float low = std::min({ ground.fR, ground.fG, ground.fB });
    float range = shapes->recipe.way == Way::Turn ? 0.92f - low : 0.3f;
    // c - luma + (ground at luma 1, light at luma 0)
    float r = -0.2126f * (1 + range), g = -0.7152f * (1 + range), b = -0.0722f * (1 + range);
    const float matrix[20] = {
        1 + r, g, b, 0, ground.fR + range,
        r, 1 + g, b, 0, ground.fG + range,
        r, g, 1 + b, 0, ground.fB + range,
        0, 0, 0, 1, 0,
    };
    return SkColorFilters::Matrix(matrix);
}

const MlxDarkPictures mlxDarkPictures { mlxDarkImage, mlxDarkImageShader, mlxDarkVectorImage };

// --- The rest ----------------------------------------------------------------

static thread_local const SkCanvas* darkCanvas;

const SkCanvas* mlxDarkCanvas() { return darkCanvas; }
void mlxSetDarkCanvas(const SkCanvas* canvas) { darkCanvas = canvas; }

static thread_local const std::atomic<bool>* compositedDark;

MlxDarkCompositedImages::MlxDarkCompositedImages(const std::atomic<bool>& dark)
    : m_before(compositedDark)
{
    compositedDark = &dark;
}

MlxDarkCompositedImages::~MlxDarkCompositedImages() { compositedDark = m_before; }

const std::atomic<bool>* MlxDarkCompositedImages::current() { return compositedDark; }

// The grounds of images that are layers, by the image's id (guarded by the
// memory's lock).
struct CompositedGround {
    SkColor4f author;
    SkColor4f now;
};
static std::unordered_map<uint32_t, CompositedGround>& compositedGrounds()
{
    static auto& grounds = *new std::unordered_map<uint32_t, CompositedGround>;
    return grounds;
}
static std::atomic<unsigned> groundsSaid;

void MlxDarkCompositedImages::liesOn(uint32_t image, const SkColor4f& authorGround, const SkColor4f& ground)
{
    constexpr size_t mostGrounds = 1024;
    std::lock_guard lock(memory().lock);
    auto& grounds = compositedGrounds();
    auto found = grounds.find(image);
    if (found != grounds.end() && found->second.author == authorGround && found->second.now == ground)
        return;
    // (Those still shown are said again soon.)
    if (found == grounds.end() && grounds.size() >= mostGrounds)
        grounds.clear();
    grounds[image] = { authorGround, ground };
    groundsSaid.fetch_add(1, std::memory_order_release);
}

unsigned MlxDarkCompositedImages::grounds() { return groundsSaid.load(std::memory_order_acquire); }

sk_sp<SkImage> MlxDarkCompositedImages::changed(const sk_sp<SkImage>& image)
{
    if (!image)
        return nullptr;
    auto& memory = WebCore::memory();
    sk_sp<Changed> pixels;
    {
        MlxDarkImagePlace place;
        std::lock_guard lock(memory.lock);
        auto& grounds = compositedGrounds();
        if (auto found = grounds.find(image->uniqueID()); found != grounds.end()) {
            place.authorGround = found->second.author;
            place.ground = found->second.now;
        } else
            place.ground = mlxDarkColor(SkColors::kWhite, MlxDarkRole::Section, SkColors::kWhite, SkColors::kWhite);
        auto shown = mlxDarkImage(*image, SkRect::Make(image->bounds()), place).image;
        if (!shown || !shown->isLazyGenerated())
            return shown;
        // (Not the last answer's: a copy that had to wait is none.)
        auto* entry = memory.find(bitmapKey | image->uniqueID());
        auto found = std::find_if(entry->made.begin(), entry->made.end(), [&](auto& made) { return made.image == shown; });
        if (found == entry->made.end())
            return nullptr;
        pixels = found->changed;
    }
    // Made now, and outside of the lock: the GPU's compositor uploads
    // pixels, it does not draw a lazy image.
    pixels->pixels();
    std::lock_guard lock(memory.lock);
    if (auto* entry = memory.find(bitmapKey | image->uniqueID())) {
        for (auto& made : entry->made) {
            if (made.changed == pixels)
                return paintedNow(made);
        }
    }
    return imageOf(pixels);
}

bool mlxDarkIcon(uint32_t* pixels, int width, int height, int stride, SkColor ground)
{
    MlxDarkImagePlace place;
    place.ground = SkColor4f::FromColor(ground);
    if (!isTurned(place))
        return false;
    MlxDarkPixels icon { pixels, width, height, stride };
    auto look = mlxLookAtPixels(icon);
    auto recipe = mlxDarkRecipe(look, settingOf(look, place, false));
    // (Half of it dark at least: a colourful sign with a dark line is seen.)
    if (recipe.way != Way::Lift || look.dark < 0.5f)
        return false;
    std::vector<uint32_t> result(static_cast<size_t>(width) * height);
    mlxCookDarkPixels(icon, recipe, result.data(), width);
    for (int y = 0; y < height; ++y)
        std::copy_n(result.data() + static_cast<size_t>(y) * width, width, pixels + static_cast<size_t>(y) * stride);
    return true;
}

void mlxDarkImagesForget()
{
    auto& memory = WebCore::memory();
    std::lock_guard lock(memory.lock);
    memory.clear();
}

MlxDarkImagesCount mlxDarkImagesCount()
{
    auto& memory = WebCore::memory();
    std::lock_guard lock(memory.lock);
    return { looks.load(), lookNanoseconds.load() / 1e6, changes.load(), changeNanoseconds.load() / 1e6, static_cast<unsigned>(memory.size()), memory.bytes() };
}

} // namespace WebCore

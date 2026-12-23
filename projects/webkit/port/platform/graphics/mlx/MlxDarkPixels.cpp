// Pictures on a dark page, by their pixels (MlxDarkPixels.h): the look, the
// recipe and the cooking.
#include "config.h"
#include "MlxDarkPixels.h"

#include <algorithm>
#include <bit>
#include <cmath>
#include <cstdlib>
#include <cstring>
#include <initializer_list>
#include <functional>
#include <memory>
#include <numeric>
#include <unordered_map>
#include <utility>
#include <vector>

namespace WebCore {

// --- Colours -------------------------------------------------------------

struct Channels {
    int r, g, b, a;
};

static inline Channels channelsOf(uint32_t word, bool swapped)
{
    int one = (word >> 16) & 255;
    int other = word & 255;
    return { swapped ? other : one, static_cast<int>((word >> 8) & 255), swapped ? one : other, static_cast<int>(word >> 24) };
}

static inline int smallest(const Channels& c) { return std::min(c.r, std::min(c.g, c.b)); }
static inline int largest(const Channels& c) { return std::max(c.r, std::max(c.g, c.b)); }

// OKLab's lightness of a colour, by its luminance (exact for greys, within
// 0.05 for others: enough to sort by).
class Lightness {
public:
    Lightness()
    {
        for (int i = 0; i < 256; ++i) {
            float c = i / 255.f;
            m_linear[i] = c <= 0.04045f ? c / 12.92f : std::pow((c + 0.055f) / 1.055f, 2.4f);
        }
    }
    float linear(int value) const { return m_linear[value]; }
    float operator()(int r, int g, int b) const { return std::cbrt(0.2126f * m_linear[r] + 0.7152f * m_linear[g] + 0.0722f * m_linear[b]); }

private:
    float m_linear[256];
};

static const Lightness& lightness()
{
    static const Lightness table;
    return table;
}

// --- The look ------------------------------------------------------------

static constexpr int mostPixels = 20000;
static constexpr int mostRows = 96;

struct Bin {
    // (Colour times alpha: 66,000 white pixels are all that 32 bits hold.)
    uint64_t r, g, b;
    uint32_t weight;
    uint32_t core;
};

// A pixel of the row being read, its colour unpremultiplied.
struct Pixel {
    uint8_t r, g, b, a;
};

// Row Y of PIXELS; ONPAPER: as it looks on white paper, opaque.
static void readRow(const MlxDarkPixels& pixels, int y, Pixel* row, bool onPaper = false)
{
    const uint32_t* words = pixels.words + static_cast<size_t>(y) * pixels.stride;
    uint32_t last = 0;
    Pixel pixel { 0, 0, 0, 0 };
    if (pixels.opaque)
        pixel.a = 255;
    bool first = true;
    for (int x = 0; x < pixels.width; ++x) {
        uint32_t word = words[x];
        if (word != last || first) {
            last = word;
            first = false;
            Channels c = channelsOf(word, pixels.swapped);
            if (pixels.opaque)
                c.a = 255;
            else if (pixels.premultiplied && c.a && c.a < 255) {
                c.r = std::min(255, c.r * 255 / c.a);
                c.g = std::min(255, c.g * 255 / c.a);
                c.b = std::min(255, c.b * 255 / c.a);
            }
            if (onPaper && c.a < 255) {
                int rest = (255 - c.a) * 255;
                c = { (c.r * c.a + rest) / 255, (c.g * c.a + rest) / 255, (c.b * c.a + rest) / 255, 255 };
            }
            pixel = { static_cast<uint8_t>(c.r), static_cast<uint8_t>(c.g), static_cast<uint8_t>(c.b), static_cast<uint8_t>(c.a) };
        }
        row[x] = pixel;
    }
}

static inline int difference(const Pixel& one, const Pixel& other)
{
    int r = std::abs(one.r - other.r);
    int g = std::abs(one.g - other.g);
    int b = std::abs(one.b - other.b);
    return std::max(r, std::max(g, b));
}

// Paper: white or nearly so, without a colour of its own.
static inline bool whitish(const Pixel& p)
{
    int low = std::min(p.r, std::min(p.g, p.b));
    int high = std::max(p.r, std::max(p.g, p.b));
    return p.a >= 250 && low >= 232 && high - low <= 14;
}

// The dark and the light of a picture that may be a code.
class Modules {
public:
    explicit Modules(const MlxDarkPixels& pixels)
        : width(pixels.width)
        , height(pixels.height)
        , m_pixels(pixels)
    {
    }

    // (Read where it is asked for: a few rows of a picture, however large.
    // Premultiplied or not makes no difference between black and white.)
    static bool isDark(uint32_t word)
    {
        return (word >> 24) >= 128 && ((word >> 16) & 255) + ((word >> 8) & 255) + (word & 255) < 384;
    }
    bool dark(int x, int y) const { return isDark(m_pixels.words[static_cast<size_t>(y) * m_pixels.stride + x] | (m_pixels.opaque ? 0xff000000u : 0)); }
    void row(int y, std::vector<uint8_t>& to) const
    {
        const uint32_t* from = m_pixels.words + static_cast<size_t>(y) * m_pixels.stride;
        const uint32_t opaque = m_pixels.opaque ? 0xff000000u : 0;
        to.resize(width);
        for (int x = 0; x < width; ++x)
            to[x] = isDark(from[x] | opaque);
    }

    // The lengths of the five runs that end at END (excluded) in ROW, the
    // middle one's start in MIDDLE, look like a finder pattern: runs of 1,
    // 1, 3, 1 and 1 modules. Its module, or 0.
    static float finder(const int runs[5])
    {
        float module = (runs[0] + runs[1] + runs[2] + runs[3] + runs[4]) / 7.f;
        auto near = [&](int run, float modules) { return std::abs(run - modules * module) <= std::max(0.42f * module, 0.7f); };
        return module >= 1 && near(runs[0], 1) && near(runs[1], 1) && near(runs[2], 3) && near(runs[3], 1) && near(runs[4], 1) ? module : 0;
    }

    // The same down the column at X through the dark Y, of modules about as
    // large as MODULE (a long bar is not gone along to its end).
    float finderDown(int x, int y, float module, float& center) const
    {
        const int most = static_cast<int>(5 * module) + 4;
        int runs[5] = { 0, 0, 0, 0, 0 };
        int top = y;
        for (int part = 2; part >= 0; --part) {
            for (; top >= 0 && runs[part] < most && dark(x, top) == !(part & 1); --top)
                ++runs[part];
        }
        int end = y + 1;
        for (int part = 2; part < 5; ++part) {
            for (; end < height && runs[part] < most && dark(x, end) == !(part & 1); ++end)
                ++runs[part];
        }
        center = (top + 1 + end) / 2.f;
        return *std::max_element(runs, runs + 5) < most ? finder(runs) : 0;
    }

    const int width;
    const int height;

private:
    const MlxDarkPixels& m_pixels;
};

// A code for scanners: a QR code (its three finder patterns, in a right
// angle) or a bar code (the same many bars at several heights). Asked only
// for pictures of black and white.
static bool isCode(const MlxDarkPixels& pixels)
{
    const int width = pixels.width;
    const int height = pixels.height;
    if (width < 21 || height < 16 || static_cast<int64_t>(width) * height > 4000000)
        return false;
    Modules modules(pixels);
    struct Finder {
        float x, y, module;
    };
    // (Each three of them are looked at.)
    constexpr size_t mostFinders = 64;
    std::vector<Finder> finders;
    const int step = std::max(1, height / 128);
    std::vector<uint8_t> row, first;
    for (int y = 0; y < height && finders.size() < mostFinders; y += step) {
        modules.row(y, row);
        int runs[5] = { 0, 0, 0, 0, 0 };
        int count = 0;
        int start = 0;
        for (int x = 1; x <= width && finders.size() < mostFinders; ++x) {
            if (x < width && row[x] == row[x - 1])
                continue;
            for (int i = 0; i < 4; ++i)
                runs[i] = runs[i + 1];
            runs[4] = x - start;
            start = x;
            if (++count < 5 || !row[x - 1])
                continue;
            float module = Modules::finder(runs);
            if (!module)
                continue;
            float at = x - (runs[0] + runs[1] + runs[2] + runs[3] + runs[4]) / 2.f;
            float center = 0;
            float down = modules.finderDown(static_cast<int>(at), y, module, center);
            if (!down || std::abs(down - module) > std::max(0.35f * module, 0.7f))
                continue;
            bool known = false;
            for (auto& other : finders)
                known |= std::abs(other.x - at) < 3 * module && std::abs(other.y - center) < 3 * module;
            if (!known)
                finders.push_back({ at, center, module });
        }
    }
    for (auto& corner : finders) {
        for (auto& one : finders) {
            for (auto& other : finders) {
                float ax = one.x - corner.x, ay = one.y - corner.y;
                float bx = other.x - corner.x, by = other.y - corner.y;
                float a = std::sqrt(ax * ax + ay * ay), b = std::sqrt(bx * bx + by * by);
                if (std::min(a, b) >= 10 * corner.module && std::abs(a - b) < 0.12f * a && std::abs(ax * bx + ay * by) < 0.12f * a * b)
                    return true;
            }
        }
    }
    // Bars: rows a tenth of the height apart that are the same.
    modules.row(height * 2 / 10, first);
    int bars = 0;
    for (int x = 1; x < width; ++x)
        bars += first[x] != first[x - 1];
    if (bars < 40)
        return false;
    for (int i = 3; i < 7; ++i) {
        modules.row(height * i / 10, row);
        int differ = 0;
        for (int x = 0; x < width; ++x)
            differ += row[x] != first[x];
        if (differ > width / 50)
            return false;
    }
    return true;
}

// One pale colour running into the next, nothing in it: a ground.
static bool isGradient(const MlxDarkLook& look) { return look.edges < 0.002f && look.shaded < 0.05f && look.light > 0.99f && look.lightness > 0.9f && look.paperShare > 0.1f && look.colors > 1; }

// As large as a map's tiles are, and nothing transparent in it (a decoded
// PNG does not always say so).
static bool isTileSized(const MlxDarkPixels& pixels)
{
    if (pixels.width != pixels.height || (pixels.width != 256 && pixels.width != 512))
        return false;
    uint32_t all = 0xff000000;
    for (int y = 0; !pixels.opaque && y < pixels.height; ++y) {
        auto* row = pixels.words + static_cast<size_t>(y) * pixels.stride;
        for (int x = 0; x < pixels.width; ++x)
            all &= row[x];
        if (all != 0xff000000)
            return false;
    }
    return true;
}

static MlxDarkNature natureOf(const MlxDarkLook& look, const MlxDarkPixels& pixels)
{
    // A map's tile, one of many that make one picture: as they are, or they
    // would no longer fit each other. (Something in the middle of pure
    // white is none.)
    if ((look.paperBorder < 0.995f || look.paperShare > 0.999f || std::min({ look.paper[0], look.paper[1], look.paper[2] }) < 250) && isTileSized(pixels))
        return MlxDarkNature::Unknown;
    const bool opaque = look.onPaper || (look.clear < 0.002f && look.soft < 0.02f);
    // One colour, over all of it or none of it.
    if (look.spread < 0.004f && look.clear < 0.002f && look.fading < 0.01f && look.colors <= 1 && look.edges + look.shaded < 0.002f && (look.paperShare < 0.001f || look.paperShare > 0.999f))
        return MlxDarkNature::Plain;
    // Black and white by halves: maybe a code.
    float black = look.dark * (1 - look.paperShare - look.clear);
    float white = look.paperShare + look.clear;
    if (black > 0.12f && black < 0.7f && black + white > 0.7f && look.colored < 0.3f && look.runs < 0.12f && isCode(pixels))
        return MlxDarkNature::Code;
    const float shades = look.modelled * look.deep;
    if (!opaque) {
        // (A shadow is one piece; thin lines, made small, only look so.)
        if (look.fading > 0.5f && look.colored < 0.3f && look.strokes < 1) {
            if (look.dark > 0.9f)
                return MlxDarkNature::Shade;
            // (And so is a veil; pale lines count as no strokes.)
            if ((look.light > 0.9f || look.paperShare > 0.9f) && (look.runs > 0.04f || look.clear < 0.8f))
                return MlxDarkNature::Veil;
        }
        return shades > 0.15f && look.colors > 3 ? MlxDarkNature::Cutout : MlxDarkNature::Art;
    }
    if (isGradient(look))
        return MlxDarkNature::Texture;
    const bool alone = look.paperBorder > 0.85f && look.corner >= 3;
    // Small writing: nothing in it but rims, of a few dark or strong
    // colours; and a plain black sign.
    if (alone && look.deep <= 0.1f && look.edges > 0.6f && look.plain > 0.8f && (std::max(look.dark, look.colored) > 0.45f || (look.plain > 0.95f && look.dark > 0.2f)))
        return MlxDarkNature::Drawing;
    if (alone && look.paperShare > 0.9f && look.plain > 0.98f && look.colors <= 12 && look.dark > 0.6f && look.edges > 0.2f && look.modelled < 0.15f)
        return MlxDarkNature::Drawing;
    // Small writing in a soft grey ("search by ..."): all rims.
    if (alone && pixels.height <= 64 && look.deep <= 0.1f && look.edges > 0.55f && look.paperShare > 0.6f && look.colors <= 24 && look.colored < 0.05f && look.dark > 0.2f)
        return MlxDarkNature::Drawing;
    if (alone && look.modelled > 0.6f && look.flat < 0.15f) {
        // Heavy ink, half of it all (a comic's page): a negative of it is
        // worse than its white.
        if (look.colored < 0.1f && look.paperShare < 0.65f && look.dark > 0.4f && look.runs < 0.04f)
            return MlxDarkNature::Photo;
        // Small things in a photo's many colours.
        if (look.colors > 100 && look.colored > 0.1f && look.dark > 0.3f)
            return MlxDarkNature::Thing;
    }
    // A white thing in soft greys, nothing dark in it but a button.
    if (alone && look.light > 0.6f && look.dark < 0.06f && look.colored < 0.1f && look.deep > 0.85f && look.shaded > 0.1f)
        return MlxDarkNature::Thing;
    // Dark letters and thin lines, their shades only a JPEG's dirt.
    if (alone && look.runs < 0.05f && look.edges > 0.25f
        && ((look.plain > 0.85f && std::max(look.dark, look.colored) > 0.45f) || (look.paperShare > 0.9f && look.colors < 40 && look.dark > 0.45f)))
        return MlxDarkNature::Drawing;
    // A figure in broad dark areas.
    if (look.paperBorder > 0.85f && look.slabs > 0.15f && look.flat > 0.6f && look.modelled > 0.1f && look.colored > 0.3f)
        return MlxDarkNature::Thing;
    // Text and lines, framed or not, their shades only the letters' rims.
    if (look.paperShare > 0.75f && look.runs <= 0.05f && shades < 0.1f && (look.colored < 0.1f ? look.dark >= 0.15f : look.paperBorder > 0.7f && look.corner >= 3))
        return MlxDarkNature::Drawing;
    if (look.paperShare > 0.6f && look.flat > 0.5f && look.modelled < 0.1f && look.runs <= 0.1f && look.slabs < 0.3f)
        return MlxDarkNature::Drawing;
    // The same small, in a frame.
    if (look.paperShare > 0.7f && look.flat + look.edges > 0.8f && look.modelled < 0.06f && look.runs <= 0.1f && look.slabs < 0.1f)
        return MlxDarkNature::Drawing;
    // A chart that reaches the edge.
    if (look.corner >= 4 && look.paperBorder > 0.6f && look.paperShare > 0.4f && look.flat > 0.8f && look.modelled < 0.02f && look.runs <= 0.1f && look.slabs < 0.1f && look.colors < 40)
        return MlxDarkNature::Drawing;
    if (look.corner >= 4 && look.paperBorder > 0.7f && look.paperShare > 0.3f && look.flat > 0.6f && look.modelled < 0.1f && look.slabs < 0.1f && look.colored > 0.5f)
        return MlxDarkNature::Drawing;
    // An illustration in a few flat colours, shaded by nothing but a JPEG.
    if (alone && look.colored > 0.15f && look.plain > 0.95f && look.colors <= 10 && look.flat > 0.65f && look.modelled < 0.2f && look.slabs < 0.3f)
        return MlxDarkNature::Drawing;
    if (alone && look.paperShare > 0.2f) {
        if (look.runs <= 0.11f && look.slabs < 0.3f && (look.modelled <= 0.45f || (look.runs <= 0.03f && look.deep <= 0.2f)))
            return MlxDarkNature::Drawing;
        if (look.modelled < 0.06f && look.flat > 0.6f && look.slabs < 0.3f)
            return MlxDarkNature::Drawing;
        return MlxDarkNature::Thing;
    }
    // (Two plain colours, one white, are a sign on its ground.)
    const bool sign = look.flat > 0.9f && look.spread > 0.035f && look.paperShare > 0.03f && look.paperShare < 0.97f;
    if (!look.dark && look.middle < 0.03f && look.lightness > 0.8f && look.spread < 0.09f && !sign)
        return MlxDarkNature::Texture;
    return MlxDarkNature::Photo;
}

// Dark outlines filled with white (a heart, a bubble, a window), not white
// letters on something dark: most white lies between two dark lines, thin
// beside it.
static bool isOutlined(const MlxDarkPixels& pixels)
{
    enum Kind : uint8_t { Nothing, Dark, White, Other };
    struct Run {
        Kind kind;
        int length;
    };
    const int rows = std::min(pixels.height, mostRows);
    std::vector<Pixel> row(pixels.width);
    std::vector<Run> runs;
    uint64_t filled = 0, all = 0;
    for (int i = 0; i < rows; ++i) {
        readRow(pixels, static_cast<int>((i + 0.5f) * pixels.height / rows), row.data());
        runs.assign(1, { Nothing, 0 });
        // (Up to three pixels between are a line's rim.)
        int rim = 0;
        for (const Pixel& p : row) {
            Kind kind = p.a < 96 ? Nothing : lightness()(p.r, p.g, p.b) < 0.52f ? Dark : p.a >= 250 && std::min(p.r, std::min(p.g, p.b)) >= 246 ? White : Other;
            if (kind == Other && ++rim <= 3)
                continue;
            rim = 0;
            if (kind != runs.back().kind)
                runs.push_back({ kind, 0 });
            ++runs.back().length;
        }
        runs.push_back({ Nothing, 0 });
        for (size_t at = 1; at + 1 < runs.size(); ++at) {
            const Run &before = runs[at - 1], &here = runs[at], &after = runs[at + 1];
            if (here.kind != White)
                continue;
            all += here.length;
            if (before.kind == Dark && after.kind == Dark && std::max(before.length, after.length) * 3 <= here.length)
                filled += here.length;
        }
    }
    return filled * 3 >= all * 2 && filled;
}

// How much of the ink away from its edges is of three colours, a JPEG's
// dirt let be: a logo's nearly all, a photo's a part.
struct Core {
    int r, g, b;
    uint32_t weight;
};
static float plainness(std::vector<Core>& cores)
{
    uint64_t all = 0, taken = 0;
    for (auto& core : cores)
        all += core.weight;
    for (int i = 0; i < 3 && all; ++i) {
        auto most = *std::max_element(cores.begin(), cores.end(), [](const Core& one, const Core& other) { return one.weight < other.weight; });
        for (auto& core : cores) {
            if (std::max({ std::abs(core.r - most.r), std::abs(core.g - most.g), std::abs(core.b - most.b) }) <= 22) {
                taken += core.weight;
                core.weight = 0;
            }
        }
    }
    return all ? static_cast<float>(taken) / all : 0;
}

static MlxDarkLook lookAt(const MlxDarkPixels& pixels, bool onPaper)
{
    MlxDarkLook look;
    look.onPaper = onPaper;
    const int width = pixels.width;
    const int height = pixels.height;
    if (width <= 0 || height <= 0) {
        look.nature = MlxDarkNature::Empty;
        return look;
    }

    // The edge first: is there a white ground, and which white.
    struct Edge {
        int paper { 0 };
        int clear { 0 };
        int count { 0 };
        int sum[3] { 0, 0, 0 };
    } edge;
    Pixel one[1];
    auto visit = [&](int x, int y) {
        MlxDarkPixels single { pixels.words + static_cast<size_t>(y) * pixels.stride + x, 1, 1, 1, pixels.swapped, pixels.premultiplied, pixels.opaque };
        readRow(single, 0, one, onPaper);
        ++edge.count;
        if (one[0].a < 16)
            ++edge.clear;
        else if (whitish(one[0])) {
            ++edge.paper;
            edge.sum[0] += one[0].r;
            edge.sum[1] += one[0].g;
            edge.sum[2] += one[0].b;
            return true;
        }
        return false;
    };
    const int inset = std::min(width, height) >= 48 ? 1 : 0;
    const int along = std::min(width, 64);
    const int down = std::min(height, 48);
    for (int i = 0; i < along; ++i) {
        int x = static_cast<int>((i + 0.5f) * width / along);
        visit(x, inset);
        visit(x, height - 1 - inset);
    }
    for (int i = 0; i < down; ++i) {
        int y = static_cast<int>((i + 0.5f) * height / down);
        visit(inset, y);
        visit(width - 1 - inset, y);
    }
    look.paperBorder = static_cast<float>(edge.paper) / edge.count;
    for (int corner = 0; corner < 4; ++corner)
        look.corner += visit(corner & 1 ? width - 1 - inset : inset, corner & 2 ? height - 1 - inset : inset) ? 1 : 0;
    int paper[3] = { 255, 255, 255 };
    if (edge.paper) {
        for (int i = 0; i < 3; ++i)
            paper[i] = edge.sum[i] / edge.paper;
    }
    for (int i = 0; i < 3; ++i)
        look.paper[i] = static_cast<uint8_t>(paper[i]);

    // Then whole rows.
    const int rows = std::min({ height, mostRows, std::max(12, mostPixels / width) });
    std::vector<Pixel> row(width);
    std::vector<Pixel> above(width);
    uint64_t fading = 0;
    auto bins = std::make_unique<Bin[]>(4096);
    std::memset(bins.get(), 0, sizeof(Bin) * 4096);
    uint64_t total = 0, clear = 0, soft = 0, paperPixels = 0, ink = 0;
    uint64_t sameNeighbours = 0, shadedNeighbours = 0, hardNeighbours = 0;
    uint64_t runs = 0, coverage = 0, slab = 0, slabs = 0;
    unsigned sheets = 0, white = 0;
    uint64_t spans = 0, gaps = 0;
    unsigned strokes = 0, islands = 0;
    // (Shades are told over a distance that grows with the picture: a large
    // photo's neighbours hardly differ.)
    const int reach = std::clamp(width / 160, 1, 16);
    uint64_t deep = 0, modelled = 0;
    uint64_t red = 0, green = 0, blue = 0;
    struct Sum {
        uint64_t r, g, b, a;
        uint32_t count;
    };
    std::vector<Sum> sums;
    if (!pixels.opaque && !onPaper && width >= 48 && height >= 24)
        sums.resize(MlxDarkCells::down * MlxDarkCells::across);
    for (int i = 0; i < rows; ++i) {
        int y = static_cast<int>((i + 0.5f) * height / rows);
        row.swap(above);
        readRow(pixels, y, row.data(), onPaper);
        int start = -1;
        int lastHard = 0;
        // How what is there begins, after what is transparent: with white?
        // (And how it ends.)
        bool begins = !pixels.opaque && !onPaper;
        int firstSolid = -1, lastSolid = -1;
        uint64_t clearBefore = 0, clearInside = 0;
        auto endRun = [&](int end) {
            if (start < 0)
                return;
            ++runs;
            if (end - start > std::max(24, width / 5))
                slabs += slab;
            start = -1;
            slab = 0;
        };
        // What stands alone between transparent pixels: how far it goes,
        // and whether all of it is dark (a letter's stem, a line).
        int island = -1;
        bool islandDark = true, islandSolid = false;
        auto endIsland = [&](int end) {
            if (island < 0)
                return;
            ++islands;
            strokes += islandDark && islandSolid && end - island <= std::max(12, width / 8);
            island = -1;
            islandDark = true;
            islandSolid = false;
        };
        for (int x = 0; x < width; ++x) {
            const Pixel& p = row[x];
            ++total;
            if (!sums.empty()) {
                Sum& sum = sums[y * MlxDarkCells::down / height * MlxDarkCells::across + x * MlxDarkCells::across / width];
                sum.r += p.r * p.a;
                sum.g += p.g * p.a;
                sum.b += p.b * p.a;
                sum.a += p.a;
                ++sum.count;
            }
            if (p.a < 16) {
                ++clear;
                ++clearBefore;
                endRun(x);
                endIsland(x);
                continue;
            }
            if (!pixels.opaque && !onPaper) {
                if (island < 0)
                    island = x;
                if (p.a >= 72) {
                    islandSolid = true;
                    islandDark &= p.r * 54 + p.g * 183 + p.b * 19 < 100 * 256;
                }
            }
            if (p.a >= 250) {
                if (firstSolid >= 0)
                    clearInside += clearBefore;
                clearBefore = 0;
                if (begins) {
                    begins = false;
                    firstSolid = x;
                    ++sheets;
                    white += whitish(p);
                }
                lastSolid = x;
            }
            coverage += p.a;
            red += static_cast<uint64_t>(p.r) * p.a;
            green += static_cast<uint64_t>(p.g) * p.a;
            blue += static_cast<uint64_t>(p.b) * p.a;
            if (p.a < 240) {
                ++soft;
                // A shadow's or a gradient's alpha: another than beside it,
                // but not by much.
                int beside = x ? std::abs(p.a - row[x - 1].a) : 0;
                int over = i ? std::abs(p.a - above[x].a) : 0;
                if (std::max(beside, over) >= 1 && std::max(beside, over) <= 40)
                    ++fading;
            }
            Bin& bin = bins[((p.r >> 4) << 8) | ((p.g >> 4) << 4) | (p.b >> 4)];
            bin.weight += p.a;
            bin.r += p.r * p.a;
            bin.g += p.g * p.a;
            bin.b += p.b * p.a;
            if (p.a == 255 && std::abs(p.r - paper[0]) <= 10 && std::abs(p.g - paper[1]) <= 10 && std::abs(p.b - paper[2]) <= 10) {
                ++paperPixels;
                endRun(x);
                continue;
            }
            ++ink;
            if (p.a >= 240 && std::max(p.r, std::max(p.g, p.b)) < 90)
                ++slab;
            if (start < 0) {
                start = x;
                lastHard = x;
                continue;
            }
            int step = std::max(difference(p, row[x - 1]), std::abs(p.a - row[x - 1].a));
            if (step <= 1)
                ++sameNeighbours;
            else if (step <= 24)
                ++shadedNeighbours;
            else {
                ++hardNeighbours;
                lastHard = x;
            }
            if (x - lastHard >= 2)
                bin.core += p.a;
            // (Two pixels after an edge and before: a letter's soft rim is
            // no shade.)
            if (x - lastHard >= reach + 2) {
                ++deep;
                int along = std::max(difference(p, row[x - reach]), std::abs(p.a - row[x - reach].a));
                if (along >= 3 && along <= 48)
                    ++modelled;
            }
        }
        endRun(width);
        endIsland(width);
        if (lastSolid >= 0 && !pixels.opaque && !onPaper) {
            ++sheets;
            white += whitish(row[lastSolid]);
            spans += lastSolid - firstSolid + 1;
            gaps += clearInside;
        }
    }
    if (!pixels.opaque && !onPaper) {
        uint64_t there = total - clear;
        // A white sheet with a transparent margin or round corners: the
        // same as one without. (White all over is a white sign.)
        bool whole = spans && (clear * 5 < total * 2 || gaps * 12 < spans);
        bool sheet = whole && white * 10 >= sheets * 6 && sheets * 3 >= static_cast<unsigned>(rows) && paperPixels * 10 >= there * 3 && paperPixels * 100 < there * 97;
        if (sheet || (clear + soft) * 50 < total) {
            if (clear + soft)
                return lookAt(pixels, true);
            look.onPaper = true;
        }
    }
    look.strokes = static_cast<float>(strokes) / rows;
    look.written = islands ? static_cast<float>(strokes) / islands : 0;
    look.clear = static_cast<float>(clear) / total;
    look.paperShare = static_cast<float>(paperPixels) / total;
    if (!coverage || clear == total) {
        look.nature = MlxDarkNature::Empty;
        return look;
    }
    look.soft = static_cast<float>(soft) / (total - clear);
    look.fading = static_cast<float>(fading) / (total - clear);
    look.mean[0] = red / 255.f / coverage;
    look.mean[1] = green / 255.f / coverage;
    look.mean[2] = blue / 255.f / coverage;
    look.mean[3] = coverage / 255.f / total;
    if (!sums.empty() && look.clear + look.soft > 0.02f) {
        auto cells = std::make_shared<MlxDarkCells>();
        for (size_t i = 0; i < sums.size(); ++i) {
            auto& sum = sums[i];
            auto channel = [&](uint64_t value) { return static_cast<uint8_t>(sum.a ? value / sum.a : 0); };
            cells->cells[i / MlxDarkCells::across][i % MlxDarkCells::across] = { channel(sum.r), channel(sum.g), channel(sum.b), static_cast<uint8_t>(sum.count ? sum.a / sum.count : 0) };
        }
        look.cells = std::move(cells);
    }
    uint64_t neighbours = sameNeighbours + shadedNeighbours + hardNeighbours;
    if (neighbours) {
        look.flat = static_cast<float>(sameNeighbours) / neighbours;
        look.shaded = static_cast<float>(shadedNeighbours) / neighbours;
        look.edges = static_cast<float>(hardNeighbours) / neighbours;
    }
    look.modelled = deep ? static_cast<float>(modelled) / deep : 0;
    look.deep = ink ? static_cast<float>(deep) / ink : 0;
    look.slabs = ink ? static_cast<float>(slabs) / ink : 0;
    look.runs = runs ? static_cast<float>(ink) / runs / width : 0;

    // The colours: each bin's mean, its lightness once.
    std::vector<uint32_t> weights;
    std::vector<Core> cores;
    double sum = 0, squares = 0, all = 0;
    double inkWeight = 0, black = 0, dark = 0, light = 0, colored = 0;
    for (int i = 0; i < 4096; ++i) {
        const Bin& bin = bins[i];
        if (!bin.weight)
            continue;
        int r = bin.r / bin.weight, g = bin.g / bin.weight, b = bin.b / bin.weight;
        float l = lightness()(r, g, b);
        all += bin.weight;
        sum += static_cast<double>(bin.weight) * l;
        squares += static_cast<double>(bin.weight) * l * l;
        if (std::abs(r - paper[0]) <= 10 && std::abs(g - paper[1]) <= 10 && std::abs(b - paper[2]) <= 10 && look.paperShare > 0)
            continue;
        weights.push_back(bin.weight);
        if (bin.core)
            cores.push_back({ r, g, b, bin.core });
        inkWeight += bin.weight;
        if (l < 0.4f)
            black += bin.weight;
        if (l < 0.52f)
            dark += bin.weight;
        else if (l > 0.8f)
            light += bin.weight;
        if (std::max(r, std::max(g, b)) - std::min(r, std::min(g, b)) > 40)
            colored += bin.weight;
    }
    look.lightness = static_cast<float>(sum / all);
    look.spread = static_cast<float>(std::sqrt(std::max(0., squares / all - (sum / all) * (sum / all))));
    if (inkWeight > 0) {
        look.black = static_cast<float>(black / inkWeight);
        look.dark = static_cast<float>(dark / inkWeight);
        look.light = static_cast<float>(light / inkWeight);
        look.middle = 1 - look.dark - look.light;
        look.colored = static_cast<float>(colored / inkWeight);
        std::sort(weights.begin(), weights.end(), std::greater<uint32_t>());
        double taken = 0;
        for (uint32_t weight : weights) {
            taken += weight;
            ++look.colors;
            if (taken >= 0.9 * inkWeight)
                break;
        }
    }
    look.plain = plainness(cores);
    look.nature = natureOf(look, pixels);
    if (look.nature == MlxDarkNature::Art && look.paperShare > 0.1f * (1 - look.clear) && look.dark > 0.3f && look.colored < 0.3f)
        look.outlined = isOutlined(pixels);
    return look;
}

// Most pictures are photos, and most of those say so at a glance: no white
// at the edge, hardly any in it, many colours that run into each other.
// Some 1500 pixels, in short pieces of rows all over it; what is not that
// clear gets the whole look.
static bool isClearlyPhoto(const MlxDarkPixels& pixels, MlxDarkLook& look)
{
    constexpr int across = 8, down = 6, length = 32;
    const int width = pixels.width;
    const int height = pixels.height;
    if (width < 96 || height < 72)
        return false;
    uint32_t seen[128] = { };
    int same = 0, shaded = 0, bright = 0;
    int counted = 0, dark = 0, light = 0, colored = 0;
    uint32_t red = 0, green = 0, blue = 0;
    float sum = 0, squares = 0;
    Pixel row[length];
    for (int i = 0; i < across * down; ++i) {
        // (The first and the last ones at the edge.)
        int x = (width - length) * (i % across) / (across - 1);
        int y = (height - 1) * (i / across) / (down - 1);
        MlxDarkPixels piece { pixels.words + static_cast<size_t>(y) * pixels.stride + x, length, 1, length, pixels.swapped, pixels.premultiplied, pixels.opaque };
        readRow(piece, 0, row);
        for (int j = 0; j < length; ++j) {
            const Pixel& p = row[j];
            if (p.a < 255)
                return false;
            uint32_t bin = (p.r >> 4) << 8 | (p.g >> 4) << 4 | p.b >> 4;
            seen[bin >> 5] |= 1u << (bin & 31);
            bright += std::min(p.r, std::min(p.g, p.b)) >= 240;
            red += p.r;
            green += p.g;
            blue += p.b;
            if (j) {
                int step = difference(p, row[j - 1]);
                same += step <= 1;
                shaded += step > 1 && step <= 24;
            }
            if (!(j & 3)) {
                float l = lightness()(p.r, p.g, p.b);
                ++counted;
                sum += l;
                squares += l * l;
                dark += l < 0.52f;
                light += l > 0.8f;
                colored += std::max(p.r, std::max(p.g, p.b)) - std::min(p.r, std::min(p.g, p.b)) > 40;
            }
        }
    }
    constexpr int all = across * down * length;
    int colors = 0;
    for (uint32_t bits : seen)
        colors += std::popcount(bits);
    const float mean = sum / counted;
    if (bright * 50 > all || colors < 80 || shaded * 20 < all * 9 || mean > 0.72f)
        return false;
    look.nature = MlxDarkNature::Photo;
    look.mean[0] = red / 255.f / all;
    look.mean[1] = green / 255.f / all;
    look.mean[2] = blue / 255.f / all;
    look.mean[3] = 1;
    look.lightness = mean;
    look.spread = std::sqrt(std::max(0.f, squares / counted - mean * mean));
    look.dark = static_cast<float>(dark) / counted;
    look.light = static_cast<float>(light) / counted;
    look.middle = 1 - look.dark - look.light;
    look.colored = static_cast<float>(colored) / counted;
    look.shaded = static_cast<float>(shaded) / all;
    look.flat = static_cast<float>(same) / all;
    look.colors = colors;
    return true;
}

MlxDarkLook mlxLookAtPixels(const MlxDarkPixels& pixels)
{
    MlxDarkLook look;
    return isClearlyPhoto(pixels, look) ? look : lookAt(pixels, false);
}

// --- The recipe ------------------------------------------------------------

// How far a colour's channels are from each other.
static inline int spanOf(uint32_t rgb)
{
    int r = (rgb >> 16) & 255, g = (rgb >> 8) & 255, b = rgb & 255;
    return std::max(r, std::max(g, b)) - std::min(r, std::min(g, b));
}

static inline int apart(uint32_t one, uint32_t other)
{
    int r = std::abs(static_cast<int>((one >> 16) & 255) - static_cast<int>((other >> 16) & 255));
    int g = std::abs(static_cast<int>((one >> 8) & 255) - static_cast<int>((other >> 8) & 255));
    int b = std::abs(static_cast<int>(one & 255) - static_cast<int>(other & 255));
    return std::max(r, std::max(g, b));
}

// How the colours of two words (0xRRGGBB) stand out from each other (WCAG).
static float contrast(uint32_t one, uint32_t other)
{
    auto luminance = [](uint32_t rgb) { return 0.2126f * lightness().linear((rgb >> 16) & 255) + 0.7152f * lightness().linear((rgb >> 8) & 255) + 0.0722f * lightness().linear(rgb & 255); };
    float a = luminance(one) + 0.05f, b = luminance(other) + 0.05f;
    return std::max(a, b) / std::min(a, b);
}

// Whether PAPER is seen on GROUND, a light one, as a box lighter than that.
static bool isLighterPaper(uint32_t paper, uint32_t ground)
{
    auto of = [](uint32_t rgb) { return lightness()((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255); };
    return apart(paper, ground) >= 4 && of(paper) > of(ground) + 0.008f && of(ground) > 0.8f;
}

// Dark writing or lines beside what is there else.
static bool isWritten(const MlxDarkLook& look) { return look.strokes > 0.12f && look.written > 0.12f; }

MlxDarkRecipe mlxDarkRecipe(const MlxDarkLook& look, const MlxDarkSetting& setting)
{
    using Way = MlxDarkRecipe::Way;
    MlxDarkRecipe recipe;
    if (!setting.turned)
        return recipe;
    recipe.paper = static_cast<uint32_t>(look.paper[0]) << 16 | look.paper[1] << 8 | look.paper[2];
    recipe.onPaper = look.onPaper;
    auto channel = [](float value) { return static_cast<uint32_t>(std::clamp(value * 255 + 0.5f, 0.f, 255.f)); };
    recipe.mean = channel(look.mean[0]) << 16 | channel(look.mean[1]) << 8 | channel(look.mean[2]);

    // A pattern that is light: dark, with its pattern.
    if (setting.tiled && look.clear + look.soft < 0.02f && look.nature != MlxDarkNature::Plain && look.lightness > 0.75f && look.spread < 0.15f) {
        recipe.way = Way::Darken;
        recipe.color = setting.meanAsGround;
        return recipe;
    }
    // Bands across a header, a strong colour and the page's white, painted as
    // a pattern: the white is the page.
    if (setting.tiled && look.nature == MlxDarkNature::Photo && look.flat > 0.95f && look.runs > 0.9f && look.colors <= 4 && look.light < 0.05f && look.paperShare > 0.1f && look.paperShare < 0.9f && apart(0xffffff, setting.authorGround) <= 24) {
        recipe.way = Way::CutOut;
        recipe.paper = 0xffffff;
        return recipe;
    }
    switch (look.nature) {
    case MlxDarkNature::Unknown:
    case MlxDarkNature::Empty:
    case MlxDarkNature::Shade:
        if (setting.multiplied && look.paperBorder > 0.3f)
            recipe.way = Way::CutOut;
        break;
    case MlxDarkNature::Photo:
        if (setting.multiplied && look.paperBorder > 0.3f)
            recipe.way = Way::CutOut;
        else if (look.lightness > 0.86f && look.dark < 0.05f) {
            recipe.way = Way::Calm;
            recipe.alpha = 0.88f;
        }
        break;
    case MlxDarkNature::Drawing:
        recipe.way = Way::Turn;
        break;
    case MlxDarkNature::Thing:
        recipe.way = Way::CutOut;
        recipe.light = static_cast<uint8_t>(255 * std::clamp((look.black - 0.25f) / 0.4f, 0.f, 1.f));
        break;
    case MlxDarkNature::Art:
        // Outlines filled with the page's white: that is the ground now, or
        // the light lines were lost in it.
        if (look.outlined && apart(0xffffff, setting.authorGround) <= 24) {
            recipe.way = Way::Turn;
            recipe.paper = 0xffffff;
            break;
        }
        // The page's own ground, drawn over something (a corner, a fold):
        // the page's ground now.
        if (look.spread < 0.012f && look.light + look.paperShare > 0.9f && apart(recipe.mean, setting.authorGround) <= 24) {
            recipe.way = Way::Tint;
            recipe.color = apart(recipe.mean, setting.authorGround) <= 6 ? setting.ground : setting.meanAsGround;
        } else if (look.spread < 0.04f && look.lightness > 0.85f && look.colored < 0.1f && apart(recipe.mean, setting.authorGround) <= (look.lightness < 0.95f ? 30 : 20)) {
            // Pale on the pale page: as faint on the dark one.
            recipe.way = Way::Darken;
            recipe.color = setting.meanAsGround;
        } else if (look.spread < 0.05f && look.lightness > 0.78f && look.dark < 0.005f && spanOf(recipe.mean) <= 64 && contrast(recipe.mean, setting.authorGround) < 1.9f) {
            // Pale lines, hardly more than seen (circles behind a headline).
            recipe.way = Way::Darken;
            recipe.color = setting.meanAsLine;
        } else if (look.colored > 0.9f && look.flat > 0.9f && look.deep > 0.8f && look.colors <= 2 && look.spread < 0.03f && contrast(recipe.mean, setting.ground) >= 2.2f) {
            // One broad strong colour (a header's red shape) is no line art:
            // like the areas of that colour beside it, it stays.
        } else if (look.dark > (setting.part ? 0.005f : 0.06f) || (look.dark > 0.005f && isWritten(look)))
            recipe.way = Way::Lift;
        break;
    case MlxDarkNature::Cutout:
        if (look.dark > 0.6f || isWritten(look)) {
            recipe.way = Way::CutOut;
            recipe.transparent = true;
            recipe.light = static_cast<uint8_t>(255 * std::clamp((look.black - 0.3f) / 0.4f, 0.f, 1.f));
        }
        break;
    case MlxDarkNature::Texture:
        // (Not repeated and with something in it: maybe a photo in fog.)
        if (!setting.tiled && look.spread > 0.02f && !isGradient(look)) {
            recipe.way = Way::Calm;
            recipe.alpha = 0.88f;
            break;
        }
        recipe.way = Way::Darken;
        recipe.color = setting.meanAsGround;
        break;
    case MlxDarkNature::Veil:
        recipe.way = Way::Tint;
        recipe.color = setting.ground;
        break;
    case MlxDarkNature::Plain:
        recipe.way = Way::Flat;
        break;
    case MlxDarkNature::Code:
        recipe.way = look.clear > 0.1f ? Way::Plate : Way::Leave;
        break;
    }
    // Paper lighter than the light ground around it (a cover on a grey page)
    // is a white box, which stands out there: as a box of that colour does
    // now. (So it is of one shade whether something white lies under the
    // picture or not: WebCore leaves that out once it knows the picture.)
    if ((recipe.way == Way::Turn || recipe.way == Way::CutOut) && !recipe.transparent && !setting.tiled && !setting.part && !setting.multiplied
        && look.clear < 0.002f && look.soft < 0.02f && look.paperBorder > 0.3f && isLighterPaper(recipe.paper, setting.authorGround) && apart(setting.paperAsGround, setting.ground) >= 2)
        recipe.sheet = 0xff000000 | setting.paperAsGround;
    return recipe;
}

// --- Single colours ------------------------------------------------------

struct Lab {
    float l, a, b;
};

static float encoded(float c)
{
    c = std::clamp(c, 0.f, 1.f);
    return c <= 0.0031308f ? 12.92f * c : 1.055f * std::pow(c, 1 / 2.4f) - 0.055f;
}

static Lab labOf(int red, int green, int blue)
{
    float r = lightness().linear(red);
    float g = lightness().linear(green);
    float b = lightness().linear(blue);
    float l = std::cbrt(0.4122214708f * r + 0.5363325363f * g + 0.0514459929f * b);
    float m = std::cbrt(0.2119034982f * r + 0.6806995451f * g + 0.1073969566f * b);
    float s = std::cbrt(0.0883024619f * r + 0.2817188376f * g + 0.6299787005f * b);
    return { 0.2104542553f * l + 0.7936177850f * m - 0.0040720468f * s, 1.9779984951f * l - 2.4285922050f * m + 0.4505937099f * s, 0.0259040371f * l + 0.7827717662f * m - 0.8086757660f * s };
}

// LAB as 0xRRGGBB, with less chroma where sRGB has not that much.
static uint32_t wordOf(Lab lab)
{
    float rgb[3];
    for (int step = 0; step < 12; ++step) {
        float l = lab.l + 0.3963377774f * lab.a + 0.2158037573f * lab.b;
        float m = lab.l - 0.1055613458f * lab.a - 0.0638541728f * lab.b;
        float s = lab.l - 0.0894841775f * lab.a - 1.2914855480f * lab.b;
        l = l * l * l;
        m = m * m * m;
        s = s * s * s;
        rgb[0] = 4.0767416621f * l - 3.3077115913f * m + 0.2309699292f * s;
        rgb[1] = -1.2684380046f * l + 2.6097574011f * m - 0.3413193965f * s;
        rgb[2] = -0.0041960863f * l - 0.7034186147f * m + 1.7076147010f * s;
        if (std::min({ rgb[0], rgb[1], rgb[2] }) > -0.002f && std::max({ rgb[0], rgb[1], rgb[2] }) < 1.002f)
            break;
        lab.a *= 0.9f;
        lab.b *= 0.9f;
    }
    auto channel = [](float value) { return static_cast<uint32_t>(encoded(value) * 255 + 0.5f); };
    return channel(rgb[0]) << 16 | channel(rgb[1]) << 8 | channel(rgb[2]);
}

// The lightness from which on a line can be seen on the dark ground (3.8
// to 1 on std.ui.theme's), the one black gets.
static constexpr float readable = 0.57f;
static bool isDark(int r, int g, int b) { return lightness()(r, g, b) < readable - 0.04f; }
static constexpr float brightest = 0.945f;

// Ink on a ground that is dark now: what is light enough stays; what is
// darker is mirrored at that lightness, black to nearly white; a colour
// (navy, dark green) moves only as far as it must, to stay itself.
static uint32_t lifted(int r, int g, int b)
{
    Lab lab = labOf(r, g, b);
    if (lab.l >= readable)
        return r << 16 | g << 8 | b;
    float chroma = std::clamp(std::sqrt(lab.a * lab.a + lab.b * lab.b) / 0.09f, 0.f, 1.f);
    float reach = (brightest - readable) / readable * (1 - 0.6f * chroma);
    lab.l = readable + (readable - lab.l) * reach;
    return wordOf(lab);
}

// The dark in something that has light in it too: enough to be seen as an
// area, its order kept. A strong colour (a flag's blue, a badge's red) is
// told from the ground by its hue, and stays what it is.
static float greyOf(const Lab& lab) { return std::clamp((0.15f - std::sqrt(lab.a * lab.a + lab.b * lab.b)) / 0.09f, 0.f, 1.f); }

static uint32_t raised(int r, int g, int b)
{
    Lab lab = labOf(r, g, b);
    float grey = greyOf(lab);
    if (lab.l >= readable || !grey)
        return r << 16 | g << 8 | b;
    constexpr float darkest = 0.42f;
    lab.l += grey * (darkest - lab.l * darkest / readable);
    return wordOf(lab);
}

// A badge's dark: like a card on the page, just off the ground, or its light
// writing would lose more than the badge wins.
static uint32_t raisedPlate(int r, int g, int b)
{
    Lab lab = labOf(r, g, b);
    float grey = greyOf(lab);
    if (lab.l >= readable || !grey)
        return r << 16 | g << 8 | b;
    constexpr float darkest = 0.31f;
    float t = lab.l / readable;
    lab.l += grey * (darkest + (readable - darkest) * t * t - lab.l);
    return wordOf(lab);
}

// A colour at a time through FUNCTION, the last ones remembered: line art
// has few, and one after the other.
template<uint32_t function(int, int, int)> class Remembered {
public:
    uint32_t operator()(uint32_t rgb)
    {
        uint32_t& key = m_keys[(rgb * 2654435761u) >> 24];
        uint32_t& value = m_values[&key - m_keys];
        if (key != (rgb | 0x1000000)) {
            key = rgb | 0x1000000;
            value = function((rgb >> 16) & 255, (rgb >> 8) & 255, rgb & 255);
        }
        return value;
    }

private:
    uint32_t m_keys[256] = { };
    uint32_t m_values[256] = { };
};

static inline uint32_t premultiplied(uint32_t rgb, int alpha)
{
    if (alpha == 255)
        return 0xff000000 | rgb;
    uint32_t r = (((rgb >> 16) & 255) * alpha + 127) / 255;
    uint32_t g = (((rgb >> 8) & 255) * alpha + 127) / 255;
    uint32_t b = ((rgb & 255) * alpha + 127) / 255;
    return static_cast<uint32_t>(alpha) << 24 | r << 16 | g << 8 | b;
}

static inline uint32_t swappedIf(uint32_t word, bool swapped)
{
    return swapped ? (word & 0xff00ff00) | ((word >> 16) & 255) | ((word & 255) << 16) : word;
}

// --- Drawings on paper ---------------------------------------------------

// A pixel of a drawing without its paper. Of a colour's three parts (white
// what all channels have, black what no channel has, and the pure hue
// between them) the white is the paper: transparent. The black is ink:
// light now. The hue stays, with some light added where it is a dark one
// (blue most). All of it is linear, so what lay between ink and paper (a
// letter's rim, a tint) lies between the light ink and nothing: no halo.
static inline uint32_t turned(int r, int g, int b)
{
    int white = std::min(r, std::min(g, b));
    int black = 255 - std::max(r, std::max(g, b));
    int alpha = 255 - white;
    int hue = alpha - black;
    r -= white;
    g -= white;
    b -= white;
    int lack = 118 * hue - (54 * r + 183 * g + 19 * b);
    int light = (black * 236 + std::max(0, lack)) >> 8;
    r = std::min(alpha, r + light);
    g = std::min(alpha, g + light);
    b = std::min(alpha, b + light);
    return static_cast<uint32_t>(alpha) << 24 | r << 16 | g << 8 | b;
}

static void cookDrawing(const MlxDarkPixels& source, const MlxDarkRecipe& recipe, uint32_t* result, int stride)
{
    // (Nearly paper is paper: a JPEG's dirt would show on the dark ground.)
    uint8_t level[3][256];
    for (int i = 0; i < 3; ++i) {
        int full = std::max(200, static_cast<int>((recipe.paper >> (16 - 8 * i)) & 255) - 6);
        for (int value = 0; value < 256; ++value)
            level[i][value] = static_cast<uint8_t>(std::min(255, (value * 255 + full / 2) / full));
    }
    for (int y = 0; y < source.height; ++y) {
        const uint32_t* from = source.words + static_cast<size_t>(y) * source.stride;
        uint32_t* to = result + static_cast<size_t>(y) * stride;
        uint32_t last = 0;
        uint32_t made = 0;
        bool first = true;
        for (int x = 0; x < source.width; ++x) {
            uint32_t word = from[x];
            if (word != last || first) {
                first = false;
                last = word;
                Channels c = channelsOf(word, source.swapped);
                if (!source.opaque && c.a < 255) {
                    // (Over its paper, as the author's page shows it.)
                    int rest = 255 - c.a;
                    if (!source.premultiplied) {
                        c.r = c.r * c.a / 255;
                        c.g = c.g * c.a / 255;
                        c.b = c.b * c.a / 255;
                    }
                    c.r = std::min(255, c.r + rest);
                    c.g = std::min(255, c.g + rest);
                    c.b = std::min(255, c.b + rest);
                }
                made = swappedIf(turned(level[0][c.r], level[1][c.g], level[2][c.b]), source.swapped);
            }
            to[x] = made;
        }
    }
}

// --- Art on transparency -------------------------------------------------

// The dark parts of a picture that hang together (side by side or corner to
// corner), each with what it borders on: nothing (the page's ground), or
// other, lighter colours of the picture.
class DarkParts {
public:
    using Place = MlxDarkInks::Place;
    static constexpr Place Open = Place::Open;
    static constexpr Place Mixed = Place::Mixed;
    static constexpr Place Inside = Place::Inside;
    static constexpr Place Plate = Place::Plate;

    DarkParts(int width, int height)
        : m_width(width)
        , m_labels(static_cast<size_t>(width) * height)
        , m_parents { 0 }
        , m_parts(1)
    {
    }

    // Row by row, from the left: a dark pixel.
    void add(int x, int y)
    {
        uint32_t* here = &m_labels[static_cast<size_t>(y) * m_width + x];
        uint32_t label = 0;
        auto join = [&](uint32_t other) {
            if (!other || other == label)
                return;
            other = root(other);
            if (label && label != other) {
                m_parents[std::max(label, other)] = std::min(label, other);
                label = std::min(label, other);
            } else
                label = other;
        };
        if (x)
            join(here[-1]);
        if (y) {
            const uint32_t* above = here - m_width;
            join(above[0]);
            if (x)
                join(above[-1]);
            if (x + 1 < m_width)
                join(above[1]);
        }
        if (!label) {
            label = static_cast<uint32_t>(m_parents.size());
            m_parents.push_back(label);
            m_parts.push_back({ });
            m_parts.back().box = { x, y, x, y };
        }
        *here = label;
        Part& part = m_parts[label];
        ++part.size;
        part.box.left = std::min(part.box.left, x);
        part.box.right = std::max(part.box.right, x);
        part.box.bottom = y;
    }

    uint32_t at(size_t index) const { return m_labels[index]; }
    void borders(uint32_t label, bool open)
    {
        Part& part = m_parts[label];
        ++(open ? part.open : part.closed);
    }

    // COLORFUL: a picture of many colours, seen by its light ones.
    // ISSTRIPE: of a part's box, see ArtMap.
    template<typename Function> void finish(bool colorful, const Function& isStripe)
    {
        const int height = static_cast<int>(m_labels.size() / m_width);
        // Of a letter.
        const uint32_t largest = std::max<uint32_t>(16, static_cast<uint32_t>(m_labels.size() / 80));
        const int tallest = std::max(12, height / 4);
        // Of a line, half of it.
        const uint32_t broad = std::max(2, std::min(m_width, height) / 40);
        for (uint32_t i = static_cast<uint32_t>(m_parents.size()); i-- > 1;) {
            uint32_t to = root(i);
            if (to != i) {
                m_parts[to].open += m_parts[i].open;
                m_parts[to].closed += m_parts[i].closed;
                m_parts[to].size += m_parts[i].size;
                m_parts[to].box = m_parts[to].box.with(m_parts[i].box);
            }
        }
        // (A part's root comes before the rest of it.)
        for (uint32_t i = 1; i < m_parents.size(); ++i) {
            Part& part = m_parts[i];
            if (root(i) != i) {
                part = m_parts[root(i)];
                continue;
            }
            const uint32_t all = part.open + part.closed;
            const uint32_t whole = static_cast<uint32_t>(part.box.width()) * part.box.height();
            part.place = part.closed * 25 >= all * 23 && all ? Inside : part.closed * 10 >= all * 3 && all ? Mixed : Open;
            const bool open = part.place == Open;
            if (open && part.size * 10 >= whole * 9 && isStripe(part.box))
                part.place = Mixed;
            else if (colorful && part.place == Mixed)
                part.place = Inside;
            else if (colorful && open && part.size >= all * broad)
                part.place = Mixed;
            else if (part.place == Mixed && part.size * 2 >= m_labels.size() && part.size * 10 >= whole * 6)
                part.place = Plate;
            part.letter = part.place == Open && part.size <= largest && part.box.height() <= tallest;
            m_letters += part.letter && part.size >= 3;
        }
    }
    Place place(size_t index) const { return m_parts[m_labels[index]].place; }
    Place placeOfPart(uint32_t part) const { return m_parts[part].place; }
    // Whether it is a letter's, and how many letters there are.
    bool isLetter(size_t index) const { return m_parts[m_labels[index]].letter; }
    unsigned letters() const { return m_letters; }

    // (Its last pixels included.)
    struct Box {
        int left, top, right, bottom;
        int width() const { return right - left + 1; }
        int height() const { return bottom - top + 1; }
        Box with(const Box& other) const { return { std::min(left, other.left), std::min(top, other.top), std::max(right, other.right), std::max(bottom, other.bottom) }; }
    };
    // The part of a dark pixel: its number, box and size.
    uint32_t part(size_t index) { return root(m_labels[index]); }
    const Box& box(uint32_t part) const { return m_parts[part].box; }
    uint32_t size(uint32_t part) const { return m_parts[part].size; }

private:
    struct Part {
        uint32_t open { 0 };
        uint32_t closed { 0 };
        uint32_t size { 0 };
        Box box { };
        Place place { Open };
        bool letter { false };
    };

    uint32_t root(uint32_t label)
    {
        while (m_parents[label] != label) {
            m_parents[label] = m_parents[m_parents[label]];
            label = m_parents[label];
        }
        return label;
    }

    int m_width;
    std::vector<uint32_t> m_labels;
    std::vector<uint32_t> m_parents;
    std::vector<Part> m_parts;
    unsigned m_letters { 0 };
};

// Line art's pixels sorted. A letter lies on the page: it turns light. A
// badge has a sign in its dark, or dark round its colours: its dark only
// comes off the ground, or the two would run into one. A dark sign inside
// a colour stays: it is read against that.
struct ArtMap {
    enum Kind : uint8_t {
        Nothing,
        Dark,
        Other,
        Faint, // Lighter, but see-through: a line's rim.
        Matte, // A dark line's rim that was mixed with white, not with nothing.
    };
    DarkParts parts;
    std::vector<uint8_t> kinds;
    // A matte pixel's line: the darkest pixel beside it.
    std::vector<uint32_t> lines;

    explicit ArtMap(const MlxDarkPixels& source)
        : parts(source.width, source.height)
        , kinds(static_cast<size_t>(source.width) * source.height)
    {
        const int width = source.width;
        const int height = source.height;
        std::vector<Pixel> row(width);
        uint32_t last = 0;
        bool lastDark = false;
        size_t soft = 0, solid = 0, dark = 0;
        // Its colours, eight steps a channel.
        uint32_t colors[512] = { };
        uint32_t* color = colors;
        for (int y = 0; y < height; ++y) {
            readRow(source, y, row.data());
            uint8_t* kind = kinds.data() + static_cast<size_t>(y) * width;
            for (int x = 0; x < width; ++x) {
                const Pixel& p = row[x];
                if (p.a < 48)
                    continue;
                uint32_t rgb = static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b | 0x1000000;
                if (rgb != last) {
                    last = rgb;
                    lastDark = isDark(p.r, p.g, p.b);
                    color = &colors[p.r >> 5 << 6 | p.g >> 5 << 3 | p.b >> 5];
                }
                kind[x] = lastDark ? Dark : p.a < 224 ? Faint : Other;
                if (p.a < 250)
                    ++soft;
                else {
                    ++solid;
                    ++*color;
                }
                if (lastDark) {
                    ++dark;
                    parts.add(x, y);
                }
            }
        }
        if (soft * 50 < solid)
            findMatte(source);
        for (int y = 0; y < height; ++y) {
            const uint8_t* kind = kinds.data() + static_cast<size_t>(y) * width;
            for (int x = 0; x < width; ++x) {
                if (kind[x] != Dark)
                    continue;
                uint32_t label = parts.at(static_cast<size_t>(y) * width + x);
                auto border = [&](bool inside, ptrdiff_t step) {
                    uint8_t beside = inside ? kind[x + step] : static_cast<uint8_t>(Nothing);
                    if (beside != Dark)
                        parts.borders(label, beside != Other);
                };
                border(x > 0, -1);
                border(x + 1 < width, 1);
                border(y > 0, -static_cast<ptrdiff_t>(width));
                border(y + 1 < height, width);
            }
        }
        // (Greys are no colours.)
        int many = 0;
        for (int i = 0; i < 512; ++i) {
            int r = i >> 6, g = i >> 3 & 7, b = i & 7;
            many += colors[i] * 100 >= solid && colors[i] && std::max({ r, g, b }) - std::min({ r, g, b }) >= 2;
        }
        parts.finish(many >= 5 && dark * 5 < (soft + solid) * 2, [&](const DarkParts::Box& box) { return isStripe(source, box); });
    }

private:
    // A flag's black stripe: along one whole side of BOX lies a lighter one
    // of its own length and about its breadth.
    bool isStripe(const MlxDarkPixels& source, const DarkParts::Box& box) const
    {
        const int width = source.width;
        const int height = source.height;
        if (box.width() < 2 || box.height() < 2)
            return false;
        // Its colour (0: nothing there, or a dark one).
        auto at = [&](int x, int y) -> uint32_t {
            if (x < 0 || y < 0 || x >= width || y >= height || kinds[static_cast<size_t>(y) * width + x] != Other)
                return 0;
            return source.words[static_cast<size_t>(y) * source.stride + x] | 0xff000000;
        };
        for (int side = 0; side < 4; ++side) {
            const bool across = side & 1; // Beside it, not above or below.
            const bool after = side & 2;
            const int length = across ? box.height() : box.width();
            const int breadth = across ? box.width() : box.height();
            const int from = across ? box.top : box.left;
            const int edge = across ? (after ? box.right : box.left) : (after ? box.bottom : box.top);
            auto beside = [&](int along, int away) {
                int out = after ? edge + away : edge - away;
                return across ? at(out, along) : at(along, out);
            };
            // (Between two colours lies a row of both.)
            const int near = breadth >= 4 ? 2 : 1;
            const uint32_t color = beside(from + length / 2, near);
            if (!color)
                continue;
            auto same = [&](int along, int away) {
                uint32_t other = beside(along, away);
                return other && apart(other, color) <= 24;
            };
            int touching = 0;
            for (int i = from; i < from + length; ++i)
                touching += same(i, near);
            int deep = near;
            while (deep <= breadth * 2 && same(from + length / 2, deep))
                ++deep;
            if (touching * 100 >= length * 85 && deep * 10 >= breadth * 4 && deep * 10 <= breadth * 17 && !same(from - 2, near) && !same(from + length + 1, near))
                return true;
        }
        return false;
    }

    // An old picture without half transparent pixels: its lines' rims are
    // grey, made for a white page.
    void findMatte(const MlxDarkPixels& source)
    {
        const int width = source.width;
        const int height = source.height;
        std::vector<Pixel> pixels(kinds.size());
        for (int y = 0; y < height; ++y)
            readRow(source, y, pixels.data() + static_cast<size_t>(y) * width);
        for (size_t i = 0; i < pixels.size(); ++i) {
            const Pixel& p = pixels[i];
            int least = smallest(p);
            if (p.a < 48 || largest(p) - least > 40 || least < 24 || least == 255)
                continue;
            int x = static_cast<int>(i % width), y = static_cast<int>(i / width);
            bool nothing = false;
            size_t line = i;
            for (int down = std::max(0, y - 1); down <= std::min(height - 1, y + 1); ++down) {
                for (int across = std::max(0, x - 1); across <= std::min(width - 1, x + 1); ++across) {
                    size_t j = static_cast<size_t>(down) * width + across;
                    if (pixels[j].a < 48)
                        nothing = true;
                    else if (smallest(pixels[j]) < smallest(pixels[line]))
                        line = j;
                }
            }
            if (nothing && smallest(pixels[line]) + 24 <= least && isDark(pixels[line].r, pixels[line].g, pixels[line].b)) {
                if (lines.empty())
                    lines.resize(kinds.size());
                kinds[i] = Matte;
                lines[i] = static_cast<uint32_t>(line);
            }
        }
    }
    static int smallest(const Pixel& p) { return std::min(p.r, std::min(p.g, p.b)); }
    static int largest(const Pixel& p) { return std::max(p.r, std::max(p.g, p.b)); }
};

// LETTERS: only the writing in it, the rest stays.
static void cookArt(const MlxDarkPixels& source, uint32_t* result, int stride, bool letters = false)
{
    const int width = source.width;
    const int height = source.height;
    ArtMap map(source);
    const auto& kinds = map.kinds;
    const auto& parts = map.parts;
    // (A few specks are no writing.)
    const bool none = letters && parts.letters() < 5;
    if (none && source.premultiplied) {
        for (int y = 0; y < height; ++y)
            std::copy_n(source.words + static_cast<size_t>(y) * source.stride, width, result + static_cast<size_t>(y) * stride);
        return;
    }
    std::vector<Pixel> row(width);
    Remembered<lifted> lift;
    Remembered<raised> raise;
    Remembered<raisedPlate> raisePlate;
    auto changed = [&](size_t i, uint32_t rgb) {
        if (letters)
            return !none && parts.isLetter(i) ? lift(rgb) : rgb;
        switch (parts.place(i)) {
        case DarkParts::Open:
            return lift(rgb);
        case DarkParts::Mixed:
            return raise(rgb);
        case DarkParts::Plate:
            return raisePlate(rgb);
        case DarkParts::Inside:
            break;
        }
        return rgb;
    };
    for (int y = 0; y < height; ++y) {
        readRow(source, y, row.data());
        uint32_t* to = result + static_cast<size_t>(y) * stride;
        for (int x = 0; x < width; ++x) {
            const Pixel& p = row[x];
            if (!p.a) {
                to[x] = 0;
                continue;
            }
            uint32_t rgb = static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b;
            int alpha = p.a;
            size_t i = static_cast<size_t>(y) * width + x;
            if (kinds[i] == ArtMap::Dark)
                rgb = changed(i, rgb);
            else if (kinds[i] == ArtMap::Matte) {
                // As much of the line as there is on white.
                size_t line = map.lines[i];
                Channels c = channelsOf(source.words[line / width * source.stride + line % width], source.swapped);
                uint32_t before = static_cast<uint32_t>(c.r) << 16 | c.g << 8 | c.b;
                uint32_t now = changed(line, before);
                if (now != before) {
                    rgb = now;
                    alpha = 255 - std::min(p.r, std::min(p.g, p.b));
                }
            } else if (kinds[i] == ArtMap::Nothing) {
                // A rim's faintest pixel: as the dark one beside it.
                size_t beside = i;
                for (ptrdiff_t step : { x ? ptrdiff_t(-1) : 0, x + 1 < width ? ptrdiff_t(1) : 0, y ? -ptrdiff_t(width) : 0, y + 1 < height ? ptrdiff_t(width) : 0 }) {
                    if (kinds[i + step] == ArtMap::Dark)
                        beside = i + step;
                }
                if (beside != i)
                    rgb = changed(beside, rgb);
                else if (!letters)
                    rgb = lift(rgb);
            }
            to[x] = swappedIf(premultiplied(rgb, alpha), source.swapped);
        }
    }
}

// Line art that is painted anew all the time (a canvas in motion): each
// colour by itself.
static void cookArtQuickly(const MlxDarkPixels& source, uint32_t* result, int stride)
{
    Remembered<lifted> lift;
    std::vector<Pixel> row(source.width);
    for (int y = 0; y < source.height; ++y) {
        readRow(source, y, row.data());
        const uint32_t* from = source.words + static_cast<size_t>(y) * source.stride;
        uint32_t* to = result + static_cast<size_t>(y) * stride;
        uint32_t last = 0;
        uint32_t made = 0;
        for (int x = 0; x < source.width; ++x) {
            if (from[x] != last) {
                last = from[x];
                const Pixel& p = row[x];
                made = swappedIf(premultiplied(lift(static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b), p.a), source.swapped);
            }
            to[x] = made;
        }
    }
}

MlxDarkInks mlxDarkInks(const MlxDarkPixels& source)
{
    MlxDarkInks result;
    if (source.opaque || source.width <= 0 || source.height <= 0)
        return result;
    ArtMap map(source);
    struct Vote {
        uint32_t color { 0 };
        uint32_t count[MlxDarkInks::places] { };
        uint32_t all() const { return std::accumulate(count, count + MlxDarkInks::places, 0u); }
    };
    std::vector<Vote> votes;
    // Which parts of some size have which of the colours, and how much.
    std::unordered_map<uint64_t, uint32_t> shares;
    const uint32_t some = static_cast<uint32_t>(map.kinds.size() / 1000);
    std::vector<Pixel> row(source.width);
    for (int y = 0; y < source.height; ++y) {
        readRow(source, y, row.data());
        for (int x = 0; x < source.width; ++x) {
            size_t i = static_cast<size_t>(y) * source.width + x;
            const Pixel& p = row[x];
            if (map.kinds[i] != ArtMap::Dark || p.a < 250)
                continue;
            uint32_t rgb = static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b;
            Vote* vote = nullptr;
            for (auto& known : votes) {
                if (apart(known.color, rgb) <= 6) {
                    vote = &known;
                    break;
                }
            }
            if (!vote) {
                if (votes.size() >= 64)
                    continue;
                votes.push_back({ rgb });
                vote = &votes.back();
            }
            auto place = map.parts.place(i);
            ++vote->count[static_cast<int>(place)];
            uint32_t part = map.parts.part(i);
            if (map.parts.size(part) > some)
                ++shares[static_cast<uint64_t>(vote - votes.data()) << 32 | part];
        }
    }
    // (In doubt the line that would vanish decides.)
    auto placeOf = [](const Vote& vote) {
        return vote.count[0] * 4 >= vote.all() ? MlxDarkInks::Place::Open : static_cast<MlxDarkInks::Place>(std::max_element(vote.count + 1, vote.count + MlxDarkInks::places) - vote.count);
    };
    // Where the picture says otherwise than the colour, the largest first.
    std::vector<std::pair<uint32_t, MlxDarkInks::Spot>> spots;
    for (auto& [key, share] : shares) {
        const auto& vote = votes[key >> 32];
        const uint32_t part = static_cast<uint32_t>(key);
        auto place = map.parts.placeOfPart(part);
        if (place == placeOf(vote) || share * 4 < map.parts.size(part))
            continue;
        const auto& box = map.parts.box(part);
        const float across = 1.f / source.width, down = 1.f / source.height;
        spots.push_back({ share, { { (box.left - 1) * across, (box.top - 1) * down, (box.right + 2) * across, (box.bottom + 2) * down }, vote.color, place } });
    }
    std::sort(spots.begin(), spots.end(), [](const auto& one, const auto& other) { return one.first > other.first; });
    for (size_t i = 0; i < spots.size() && i < MlxDarkInks::most; ++i)
        result.spots.push_back(spots[i].second);
    std::sort(votes.begin(), votes.end(), [](const Vote& one, const Vote& other) { return one.all() > other.all(); });
    for (auto& vote : votes) {
        if (result.count == MlxDarkInks::most)
            break;
        result.inks[result.count++] = { vote.color, placeOf(vote) };
    }
    return result;
}

// --- Things photographed on white ----------------------------------------

// The light behind a dark thing: a soft grey, strongest in the middle,
// nothing at the picture's edge.
class Backlight {
public:
    Backlight(int width, int height, int strength)
        : m_across(profile(width))
        , m_down(profile(height))
        , m_strength(strength)
    {
    }

    int at(int x, int y) const { return m_across[x] * m_down[y] / 255 * m_strength / 255; }

    // The premultiplied WORD (0xAARRGGBB) over it.
    static uint32_t under(uint32_t word, int light)
    {
        int rest = 255 - static_cast<int>(word >> 24);
        if (!rest || !light)
            return word;
        light = light * rest / 255;
        return word + (static_cast<uint32_t>(light) << 24 | static_cast<uint32_t>(light * 84 / 255) << 16 | static_cast<uint32_t>(light * 88 / 255) << 8 | static_cast<uint32_t>(light * 101 / 255));
    }

private:
    static std::vector<uint8_t> profile(int length)
    {
        std::vector<uint8_t> result(length);
        float edge = std::max(2.f, length * 0.4f);
        for (int i = 0; i < length; ++i) {
            float t = std::min(1.f, std::min(i + 0.5f, length - i - 0.5f) / edge);
            result[i] = static_cast<uint8_t>(255 * t * t * (3 - 2 * t));
        }
        return result;
    }

    std::vector<uint8_t> m_across;
    std::vector<uint8_t> m_down;
    int m_strength;
};

static int leastOf(uint32_t rgb) { return static_cast<int>(std::min((rgb >> 16) & 255, std::min((rgb >> 8) & 255, rgb & 255))); }

// What is seen through the thing (between a headphone's shells, a chair's
// legs): a piece of the paper itself, nothing in it, not just a gleam. A
// white with something printed on it is a label; and where such are more
// than the pieces without, all stay (a chart's field in its frame).
static bool findHoles(const std::vector<Pixel>& pixels, int width, int height, uint32_t paper, std::vector<uint8_t>& ground, uint8_t white)
{
    const size_t count = pixels.size();
    const int low = leastOf(paper);
    const size_t least = std::max<size_t>(24, count / 700);
    std::vector<uint8_t> seen(count);
    std::vector<uint32_t> part, taken;
    size_t kept = 0;
    // (A JPEG's dirt lies in it as it does round the thing.)
    auto isWithin = [&](size_t i, int tolerance) {
        const Pixel& p = pixels[i];
        return std::min(p.r, std::min(p.g, p.b)) >= low - tolerance;
    };
    auto isPaper = [&](size_t i) { return isWithin(i, 9); };
    for (size_t start = 0; start < count; ++start) {
        if (ground[start] || seen[start] || !isPaper(start))
            continue;
        part.assign(1, static_cast<uint32_t>(start));
        seen[start] = 1;
        // (Beside the ground: a shadow's border, no hole.)
        bool open = false;
        for (size_t at = 0; at < part.size(); ++at) {
            size_t i = part[at];
            int x = static_cast<int>(i % width);
            for (ptrdiff_t step : { x ? ptrdiff_t(-1) : 0, x + 1 < width ? ptrdiff_t(1) : 0, i >= static_cast<size_t>(width) ? -ptrdiff_t(width) : 0, i + width < count ? ptrdiff_t(width) : 0 }) {
                size_t next = i + step;
                open |= ground[next] && !seen[next];
                if (!ground[next] && !seen[next] && isPaper(next)) {
                    seen[next] = 1;
                    part.push_back(static_cast<uint32_t>(next));
                }
            }
        }
        size_t clean = 0;
        for (uint32_t i : part)
            clean += isWithin(i, 2);
        if (open || part.size() < least || part.size() * 4 > count || clean * 5 < part.size() * 3)
            continue;
        for (uint32_t i : part)
            ground[i] = white;
        // Euler's number by corners: pieces less the holes in them.
        int ones = 0, threes = 0, diagonals = 0;
        auto inside = [&](int x, int y) { return x >= 0 && y >= 0 && x < width && y < height && ground[static_cast<size_t>(y) * width + x] == white && seen[static_cast<size_t>(y) * width + x] == 1; };
        for (uint32_t i : part) {
            // (Each corner of a pixel, counted by the first of the four
            // pixels round it that belongs.)
            int x = static_cast<int>(i % width), y = static_cast<int>(i / width);
            for (int down = 0; down <= 1; ++down) {
                for (int across = 0; across <= 1; ++across) {
                    int left = x - 1 + across, top = y - 1 + down;
                    bool four[4] = { inside(left, top), inside(left + 1, top), inside(left, top + 1), inside(left + 1, top + 1) };
                    int mine = (y - top) * 2 + (x - left);
                    if (std::find(four, four + mine, true) != four + mine)
                        continue;
                    int all = four[0] + four[1] + four[2] + four[3];
                    ones += all == 1;
                    threes += all == 3;
                    diagonals += all == 2 && four[0] == four[3];
                }
            }
        }
        int holes = 1 - (ones - threes + 2 * diagonals) / 4;
        // (A wire across it, a speck: few for so much white.)
        const bool label = holes > static_cast<int>(part.size() / 500);
        for (uint32_t i : part) {
            seen[i] = 2;
            if (label)
                ground[i] = 0;
        }
        if (label)
            kept += part.size();
        else
            taken.insert(taken.end(), part.begin(), part.end());
    }
    if (kept > taken.size()) {
        for (uint32_t i : taken)
            ground[i] = 0;
        return false;
    }
    return !taken.empty();
}

// Of a thing's picture: the thing, the white round it, the shadow on that.
enum : uint8_t { Thing = 0, White = 1, Shadow = 2 };

static inline int least(const Pixel& p) { return std::min(p.r, std::min(p.g, p.b)); }
static inline int most(const Pixel& p) { return std::max(p.r, std::max(p.g, p.b)); }

// From the picture's edge inwards, and from what is White already: what is
// within TOLERANCE of the paper, whose least channel is LOW.
static void floodPaper(const std::vector<Pixel>& pixels, int width, int height, int low, int tolerance, std::vector<uint8_t>& ground)
{
    const size_t count = pixels.size();
    std::vector<uint32_t> stack;
    for (size_t i = 0; i < count; ++i) {
        if (ground[i])
            stack.push_back(static_cast<uint32_t>(i));
    }
    auto enter = [&](size_t i) {
        if (ground[i] == Thing && least(pixels[i]) >= low - tolerance && most(pixels[i]) - least(pixels[i]) <= tolerance + 3) {
            ground[i] = White;
            stack.push_back(static_cast<uint32_t>(i));
        }
    };
    for (int x = 0; x < width; ++x) {
        enter(x);
        enter(count - width + x);
    }
    for (int y = 0; y < height; ++y) {
        enter(static_cast<size_t>(y) * width);
        enter(static_cast<size_t>(y) * width + width - 1);
    }
    while (!stack.empty()) {
        size_t i = stack.back();
        stack.pop_back();
        int x = static_cast<int>(i % width);
        if (x > 0)
            enter(i - 1);
        if (x + 1 < width)
            enter(i + 1);
        if (i >= static_cast<size_t>(width))
            enter(i - width);
        if (i + width < count)
            enter(i + width);
    }
}

// Whether what is not GROUND fills its box.
static bool isCard(int width, int height, const std::vector<uint8_t>& ground)
{
    int left = width, right = -1, top = height, bottom = -1;
    size_t size = 0;
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            if (ground[static_cast<size_t>(y) * width + x])
                continue;
            ++size;
            left = std::min(left, x);
            right = std::max(right, x);
            top = std::min(top, y);
            bottom = y;
        }
    }
    return size && size * 100 > static_cast<size_t>(right - left + 1) * (bottom - top + 1) * 97;
}

// The white around the thing found from the picture's edge inwards, with
// the soft shadow that lies on it; true when the thing's outline is clear.
static bool findGround(const std::vector<Pixel>& pixels, int width, int height, uint32_t paper, std::vector<uint8_t>& ground, bool& holes)
{
    const size_t count = pixels.size();
    const int low = leastOf(paper);
    ground.assign(count, Thing);
    auto least = [&](size_t i) { return WebCore::least(pixels[i]); };
    auto most = [&](size_t i) { return WebCore::most(pixels[i]); };
    // First what is the paper's very white, then what is nearly: a JPEG's
    // dirt beside the thing.
    auto flood = [&](int tolerance) { floodPaper(pixels, width, height, low, tolerance, ground); };
    flood(3);
    // (A card's white letters are no holes in it.)
    if (holes)
        holes = !isCard(width, height, ground) && findHoles(pixels, width, height, paper, ground, White);
    std::vector<uint8_t> certain(ground);
    flood(9);
    // (Where the second went further by more than such dirt does, it is in
    // something white: a mattress, a basin. That is not cut out.)
    size_t broad = 0;
    for (int y = 3; y + 3 < height; ++y) {
        for (int x = 3; x + 3 < width; ++x) {
            size_t i = static_cast<size_t>(y) * width + x;
            auto further = [&](size_t j) { return ground[j] && !certain[j]; };
            broad += further(i) && further(i - 3) && further(i + 3) && further(i - 3 * width) && further(i + 3 * width) && further(i - 2 - 2 * width) && further(i + 2 + 2 * width);
        }
    }
    // Or it is a shadow's faint border, where the paper has no such dirt:
    // then what is certain is all there is.
    if (broad * 2500 > count) {
        size_t paperPixels = 0, clean = 0;
        for (size_t i = 0; i < count; ++i) {
            if (certain[i]) {
                ++paperPixels;
                clean += least(i) >= low - 1 && most(i) - least(i) <= 1;
            }
        }
        // (Of a small one some lies in what is certain.)
        if (clean * 200 < paperPixels * (broad * 400 > count ? 195 : 191))
            return false;
        ground = certain;
    }
    // What is left over of the dirt: specks.
    std::vector<uint32_t> rim;
    std::vector<uint8_t> seen(count);
    for (size_t i = 0; i < count; ++i) {
        if (!ground[i])
            continue;
        int x = static_cast<int>(i % width);
        for (ptrdiff_t step : { x + 1 < width ? ptrdiff_t(1) : 0, x ? ptrdiff_t(-1) : 0, i + width < count ? ptrdiff_t(width) : 0, i >= static_cast<size_t>(width) ? -ptrdiff_t(width) : 0 }) {
            size_t start = i + step;
            if (ground[start] || seen[start])
                continue;
            constexpr size_t speck = 14;
            std::vector<uint32_t> found { static_cast<uint32_t>(start) };
            seen[start] = 1;
            int darkest = 255;
            for (size_t at = 0; at < found.size() && found.size() <= speck; ++at) {
                size_t j = found[at];
                darkest = std::min<int>(darkest, least(j));
                int column = static_cast<int>(j % width);
                for (int down = -1; down <= 1; ++down) {
                    for (int across = -1; across <= 1; ++across) {
                        if (column + across < 0 || column + across >= width || (!down && !across))
                            continue;
                        ptrdiff_t next = static_cast<ptrdiff_t>(j) + down * static_cast<ptrdiff_t>(width) + across;
                        if (next < 0 || static_cast<size_t>(next) >= count || ground[next] || seen[next])
                            continue;
                        seen[next] = 1;
                        found.push_back(static_cast<uint32_t>(next));
                    }
                }
            }
            if (found.size() <= speck && darkest > 190) {
                for (uint32_t j : found)
                    ground[j] = White;
            }
        }
    }
    for (size_t i = 0; i < count; ++i) {
        if (ground[i] != White)
            continue;
        int x = static_cast<int>(i % width);
        if ((x && !ground[i - 1]) || (x + 1 < width && !ground[i + 1]) || (i >= static_cast<size_t>(width) && !ground[i - width]) || (i + width < count && !ground[i + width]))
            rim.push_back(static_cast<uint32_t>(i));
    }

    // A shadow: grey, darker by little steps.
    std::vector<uint32_t> front = rim;
    size_t shadow = 0;
    while (!front.empty() && shadow * 6 < count) {
        std::vector<uint32_t> next;
        for (uint32_t i : front) {
            int x = static_cast<int>(i % width);
            int here = least(i);
            auto grow = [&](bool inside, size_t to) {
                if (!inside || ground[to] != Thing)
                    return;
                int there = least(to);
                if (most(to) - there > 14 || there < 110 || there > here + 1 || here - there > 6)
                    return;
                ground[to] = Shadow;
                ++shadow;
                next.push_back(static_cast<uint32_t>(to));
            };
            grow(x > 0, static_cast<size_t>(i) - 1);
            grow(x + 1 < width, static_cast<size_t>(i) + 1);
            grow(i >= static_cast<uint32_t>(width), static_cast<size_t>(i) - width);
            grow(static_cast<size_t>(i) + width < count, static_cast<size_t>(i) + width);
        }
        front.swap(next);
    }
    if (shadow * 6 >= count)
        return false;

    // The outline: two pixels into the thing it must be another colour
    // than the ground beside it, nearly all the way round (a white shirt's
    // is not: the ground would have run into it).
    size_t outline = 0, clear = 0;
    for (int y = 2; y + 2 < height; ++y) {
        for (int x = 2; x + 2 < width; ++x) {
            size_t i = static_cast<size_t>(y) * width + x;
            if (ground[i] != Thing || !(ground[i - 1] | ground[i + 1] | ground[i - width] | ground[i + width]))
                continue;
            ++outline;
            int beside = ground[i - 1] ? least(i - 1) : ground[i + 1] ? least(i + 1) : ground[i - width] ? least(i - width) : least(i + width);
            int darkest = least(i);
            for (int down = -2; down <= 2; ++down) {
                for (int across = -2; across <= 2; ++across) {
                    size_t j = i + static_cast<ptrdiff_t>(down) * width + across;
                    if (ground[j] == Thing)
                        darkest = std::min<int>(darkest, least(j));
                }
            }
            clear += beside - darkest >= 26;
        }
    }
    // (Much shadow and an outline with gaps: a white bed's folds.)
    return outline && clear * 100 >= outline * (shadow * 33 > count ? 98 : 93);
}

enum : uint8_t { Writing = 1, Rim = 2 };

// A thing without a clear outline (white on white, glass, a mattress) is
// not cut out: the whole picture stands in a pool of light that fades into
// the page. It covers all between the thing's parts, along the rows and
// down the columns, so a white that runs into the thing does it no harm.
class Pool {
public:
    Pool(const std::vector<Pixel>& pixels, int width, int height, uint32_t paper)
        : m_step(std::max(1, (std::max(width, height) + 159) / 160))
        , m_across((width + m_step - 1) / m_step)
        , m_down((height + m_step - 1) / m_step)
    {
        const int low = leastOf(paper);
        std::vector<uint8_t> ground(pixels.size());
        floodPaper(pixels, width, height, low, 14, ground);
        std::vector<uint16_t> things(static_cast<size_t>(m_across) * m_down);
        for (int y = 0; y < height; ++y) {
            for (int x = 0; x < width; ++x) {
                // (Dark, or with others round it: no speck of a JPEG's dirt.)
                size_t i = static_cast<size_t>(y) * width + x;
                if (ground[i])
                    continue;
                int beside = 5;
                if (least(pixels[i]) >= low - 40) {
                    beside = 0;
                    for (int line = std::max(0, y - 1); line <= std::min(height - 1, y + 1); ++line) {
                        for (int column = std::max(0, x - 1); column <= std::min(width - 1, x + 1); ++column)
                            beside += !ground[static_cast<size_t>(line) * width + column];
                    }
                }
                if (beside >= 5)
                    ++things[static_cast<size_t>(y / m_step) * m_across + x / m_step];
            }
        }
        std::vector<int> top(m_across, m_down), bottom(m_across, -1), left(m_down, m_across), right(m_down, -1);
        for (int y = 0; y < m_down; ++y) {
            for (int x = 0; x < m_across; ++x) {
                if (things[static_cast<size_t>(y) * m_across + x] * 8 < m_step * m_step)
                    continue;
                top[x] = std::min(top[x], y);
                bottom[x] = y;
                left[y] = std::min(left[y], x);
                right[y] = x;
            }
        }
        std::vector<float> whole(things.size());
        for (int y = 0; y < m_down; ++y) {
            for (int x = 0; x < m_across; ++x)
                whole[static_cast<size_t>(y) * m_across + x] = x >= left[y] && x <= right[y] && y >= top[x] && y <= bottom[x];
        }
        const int reach = std::max(1, std::min(m_across, m_down) / 8);
        auto near = whole;
        smooth(near, 1);
        widen(whole, reach);
        smooth(whole, reach);
        smooth(whole, reach);
        // The light ends before the picture does, but where the thing goes
        // on to its edge.
        m_light.resize(whole.size());
        auto risen = [&](int at, int length) {
            float t = std::min(1.f, (std::min(at, length - 1 - at) + 0.25f) / reach);
            return t * t * (3 - 2 * t);
        };
        for (int y = 0; y < m_down; ++y) {
            for (int x = 0; x < m_across; ++x) {
                size_t i = static_cast<size_t>(y) * m_across + x;
                m_light[i] = static_cast<uint8_t>(brightest * whole[i] * std::max(near[i], risen(x, m_across) * risen(y, m_down)) + 0.5f);
            }
        }
    }

    // The alpha to draw the pixel at X, Y with.
    int at(int x, int y) const
    {
        int column = std::clamp((x * 2 + 1 - m_step) * 128 / m_step, 0, (m_across - 1) * 256);
        int line = std::clamp((y * 2 + 1 - m_step) * 128 / m_step, 0, (m_down - 1) * 256);
        const uint8_t* one = m_light.data() + static_cast<size_t>(line >> 8) * m_across + (column >> 8);
        const uint8_t* other = (line >> 8) + 1 < m_down ? one + m_across : one;
        int next = (column >> 8) + 1 < m_across;
        column &= 255;
        line &= 255;
        return ((one[0] * (256 - column) + one[next] * column) * (256 - line) + (other[0] * (256 - column) + other[next] * column) * line) >> 16;
    }

private:
    static constexpr float brightest = 196;

    // The mean (or the most) of the cells within REACH, along both ways.
    template<typename Each> static void along(std::vector<float>& cells, int across, int down, const Each& each)
    {
        std::vector<float> line(std::max(across, down));
        for (int y = 0; y < down; ++y) {
            std::copy_n(cells.data() + static_cast<size_t>(y) * across, across, line.data());
            for (int x = 0; x < across; ++x)
                cells[static_cast<size_t>(y) * across + x] = each(line.data(), x, across);
        }
        for (int x = 0; x < across; ++x) {
            for (int y = 0; y < down; ++y)
                line[y] = cells[static_cast<size_t>(y) * across + x];
            for (int y = 0; y < down; ++y)
                cells[static_cast<size_t>(y) * across + x] = each(line.data(), y, down);
        }
    }
    void smooth(std::vector<float>& cells, int reach) const
    {
        along(cells, m_across, m_down, [reach](const float* line, int at, int length) {
            float sum = 0;
            for (int i = at - reach; i <= at + reach; ++i)
                sum += line[std::clamp(i, 0, length - 1)];
            return sum / (2 * reach + 1);
        });
    }
    void widen(std::vector<float>& cells, int reach) const
    {
        along(cells, m_across, m_down, [reach](const float* line, int at, int length) {
            return *std::max_element(line + std::max(0, at - reach), line + std::min(length, at + reach + 1));
        });
    }

    int m_step;
    int m_across;
    int m_down;
    std::vector<uint8_t> m_light;
};

// The writing beside a thing (a chart's numbers, a caption): many small
// dark parts without a colour. It turns as a drawing's.
static void findWriting(const std::vector<Pixel>& pixels, int width, int height, const std::vector<uint8_t>& ground, std::vector<uint8_t>& kinds)
{
    const size_t count = pixels.size();
    kinds.assign(count, 0);
    // (A wordmark's letters fill its height.)
    const int tallest = std::max(10, width > 3 * height ? height * 2 / 3 : height / 7);
    const size_t largest = std::max<size_t>({ 12, count / 300, static_cast<size_t>(width > 3 * height ? tallest * tallest / 3 : 0) });
    std::vector<uint8_t> seen(count);
    std::vector<uint32_t> part;
    std::vector<uint32_t> writing;
    unsigned parts = 0;
    for (size_t start = 0; start < count; ++start) {
        if (ground[start] || seen[start])
            continue;
        part.assign(1, static_cast<uint32_t>(start));
        seen[start] = 1;
        int top = height, bottom = 0, darkest = 255, colored = 0;
        for (size_t at = 0; at < part.size(); ++at) {
            size_t i = part[at];
            int x = static_cast<int>(i % width);
            int y = static_cast<int>(i / width);
            top = std::min(top, y);
            bottom = std::max(bottom, y);
            const Pixel& p = pixels[i];
            int least = std::min(p.r, std::min(p.g, p.b));
            int most = std::max(p.r, std::max(p.g, p.b));
            darkest = std::min(darkest, most);
            colored += most - least > 48;
            for (int down = -1; down <= 1; ++down) {
                for (int across = -1; across <= 1; ++across) {
                    int column = x + across, line = y + down;
                    if (column < 0 || column >= width || line < 0 || line >= height)
                        continue;
                    size_t next = static_cast<size_t>(line) * width + column;
                    if (!ground[next] && !seen[next]) {
                        seen[next] = 1;
                        part.push_back(static_cast<uint32_t>(next));
                    }
                }
            }
        }
        if (part.size() <= largest && bottom - top < tallest && darkest < 150 && static_cast<size_t>(colored) * 4 < part.size()) {
            ++parts;
            writing.insert(writing.end(), part.begin(), part.end());
        }
    }
    if (parts < 8)
        return;
    for (uint32_t i : writing)
        kinds[i] = Writing;
}

// The thing's pixels within two of the ground.
static void findRim(int width, int height, const std::vector<uint8_t>& ground, std::vector<uint8_t>& kinds)
{
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            size_t i = static_cast<size_t>(y) * width + x;
            if (!ground[i] || (x && x + 1 < width && y && y + 1 < height && ground[i - 1] && ground[i + 1] && ground[i - width] && ground[i + width]))
                continue;
            for (int down = std::max(0, y - 2); down <= std::min(height - 1, y + 2); ++down) {
                int reach = 2 - std::abs(down - y);
                for (int across = std::max(0, x - reach); across <= std::min(width - 1, x + reach); ++across)
                    kinds[static_cast<size_t>(down) * width + across] |= Rim;
            }
        }
    }
}

static void cookThing(const MlxDarkPixels& source, const MlxDarkRecipe& recipe, uint32_t* result, int stride)
{
    const int width = source.width;
    const int height = source.height;
    Backlight backlight(width, height, recipe.light);
    if (recipe.transparent) {
        cookArt(source, result, stride, true);
        for (int y = 0; y < height && recipe.light; ++y) {
            uint32_t* to = result + static_cast<size_t>(y) * stride;
            for (int x = 0; x < width; ++x)
                to[x] = swappedIf(Backlight::under(swappedIf(to[x], source.swapped), backlight.at(x, y)), source.swapped);
        }
        return;
    }
    std::vector<Pixel> pixels(static_cast<size_t>(width) * height);
    for (int y = 0; y < height; ++y)
        readRow(source, y, pixels.data() + static_cast<size_t>(y) * width, recipe.onPaper);
    std::vector<uint8_t> ground;
    // (The outline must hold without the holes, too: they are many clear
    // edges and hide a white ear.)
    bool holes = true, none = false;
    bool found = findGround(pixels, width, height, recipe.paper, ground, holes);
    if (holes) {
        std::vector<uint8_t> whole;
        bool foundWhole = findGround(pixels, width, height, recipe.paper, whole, none);
        if (!found || !foundWhole)
            ground.swap(whole);
        found = foundWhole;
    }
    if (!found) {
        const Pool pool(pixels, width, height, recipe.paper);
        for (int y = 0; y < height; ++y) {
            uint32_t* to = result + static_cast<size_t>(y) * stride;
            for (int x = 0; x < width; ++x) {
                const Pixel& p = pixels[static_cast<size_t>(y) * width + x];
                int alpha = pool.at(x, y);
                if (!source.opaque)
                    alpha = alpha * channelsOf(source.words[static_cast<size_t>(y) * source.stride + x], source.swapped).a / 255;
                to[x] = swappedIf(premultiplied(static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b, alpha), source.swapped);
            }
        }
        return;
    }
    std::vector<uint8_t> kinds;
    findWriting(pixels, width, height, ground, kinds);
    findRim(width, height, ground, kinds);
    const int low = leastOf(recipe.paper) - 4;
    for (int y = 0; y < height; ++y) {
        uint32_t* to = result + static_cast<size_t>(y) * stride;
        for (int x = 0; x < width; ++x) {
            size_t i = static_cast<size_t>(y) * width + x;
            const Pixel& p = pixels[i];
            uint32_t rgb = static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b;
            if (kinds[i] & Writing) {
                to[x] = swappedIf(turned(p.r, p.g, p.b), source.swapped);
                continue;
            }
            uint32_t word;
            int least = std::min(p.r, std::min(p.g, p.b));
            if (ground[i]) {
                // The ground: nothing; its shadow: black, as much as it darkens.
                word = static_cast<uint32_t>(std::max(0, (low - least) * 255 / low)) << 24;
            } else {
                word = 0xff000000 | rgb;
                if (!(kinds[i] & Rim)) {
                    to[x] = swappedIf(word, source.swapped);
                    continue;
                }
                // Its rim is thing and ground mixed: the thing's colour (the
                // darkest near by), as much as there is of it.
                const Pixel* inner = &p;
                int darkest = least;
                for (int down = std::max(0, y - 2); down <= std::min(height - 1, y + 2); ++down) {
                    for (int across = std::max(0, x - 2); across <= std::min(width - 1, x + 2); ++across) {
                        size_t j = static_cast<size_t>(down) * width + across;
                        if (ground[j])
                            continue;
                        const Pixel& other = pixels[j];
                        int value = std::min(other.r, std::min(other.g, other.b));
                        if (value < darkest) {
                            darkest = value;
                            inner = &other;
                        }
                    }
                }
                if (darkest < low - 24 && least > darkest) {
                    int alpha = std::clamp((low - least) * 255 / (low - darkest), 0, 255);
                    word = premultiplied(static_cast<uint32_t>(inner->r) << 16 | inner->g << 8 | inner->b, alpha);
                }
            }
            to[x] = swappedIf(Backlight::under(word, backlight.at(x, y)), source.swapped);
        }
    }
}

// --- The rest --------------------------------------------------------------

// The pattern's steps from its mean, a little smaller: the eye sees them
// better in the dark.
static uint32_t darkenedPattern(int r, int g, int b, const MlxDarkRecipe& recipe)
{
    auto step = [&](int value, int shift) {
        int mean = (recipe.mean >> shift) & 255;
        int color = (recipe.color >> shift) & 255;
        return static_cast<uint32_t>(std::clamp(color + (value - mean) * 7 / 10, 0, 255)) << shift;
    };
    return step(r, 16) | step(g, 8) | step(b, 0);
}

static void cookEach(const MlxDarkPixels& source, const MlxDarkRecipe& recipe, uint32_t* result, int stride)
{
    using Way = MlxDarkRecipe::Way;
    std::vector<Pixel> row(source.width);
    for (int y = 0; y < source.height; ++y) {
        readRow(source, y, row.data());
        uint32_t* to = result + static_cast<size_t>(y) * stride;
        for (int x = 0; x < source.width; ++x) {
            const Pixel& p = row[x];
            uint32_t word = 0;
            if (recipe.way == Way::Darken) {
                word = premultiplied(darkenedPattern(p.r, p.g, p.b, recipe), p.a);
            } else if (recipe.way == Way::Tint)
                word = premultiplied(recipe.color & 0xffffff, p.a);
            else {
                // (A plate: the code on white.)
                uint32_t rest = 255 - p.a;
                word = premultiplied(static_cast<uint32_t>(p.r) << 16 | p.g << 8 | p.b, p.a) + (rest << 24 | rest << 16 | rest << 8 | rest);
            }
            to[x] = swappedIf(word, source.swapped);
        }
    }
}

// RESULT on the recipe's sheet, where the picture itself is.
static void layOnSheet(const MlxDarkPixels& source, uint32_t sheet, uint32_t* result, int stride)
{
    const uint32_t under = swappedIf(sheet, source.swapped);
    for (int y = 0; y < source.height; ++y) {
        auto* from = source.words + static_cast<size_t>(y) * source.stride;
        auto* to = result + static_cast<size_t>(y) * stride;
        for (int x = 0; x < source.width; ++x) {
            uint32_t rest = 255 - (to[x] >> 24);
            if (!rest)
                continue;
            if (!source.opaque)
                rest = std::min(rest, from[x] >> 24);
            to[x] = rest == 255 ? under : to[x] + premultiplied(under & 0xffffff, static_cast<int>(rest));
        }
    }
}

void mlxCookDarkPixels(const MlxDarkPixels& source, const MlxDarkRecipe& recipe, uint32_t* result, int stride)
{
    using Way = MlxDarkRecipe::Way;
    switch (recipe.way) {
    case Way::Turn:
        cookDrawing(source, recipe, result, stride);
        break;
    case Way::Lift:
        if (recipe.quick)
            cookArtQuickly(source, result, stride);
        else
            cookArt(source, result, stride);
        break;
    case Way::CutOut:
        cookThing(source, recipe, result, stride);
        break;
    case Way::Darken:
    case Way::Tint:
    case Way::Plate:
        cookEach(source, recipe, result, stride);
        break;
    case Way::Leave:
    case Way::Calm:
    case Way::Flat:
        break;
    }
    if (recipe.sheet)
        layOnSheet(source, recipe.sheet, result, stride);
}

uint32_t mlxCookDarkColor(uint32_t color, const MlxDarkRecipe& recipe, uint32_t ground, const MlxDarkInks* inks, const MlxDarkBox* shape)
{
    int r = (color >> 16) & 255;
    int g = (color >> 8) & 255;
    int b = color & 255;
    uint32_t rgb = color & 0xffffff;
    switch (recipe.way) {
    case MlxDarkRecipe::Way::Lift: {
        if (!isDark(r, g, b))
            break;
        auto place = MlxDarkInks::Place::Open;
        for (int i = 0; inks && i < inks->count; ++i) {
            if (apart(inks->inks[i].color, rgb) <= 8) {
                place = inks->inks[i].place;
                break;
            }
        }
        if (inks && shape) {
            for (auto& spot : inks->spots) {
                if (apart(spot.color, rgb) <= 8 && shape->left >= spot.box.left && shape->top >= spot.box.top && shape->right <= spot.box.right && shape->bottom <= spot.box.bottom) {
                    place = spot.place;
                    break;
                }
            }
        }
        rgb = place == MlxDarkInks::Place::Open ? lifted(r, g, b) : place == MlxDarkInks::Place::Mixed ? raised(r, g, b) : place == MlxDarkInks::Place::Plate ? raisedPlate(r, g, b) : rgb;
        break;
    }
    case MlxDarkRecipe::Way::Turn: {
        // (Its paper is the ground now, opaque: what a shape covers stays
        // covered.)
        uint32_t made = turned(r, g, b);
        uint32_t rest = 255 - (made >> 24);
        rgb = (((made >> 16) & 255) + ((ground >> 16) & 255) * rest / 255) << 16 | (((made >> 8) & 255) + ((ground >> 8) & 255) * rest / 255) << 8 | ((made & 255) + (ground & 255) * rest / 255);
        break;
    }
    case MlxDarkRecipe::Way::Darken:
        rgb = darkenedPattern(r, g, b, recipe);
        break;
    case MlxDarkRecipe::Way::Tint:
        rgb = recipe.color & 0xffffff;
        break;
    default:
        break;
    }
    return (color & 0xff000000) | rgb;
}

const char* mlxDarkNatureName(MlxDarkNature nature)
{
    static const char* const names[] = { "unknown", "photo", "drawing", "thing", "art", "cutout", "texture", "shade", "veil", "plain", "code", "empty" };
    return names[static_cast<int>(nature)];
}

const char* mlxDarkWayName(MlxDarkRecipe::Way way)
{
    static const char* const names[] = { "leave", "calm", "lift", "turn", "cut-out", "darken", "tint", "plate", "flat" };
    return names[static_cast<int>(way)];
}

} // namespace WebCore

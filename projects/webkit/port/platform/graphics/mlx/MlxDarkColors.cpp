// The colours of a page that is painted dark (MlxDarkColors.h).
#include "config.h"
#include "MlxDarkColors.h"

#include <algorithm>
#include <cmath>

namespace WebCore {

// --- OKLab ---------------------------------------------------------------

static float toLinear(float c)
{
    return c <= 0.04045f ? c / 12.92f : std::pow((c + 0.055f) / 1.055f, 2.4f);
}

static float toEncoded(float c)
{
    return c <= 0.0031308f ? 12.92f * c : 1.055f * std::pow(c, 1 / 2.4f) - 0.055f;
}

struct Linear {
    float r, g, b;

    float luminance() const { return 0.2126f * r + 0.7152f * g + 0.0722f * b; }
    bool fits() const
    {
        constexpr float slack = 0.0002f;
        return r >= -slack && g >= -slack && b >= -slack && r <= 1 + slack && g <= 1 + slack && b <= 1 + slack;
    }
    Linear clamped() const { return { std::clamp(r, 0.f, 1.f), std::clamp(g, 0.f, 1.f), std::clamp(b, 0.f, 1.f) }; }
};

static Linear linearOf(float lightness, float a, float b)
{
    float l = lightness + 0.3963377774f * a + 0.2158037573f * b;
    float m = lightness - 0.1055613458f * a - 0.0638541728f * b;
    float s = lightness - 0.0894841775f * a - 1.2914855480f * b;
    l = l * l * l;
    m = m * m * m;
    s = s * s * s;
    return {
        4.0767416621f * l - 3.3077115913f * m + 0.2309699292f * s,
        -1.2684380046f * l + 2.6097574011f * m - 0.3413193965f * s,
        -0.0041960863f * l - 0.7034186147f * m + 1.7076147010f * s,
    };
}

float MlxDarkTone::chroma() const
{
    return std::sqrt(a * a + b * b);
}

float MlxDarkTone::distance(const MlxDarkTone& other) const
{
    return std::sqrt((l - other.l) * (l - other.l) + (a - other.a) * (a - other.a) + (b - other.b) * (b - other.b));
}

float MlxDarkTone::contrast(const MlxDarkTone& other) const
{
    float lighter = std::max(luminance, other.luminance);
    float darker = std::min(luminance, other.luminance);
    return (lighter + 0.05f) / (darker + 0.05f);
}

MlxDarkTone mlxDarkTone(const SkColor4f& color)
{
    Linear rgb { toLinear(std::clamp(color.fR, 0.f, 1.f)), toLinear(std::clamp(color.fG, 0.f, 1.f)), toLinear(std::clamp(color.fB, 0.f, 1.f)) };
    float l = std::cbrt(0.4122214708f * rgb.r + 0.5363325363f * rgb.g + 0.0514459929f * rgb.b);
    float m = std::cbrt(0.2119034982f * rgb.r + 0.6806995451f * rgb.g + 0.1073969566f * rgb.b);
    float s = std::cbrt(0.0883024619f * rgb.r + 0.2817188376f * rgb.g + 0.6299787005f * rgb.b);
    return {
        0.2104542553f * l + 0.7936177850f * m - 0.0040720468f * s,
        1.9779984951f * l - 2.4285922050f * m + 0.4505937099f * s,
        0.0259040371f * l + 0.7827717662f * m - 0.8086757660f * s,
        rgb.luminance(),
    };
}

// LIGHTNESS with the hue of (A, B) and as much of its chroma as sRGB has
// there.
static Linear fitted(float lightness, float a, float b)
{
    auto whole = linearOf(lightness, a, b);
    if (whole.fits())
        return whole.clamped();
    float low = 0;
    float high = 1;
    for (int step = 0; step < 12; ++step) {
        float middle = (low + high) / 2;
        if (linearOf(lightness, a * middle, b * middle).fits())
            low = middle;
        else
            high = middle;
    }
    return linearOf(lightness, a * low, b * low).clamped();
}

SkColor4f mlxDarkColorOf(const MlxDarkTone& tone, float alpha)
{
    auto rgb = fitted(std::clamp(tone.l, 0.f, 1.f), tone.a, tone.b);
    return { toEncoded(rgb.r), toEncoded(rgb.g), toEncoded(rgb.b), alpha };
}

SkColor4f mlxDarkOver(const SkColor4f& color, const SkColor4f& ground)
{
    float rest = 1 - color.fA;
    return { color.fR * color.fA + ground.fR * rest, color.fG * color.fA + ground.fG * rest, color.fB * color.fA + ground.fB * rest, 1 };
}

// --- The rules -----------------------------------------------------------

// What white becomes: std.ui.theme's dark surface of a window's content,
// #1e2028 (its lightness and its slight blue); the greys that lie under
// white cards come down to its background, #1a1c24, and a little below.
static constexpr float whiteBecomes = 0.2441f;
static constexpr float groundFloor = 0.18f;
static constexpr float tintA = 0.0014f;
static constexpr float tintB = -0.0152f;
// A neutral below this lightness is an object's grey, not a paper's.
static constexpr float paper = 0.87f;
// The lightest that white text still has 7:1 on.
static constexpr float darkSide = 0.46f;

static float mix(float from, float to, float part)
{
    return from + (to - from) * part;
}

static float smooth(float from, float to, float x)
{
    float t = std::clamp((x - from) / (to - from), 0.f, 1.f);
    return t * t * (3 - 2 * t);
}

// Papers, in their order: white highest.
static float paperLightness(float l)
{
    return groundFloor + (whiteBecomes - groundFloor) * std::exp(-(1 - l) / 0.045f);
}

// A large neutral area: papers to L 0.8, a middle grey the darker the
// lighter it was; the dark ones (to 0.5) stay.
static constexpr float darkSection = 0.5f;
static constexpr float darkField = 0.55f;
static float sectionLightness(float l)
{
    if (l >= 0.8f)
        return paperLightness(l);
    return mix(darkSide, paperLightness(0.8f), (l - darkSection) / (0.8f - darkSection));
}

// A neutral object: papers, then greys above the page as dark designs have
// them (the darker the author's the lighter), dark ones as they are.
static float objectLightness(float l)
{
    if (l >= paper)
        return paperLightness(l);
    if (l >= 0.6f)
        return mix(0.47f, 0.285f, (l - 0.6f) / (paper - 0.6f));
    if (l >= 0.5f)
        return mix(0.5f, 0.47f, (l - 0.5f) / 0.1f);
    return l;
}

static MlxDarkTone toneOf(float l, float a, float b)
{
    auto rgb = fitted(l, a, b);
    return mlxDarkTone({ toEncoded(rgb.r), toEncoded(rgb.g), toEncoded(rgb.b), 1 });
}

// What floats is so much lighter than the paper beneath it; not beyond the
// lightness that ink still stands out from.
static constexpr float raise = 0.045f;
static constexpr float highest = 0.34f;

// How much the paper AUTHORGROUND, painted as GROUND, is raised.
static float raisedBy(const MlxDarkTone& authorGround, const MlxDarkTone& ground)
{
    if (authorGround.l < paper || authorGround.chroma() > 0.03f)
        return 0;
    float by = ground.l - paperLightness(authorGround.l);
    return by > 0.01f && by < 0.12f ? by : 0;
}

// (L, A, B) with the desktop's slight blue as far as the author's colour,
// of CHROMA, has no hue of its own.
static MlxDarkTone tinted(float l, float a, float b, float chroma)
{
    float part = 1 - std::min(1.f, chroma / 0.008f);
    return toneOf(l, a + tintA * part, b + tintB * part);
}

static MlxDarkTone withChroma(float l, const MlxDarkTone& hue, float chroma)
{
    float own = hue.chroma();
    float scale = own > 0.0001f ? chroma / own : 0;
    return toneOf(l, hue.a * scale, hue.b * scale);
}

static const MlxDarkTone whiteTone;

static MlxDarkTone section(const MlxDarkTone& color, const MlxDarkTone& authorGround, const MlxDarkTone& ground)
{
    float chroma = color.chroma();
    float saturated = smooth(0.05f, 0.1f, chroma);
    if (color.l <= mix(darkSection, darkField, saturated))
        return color;
    // (A large saturated field: not glaring, deep in its hue.)
    float neutralL = sectionLightness(color.l);
    if (color.l >= paper)
        neutralL += raisedBy(authorGround, ground);
    // (A tint is to be seen as one: as dark as a grey of its lightness it
    // were black.)
    float pale = std::max(neutralL, 0.26f + 0.3f * (1 - color.l));
    float base = mix(neutralL, pale, smooth(0.015f, 0.05f, chroma));
    float l = mix(base, mix(0.5f, 0.45f, smooth(darkField, 0.75f, color.l)), saturated);
    // (Hardly a hue, but one that the desktop's blue is not: a green or
    // creamy box on white. In the dark it takes more of it to see that.)
    float own = color.b < 0 && std::abs(color.a) < -color.b ? 0 : smooth(0.004f, 0.007f, chroma) * (1 - smooth(0.012f, 0.03f, chroma)) * smooth(0.006f, 0.014f, color.distance(authorGround));
    auto result = tinted(l, color.a * (1 + own), color.b * (1 + own), chroma);
    // A tinted section stays as far from what it lies on as it was, by its
    // chroma: its lightness is a paper's.
    // (On a dark ground that stayed: as far as it was from white.)
    float apart = std::min({ color.distance(authorGround), 1.5f * color.distance(whiteTone), 0.12f });
    if (chroma > 0.012f && saturated < 1 && apart > 0.01f && result.distance(ground) < apart) {
        float needed = chroma;
        for (int step = 0; step < 12 && result.distance(ground) < apart; ++step) {
            needed *= 1.2f;
            auto more = withChroma(l, color, needed);
            if (more.chroma() < needed * 0.95f)
                break;
            result = more;
        }
    }
    return result;
}

static MlxDarkTone object(const MlxDarkTone& color, const MlxDarkTone& authorGround, const MlxDarkTone& ground, bool button)
{
    float chroma = color.chroma();
    float apart = color.distance(authorGround);
    bool lighter = color.l > authorGround.l;
    float neutralL = objectLightness(color.l);
    if (color.l >= paper)
        neutralL += raisedBy(authorGround, ground);
    MlxDarkTone result;
    // A grey with a touch of blue is a grey, the more so the darker it is.
    float faint = 0.008f;
    if (color.b < 0 && std::abs(color.a) < -color.b)
        faint += 0.12f * std::clamp(0.97f - color.l, 0.f, 0.2f);
    // Down: a paper under a paper, a hollow in it, as the author has them.
    bool down = false;
    if (color.l > 0.5f && chroma > faint) {
        // A pale tint: above its ground, the more the darker it was, with at
        // least its chroma.
        float tint = smooth(faint, faint + 0.01f, chroma);
        float tintL = std::min(ground.l, 0.32f) + 0.035f + 0.5f * std::max(0.f, authorGround.l - color.l);
        tintL = std::min(tintL, darkSide);
        float l = mix(neutralL, tintL, tint);
        float c = mix(chroma, std::min(chroma * 1.3f, std::max(chroma, 0.1f)), tint);
        // A saturated one stays; what is nearly so is as light as white text
        // on it allows (between darkSide and 0.67 no text reaches 7:1).
        float accent = smooth(0.07f, 0.14f, chroma);
        l = mix(l, darkSide, std::min(1.f, accent * 2));
        c = mix(c, std::max(c, chroma), accent);
        if (accent >= 0.5f)
            result = color;
        else
            result = withChroma(l, color, c);
        // (Hardly a hue: part of the desktop's.)
        if (tint < 1)
            result = tinted(l, color.a * c / chroma, color.b * c / chroma, chroma);
        down = !lighter && tint < 0.5f && color.l >= paper;
    } else if (color.l > 0.5f) {
        result = tinted(neutralL, color.a, color.b, chroma);
        down = !lighter && color.l >= paper;
    } else
        result = color;
    if (button && down) {
        down = false;
        result = toneOf(std::max(result.l, ground.l) + 0.8f * std::min(apart, 0.12f), result.a, result.b);
    }

    // As far from its ground as it was: a tint wholly, a small dark box so
    // far that its edge is seen.
    float limit = color.l > 0.5f ? 0.12f : 0.045f;
    float needed = std::min(apart, limit);
    if (needed > 0.004f && result.distance(ground) < needed) {
        float across = std::sqrt((result.a - ground.a) * (result.a - ground.a) + (result.b - ground.b) * (result.b - ground.b));
        float along = needed > across ? std::sqrt(needed * needed - across * across) : 0;
        float l = ground.l + along + 0.002f;
        if (down && ground.l - along > 0.1f)
            l = ground.l - along - 0.002f;
        else if (ground.l > 0.6f)
            l = ground.l - along - 0.002f;
        result = toneOf(l, result.a, result.b);
        // (Where sRGB has less chroma: more lightness for it.)
        for (int step = 0; step < 8 && result.distance(ground) < needed; ++step) {
            l += l > ground.l ? 0.006f : -0.006f;
            result = toneOf(l, result.a, result.b);
        }
    }
    return result;
}

// COLOR's hue and chroma at the luminance that has CONTRAST to GROUND, the
// nearer way first: lighter than it, or darker when that cannot be.
static MlxDarkTone atContrast(const MlxDarkTone& color, const MlxDarkTone& ground, float contrast, float a, float b)
{
    float above = contrast * (ground.luminance + 0.05f) - 0.05f;
    float below = (ground.luminance + 0.05f) / contrast - 0.05f;
    bool lighter = above <= 1;
    if (!lighter && below < 0)
        lighter = 1.05f / (ground.luminance + 0.05f) >= (ground.luminance + 0.05f) / 0.05f;
    else if (lighter && below >= 0 && color.luminance < ground.luminance && ground.luminance > 0.18f)
        lighter = false;
    float target = std::clamp(lighter ? above : below, 0.f, 1.f);
    float low = 0;
    float high = 1;
    for (int step = 0; step < 14; ++step) {
        float middle = (low + high) / 2;
        if (fitted(middle, a, b).luminance() < target)
            low = middle;
        else
            high = middle;
    }
    // (On the side that has the contrast, also after rounding to bytes.)
    float l = lighter ? std::min(high + 0.002f, 1.f) : std::max(low - 0.002f, 0.f);
    return toneOf(l, a, b);
}

static MlxDarkTone ink(const MlxDarkTone& color, const MlxDarkTone& authorGround, const MlxDarkTone& ground, float least)
{
    float own = color.contrast(authorGround);
    float now = color.contrast(ground);
    float chroma = color.chroma();
    float neutral = 1 - smooth(0.04f, 0.1f, chroma);
    // What it needs, and what it aims at when it is moved.
    float required = std::max(least, std::min(own, 7.f));
    float aim = own <= 7 ? required : 7 + (own - 7) * mix(0, 0.5f, neutral);
    // Darker than its ground was, lighter than it is: a faint grey on white
    // is a bright one on black. A coloured one may shine.
    bool turned = color.luminance < authorGround.luminance && color.luminance > ground.luminance;
    if (now >= required) {
        if (!turned || now <= aim * 1.05f || neutral <= 0)
            return color;
        aim = mix(now, aim, neutral);
        if (aim > now * 0.95f)
            return color;
    }
    float part = std::max(0.f, 1 - chroma / 0.012f);
    return atContrast(color, ground, aim, color.a + tintA * 0.6f * part, color.b + tintB * 0.6f * part);
}

static MlxDarkTone line(const MlxDarkTone& color, const MlxDarkTone& authorGround, const MlxDarkTone& ground)
{
    float own = color.contrast(authorGround);
    float now = color.contrast(ground);
    float chroma = color.chroma();
    float neutral = 1 - smooth(0.05f, 0.1f, chroma);
    // (A field's rim, of about 3:1, says that it is a field.)
    float aim = own <= 1.6f ? own : own <= 3 ? 1.6f + (own - 1.6f) * 0.5f : 2.3f + (own - 3) * mix(0.35f, 0.18f, neutral);
    if (now >= aim && color.luminance > ground.luminance && neutral <= 0)
        return color;
    if (own < 1.02f)
        return ground;
    float part = std::max(0.f, 1 - chroma / 0.012f);
    return atContrast(color, ground, aim, color.a + tintA * part, color.b + tintB * part);
}

static bool same(const SkColor4f& one, const SkColor4f& other)
{
    constexpr float step = 1.5f / 255;
    return std::abs(one.fR - other.fR) < step && std::abs(one.fG - other.fG) < step && std::abs(one.fB - other.fB) < step;
}

// The colour that, over GROUND with ALPHA or the least more that will do,
// looks like TARGET.
static SkColor4f through(const SkColor4f& target, const SkColor4f& ground, float alpha)
{
    float needed = alpha;
    for (int i = 0; i < 3; ++i) {
        float t = target[i];
        float g = ground[i];
        if (t > g + 0.0001f && g < 1)
            needed = std::max(needed, (t - g) / (1 - g));
        else if (t < g - 0.0001f && g > 0)
            needed = std::max(needed, (g - t) / g);
    }
    needed = std::min(needed, 1.f);
    SkColor4f result { 0, 0, 0, needed };
    for (int i = 0; i < 3; ++i)
        result[i] = std::clamp((target[i] - (1 - needed) * ground[i]) / needed, 0.f, 1.f);
    return result;
}

SkColor4f mlxDarkRaised(const SkColor4f& ground)
{
    auto tone = mlxDarkTone(ground);
    float l = std::max(tone.l, std::min(tone.l + raise, highest));
    return mlxDarkColorOf(tinted(l, tone.a, tone.b, tone.chroma()));
}

SkColor4f mlxDarkReadable(const SkColor4f& color, const SkColor4f& ground, float contrast)
{
    auto seen = mlxDarkTone(color.fA < 0.998f ? mlxDarkOver(color, ground) : color);
    auto now = mlxDarkTone(ground);
    if (seen.contrast(now) >= contrast)
        return color;
    return mlxDarkColorOf(atContrast(seen, now, contrast, seen.a, seen.b));
}

SkColor4f mlxDarkColor(const SkColor4f& color, MlxDarkRole role, const SkColor4f& authorGround, const SkColor4f& ground)
{
    if (color.fA <= 0.002f || (role != MlxDarkRole::Section && same(authorGround, ground)))
        return color;
    bool translucent = color.fA < 0.998f;
    auto seen = translucent ? mlxDarkOver(color, authorGround) : color;
    auto tone = mlxDarkTone(seen);
    auto before = mlxDarkTone(authorGround);
    auto now = mlxDarkTone(ground);
    MlxDarkTone result;
    switch (role) {
    case MlxDarkRole::Section:
        result = section(tone, before, now);
        break;
    case MlxDarkRole::Object:
    case MlxDarkRole::Button:
        result = object(tone, before, now, role == MlxDarkRole::Button);
        break;
    case MlxDarkRole::Veil:
        // As thick as it was, of a black that dims what is dark already.
        return mlxDarkColorOf(tinted(std::min(0.1f, now.l * 0.5f), 0, 0, 0), color.fA);
    case MlxDarkRole::Text:
        result = ink(tone, before, now, 4.5f);
        break;
    case MlxDarkRole::LargeText:
        result = ink(tone, before, now, 3);
        break;
    case MlxDarkRole::Line:
        result = line(tone, before, now);
        break;
    }
    if (!translucent) {
        if (result.l == tone.l && result.a == tone.a && result.b == tone.b)
            return color;
        return mlxDarkColorOf(result, color.fA);
    }
    return through(mlxDarkColorOf(result), ground, color.fA);
}

// --- Remembered ------------------------------------------------------------

size_t MlxDarkPalette::Hash::operator()(const Key& key) const
{
    uint64_t hash = key.color * 0x9e3779b97f4a7c15ull;
    hash = (hash ^ (hash >> 32) ^ key.authorGround) * 0x9e3779b97f4a7c15ull;
    hash = (hash ^ (hash >> 32) ^ key.ground) * 0x9e3779b97f4a7c15ull;
    hash = (hash ^ (hash >> 32) ^ key.role) * 0x9e3779b97f4a7c15ull;
    return static_cast<size_t>(hash ^ (hash >> 32));
}

const MlxDarkTone& MlxDarkPalette::tone(const SkColor4f& color)
{
    SkColor word = mlxDarkWord(color) | 0xFF000000;
    auto& known = m_tones[(word * 0x9e3779b1u) >> 24];
    if (known.color != word) {
        known.color = word;
        known.tone = mlxDarkTone(SkColor4f::FromColor(word));
    }
    return known.tone;
}

SkColor4f MlxDarkPalette::color(const SkColor4f& color, MlxDarkRole role, const SkColor4f& authorGround, const SkColor4f& ground)
{
    Key key { mlxDarkWord(color), mlxDarkWord(authorGround), mlxDarkWord(ground), static_cast<uint32_t>(role) };
    auto found = m_colors.find(key);
    if (found != m_colors.end())
        return found->second;
    auto result = mlxDarkColor(color, role, authorGround, ground);
    // (An animation of colours makes ever new ones.)
    if (m_colors.size() >= 4096)
        m_colors.clear();
    m_colors.emplace(key, result);
    return result;
}

} // namespace WebCore

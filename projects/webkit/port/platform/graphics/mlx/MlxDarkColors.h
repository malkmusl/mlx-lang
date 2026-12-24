// The colours of a page that is painted dark (PORT.md, "Forced dark
// mode"): what a colour becomes, by what it is used for and by what lies
// beneath it, as the author has it and as it is painted now. Plain
// functions of colours, in OKLab (lightness, and two axes whose angle is
// the hue and whose length the chroma): which colour is what, and where, is
// MlxDarkGround.h's to find out.
//
// - Areas. Near-white neutrals keep their order: white is the desktop's own
//   dark content surface, the greys under white cards lie below it. A pale
//   tint (an error's red, a chosen row's blue) is lifted above its ground,
//   as far from it as the author had it. Saturated and dark areas stay.
//   What bears a few words (a button, a tag) is lifted above its ground
//   too, also when the author's grey is a neutral: as dark designs have it.
//   What floats over paper of its own colour is lighter than that, and what
//   lies on it as much.
// - A grey veil that dims a light page dims the dark one.
// - Ink (text, icons). Its contrast to what lies beneath it is kept: at
//   least LEAST (4.5 for small text, 3 for large and for icons), never less
//   than the author's own up to 7, above that eased (black on white, 21,
//   becomes 14: the desktop's text). Its hue stays, its lightness moves as
//   far as needed. Ink that is fine is left alone.
// - Lines: their contrast, eased more, so they stay fine lines.
// What lies on a ground that did not change does not change.
#pragma once

#include <skia/core/SkColor.h>
#include <stdint.h>
#include <unordered_map>

namespace WebCore {

// An opaque colour, worked out: its OKLab lightness and axes and its
// relative luminance (WCAG's).
struct MlxDarkTone {
    float l { 1 };
    float a { 0 };
    float b { 0 };
    float luminance { 1 };

    float chroma() const;
    float distance(const MlxDarkTone&) const;
    // WCAG 2's contrast ratio, 1 to 21.
    float contrast(const MlxDarkTone&) const;
};

MlxDarkTone mlxDarkTone(const SkColor4f&);
// Within sRGB: less chroma, the same hue and lightness, until it fits.
SkColor4f mlxDarkColorOf(const MlxDarkTone&, float alpha = 1);

// COLOR over GROUND (opaque).
SkColor4f mlxDarkOver(const SkColor4f& color, const SkColor4f& ground);

enum class MlxDarkRole : uint8_t {
    Section, // The page's ground, a large area, or one that bears lighter ones.
    Object, // A box on it, a badge, an icon's ground.
    Button, // A small box with words on it: a button, a tag, a row.
    Veil, // A translucent grey over a part of the page.
    Text, // Small text.
    LargeText, // 24 pixels and up, or 18.66 bold; icons and signs.
    Line, // Borders, rules, the caret.
};

// What COLOR becomes in ROLE on a ground that the author has as
// AUTHORGROUND and that is painted as GROUND (both opaque). A translucent
// COLOR is judged as it looks there, and the answer looks right there: its
// alpha is the author's, or more when no colour would do.
SkColor4f mlxDarkColor(const SkColor4f& color, MlxDarkRole, const SkColor4f& authorGround, const SkColor4f& ground);

// The paper of what floats over GROUND (as it is painted) and has its colour:
// a menu, a dialog, a card, of which the author shows a shadow. On white it
// is the desktop's own raised surface, #282b36.
SkColor4f mlxDarkRaised(const SkColor4f& ground);

// COLOR with at least CONTRAST to GROUND, its hue kept: for ink that the
// author left unreadable on a dark ground of his own.
SkColor4f mlxDarkReadable(const SkColor4f& color, const SkColor4f& ground, float contrast);

// A colour in whole bytes (SkColor4f::toSkColor(), which every draw asks
// several times, without its detour over vectors).
inline SkColor mlxDarkWord(const SkColor4f& color)
{
    auto byte = [](float part) { return part > 0 ? part < 1 ? static_cast<uint32_t>(part * 255 + 0.5f) : 255u : 0u; };
    return byte(color.fA) << 24 | byte(color.fR) << 16 | byte(color.fG) << 8 | byte(color.fB);
}

// The same, remembered: a page has few colours, each worked out once.
class MlxDarkPalette {
public:
    SkColor4f color(const SkColor4f& color, MlxDarkRole, const SkColor4f& authorGround, const SkColor4f& ground);
    // mlxDarkTone() of the colour in whole bytes, as opaque.
    // (No reference: the next colour asked for may take its place.)
    MlxDarkTone tone(const SkColor4f&);

private:
    struct Key {
        uint32_t color;
        uint32_t authorGround;
        uint32_t ground;
        uint32_t role;
        bool operator==(const Key&) const = default;
    };
    struct Hash {
        size_t operator()(const Key&) const;
    };
    std::unordered_map<Key, SkColor4f, Hash> m_colors;
    struct Known {
        SkColor color { 0 }; // (No opaque colour: empty.)
        MlxDarkTone tone { };
    };
    Known m_tones[256];
};

} // namespace WebCore

// What a picture is, told from its pixels, and what a dark page makes of
// it: the plain functions behind MlxDarkImages.h, without Skia or WebCore
// (tests/dark/images.cpp runs them on pictures of its own).
//
//     MlxDarkPixels pixels { words, width, height, stride };
//     MlxDarkLook look = mlxLookAtPixels(pixels);     // an icon 0.05 ms, a logo 0.2,
//         // a photo that is clearly one 0.1, the largest text or photo 1 to 2
//     MlxDarkRecipe recipe = mlxDarkRecipe(look, setting);
//     if (recipe.changesPixels())
//         mlxCookDarkPixels(pixels, recipe, result, width);
#pragma once

#include <memory>
#include <stdint.h>
#include <vector>

namespace WebCore {

// A picture's part: WORDS of ARGB (0xAARRGGBB, or 0xAABBGGRR when SWAPPED),
// STRIDE words a row.
struct MlxDarkPixels {
    const uint32_t* words;
    int width;
    int height;
    int stride;
    bool swapped { false };
    bool premultiplied { true };
    bool opaque { false };
};

// What it shows.
enum class MlxDarkNature : uint8_t {
    Unknown, // In doubt: treated as a photo.
    Photo, // Opaque, no plain light ground.
    Drawing, // Lines, letters, areas of few colours on white paper.
    Thing, // Something with a photo's shades on a white ground.
    Art, // Lines and areas of few colours on transparency.
    Cutout, // Something with a photo's shades on transparency.
    Texture, // Light all over with little in it.
    Shade, // Black fading away (a shadow, a dimming gradient).
    Veil, // White fading away (the page's ground over something).
    Plain, // One colour.
    Code, // Black and white modules or bars for a scanner.
    Empty, // Nothing to see.
};

// The mean colours of a picture's parts, sixteen across and eight down, each
// with its coverage: what is at a place of it.
struct MlxDarkCells {
    static constexpr int across = 16;
    static constexpr int down = 8;
    struct Cell {
        uint8_t r, g, b, a;
    } cells[down][across];
};

struct MlxDarkLook {
    MlxDarkNature nature { MlxDarkNature::Unknown };
    // White paper with a transparent margin: all here is said of it lying
    // on white.
    bool onPaper { false };
    // The white ground: its channels' mean, 235 to 255.
    uint8_t paper[3] { 255, 255, 255 };
    // The whole's mean colour (unpremultiplied) and coverage, 0 to 1, and
    // how its lightness (OKLab) varies.
    float mean[4] { 0, 0, 0, 0 };
    float lightness { 0 };
    float spread { 0 };
    // Of what is not transparent or paper: the parts darker than readable
    // on a dark ground, in between, and light, and the part with colour.
    float black { 0 }; // the darkest of the dark
    float dark { 0 };
    float middle { 0 };
    float light { 0 };
    float colored { 0 };
    // What it was told from (tests print them).
    float paperShare { 0 };
    float paperBorder { 0 };
    float clear { 0 }; // transparent pixels
    float soft { 0 }; // half transparent pixels among the others
    float fading { 0 }; // pixels of an alpha that changes slowly
    float shaded { 0 }; // neighbours that differ a little, in the ink
    float flat { 0 }; // neighbours that are the same, in the ink
    float edges { 0 }; // neighbours that differ much, in the ink
    float runs { 0 }; // the ink runs' mean length, of the width
    float deep { 0 }; // the ink that is no edge
    float modelled { 0 }; // of it, what differs a little over a distance
    float slabs { 0 }; // the ink in broad dark areas
    float colors { 0 }; // the colours that make nine tenths of the ink
    float plain { 0 }; // of the ink away from edges, that of three colours
    float corner { 0 }; // paper at the four corners (0 to 4)
    float strokes { 0 }; // short dark runs with nothing round them, a row
    float written { 0 }; // of all runs with nothing round them, these
    bool outlined { false }; // art: dark lines filled with white
    // Of a larger picture that is transparent in parts.
    std::shared_ptr<const MlxDarkCells> cells;
};

// SMALL-print: a bounded number of pixels is read (whole rows, spread over
// the height: about 32,000, or twelve rows of a wide picture).
MlxDarkLook mlxLookAtPixels(const MlxDarkPixels&);

// How a picture is used (MlxDarkImagePlace without its colours).
struct MlxDarkSetting {
    bool tiled { false };
    // Only a part of it is shown (icons on one sheet): said of any dark
    // sign on it.
    bool part { false };
    // The author multiplies it with the page: its white is no part of it.
    bool multiplied { false };
    // The author's ground beneath it is light and was made dark.
    bool turned { true };
    // The author's ground beneath it, and the one painted now (0xRRGGBB).
    uint32_t authorGround { 0xffffff };
    uint32_t ground { 0x1a1c24 };
    // What the picture's mean colour becomes as a ground (0xRRGGBB).
    uint32_t meanAsGround { 0x1a1c24 };
    // And what it becomes as a line on it.
    uint32_t meanAsLine { 0x3a3d47 };
    // What a box of the picture's paper would become there.
    uint32_t paperAsGround { 0x1a1c24 };
};

// What becomes of its pixels.
struct MlxDarkRecipe {
    enum class Way : uint8_t { Leave, Calm, Lift, Turn, CutOut, Darken, Tint, Plate, Flat };
    Way way { Way::Leave };
    // The white ground's colour (0xRRGGBB).
    uint32_t paper { 0xffffff };
    // Calm: the alpha to draw it with.
    float alpha { 1 };
    // CutOut: the light behind it (0 to 255: dark things need it).
    uint8_t light { 0 };
    // Turn, CutOut: the picture as it lies on white (MlxDarkLook).
    bool onPaper { false };
    // Lift: it is painted anew all the time.
    bool quick { false };
    // CutOut: it has no ground of its own (only its writing changes).
    bool transparent { false };
    // Turn, CutOut: what takes the place of its paper (0xffRRGGBB); 0: the
    // ground does, seen through it.
    uint32_t sheet { 0 };
    // Darken, Tint: the colour that takes the place of MEAN.
    uint32_t color { 0 };
    uint32_t mean { 0 };

    bool changesPixels() const { return way != Way::Leave && way != Way::Calm && way != Way::Flat; }
    bool operator==(const MlxDarkRecipe&) const = default;
};
MlxDarkRecipe mlxDarkRecipe(const MlxDarkLook&, const MlxDarkSetting&);

// SOURCE made by RECIPE into RESULT (premultiplied, the words' order the
// source's), STRIDE words a row.
void mlxCookDarkPixels(const MlxDarkPixels& source, const MlxDarkRecipe&, uint32_t* result, int stride);

// The dark colours of line art on transparency and where they lie, for a
// picture that is painted shape by shape (from a small rendering of it).
struct MlxDarkBox {
    float left, top, right, bottom; // 0 to 1, of the whole picture.
};
struct MlxDarkInks {
    enum class Place : uint8_t {
        Open, // On the page's ground.
        Mixed, // Round or under lighter colours.
        Inside, // On another colour of the picture.
        Plate, // Most of the picture, with lighter things on it: a badge.
    };
    static constexpr int places = 4;
    struct Ink {
        uint32_t color;
        Place place;
    };
    static constexpr int most = 16;
    Ink inks[most];
    int count { 0 };
    // Parts that lie otherwise than most of their colour: a flag's black
    // stripe beside black letters.
    struct Spot {
        MlxDarkBox box;
        uint32_t color;
        Place place;
    };
    std::vector<Spot> spots;
};
MlxDarkInks mlxDarkInks(const MlxDarkPixels&);

// One colour (0xAARRGGBB, not premultiplied) by the recipe, on GROUND
// (0xRRGGBB) as it is now: a shape's of such a picture, which lies in SHAPE.
uint32_t mlxCookDarkColor(uint32_t color, const MlxDarkRecipe&, uint32_t ground, const MlxDarkInks* = nullptr, const MlxDarkBox* shape = nullptr);

const char* mlxDarkNatureName(MlxDarkNature);
const char* mlxDarkWayName(MlxDarkRecipe::Way);

} // namespace WebCore

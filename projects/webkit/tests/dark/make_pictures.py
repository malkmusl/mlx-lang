#!/usr/bin/env python3
"""The pictures of the dark mode's test pages, drawn here from shapes and
arithmetic: logos on nothing and on white, pictures of text, a photo of a
landscape at dusk and one of snow, a loaf on white, tiles, icons in a
sprite, a map's tiles. Our own, small, the same bytes each time.

    projects/webkit/tests/dark/make_pictures.py    # rewrites pictures/*.png
"""
import math
import os
import random
import struct
import zlib

HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "pictures")

LETTERS = {
    "A": "01110 10001 10001 11111 10001 10001 10001", "B": "11110 10001 10001 11110 10001 10001 11110",
    "C": "01111 10000 10000 10000 10000 10000 01111", "D": "11110 10001 10001 10001 10001 10001 11110",
    "E": "11111 10000 10000 11110 10000 10000 11111", "F": "11111 10000 10000 11110 10000 10000 10000",
    "G": "01111 10000 10000 10011 10001 10001 01111", "H": "10001 10001 10001 11111 10001 10001 10001",
    "I": "01110 00100 00100 00100 00100 00100 01110", "K": "10001 10010 10100 11000 10100 10010 10001",
    "L": "10000 10000 10000 10000 10000 10000 11111", "M": "10001 11011 10101 10101 10001 10001 10001",
    "N": "10001 11001 10101 10011 10001 10001 10001", "O": "01110 10001 10001 10001 10001 10001 01110",
    "P": "11110 10001 10001 11110 10000 10000 10000", "R": "11110 10001 10001 11110 10100 10010 10001",
    "S": "01111 10000 10000 01110 00001 00001 11110", "T": "11111 00100 00100 00100 00100 00100 00100",
    "U": "10001 10001 10001 10001 10001 10001 01110", "W": "10001 10001 10001 10101 10101 11011 10001",
    "Z": "11111 00001 00010 00100 01000 10000 11111", " ": "00000 00000 00000 00000 00000 00000 00000",
}


class Picture:
    """Pixels (r, g, b, a) in 0..1, premultiplied while they are drawn."""

    def __init__(self, width, height, ground=(0, 0, 0, 0)):
        self.width, self.height = width, height
        self.pixels = [[tuple(ground)] * width for _ in range(height)]

    def shape(self, inside, colour, alpha=1.0, box=None):
        """COLOUR where INSIDE(x, y), four by four samples a pixel."""
        x0, y0, x1, y1 = box or (0, 0, self.width, self.height)
        for y in range(max(0, int(y0)), min(self.height, math.ceil(y1))):
            row = self.pixels[y]
            for x in range(max(0, int(x0)), min(self.width, math.ceil(x1))):
                hits = sum(bool(inside(x + (i + .5) / 4, y + (j + .5) / 4)) for i in range(4) for j in range(4))
                if hits:
                    a = alpha * hits / 16
                    old = row[x]
                    row[x] = tuple(c * a + o * (1 - a) for c, o in zip((*colour, 1), old))

    def disc(self, cx, cy, r, colour, alpha=1.0):
        self.shape(lambda x, y: (x - cx) ** 2 + (y - cy) ** 2 <= r * r, colour, alpha, (cx - r, cy - r, cx + r, cy + r))

    def box(self, x0, y0, x1, y1, colour, alpha=1.0):
        self.shape(lambda x, y: x0 <= x < x1 and y0 <= y < y1, colour, alpha, (x0, y0, x1, y1))

    def text(self, x, y, unit, words, colour, alpha=1.0):
        for letter in words:
            for j, row in enumerate(LETTERS[letter].split()):
                for i, on in enumerate(row):
                    if on == "1":
                        self.box(x + i * unit, y + j * unit, x + (i + 1) * unit, y + (j + 1) * unit, colour, alpha)
            x += 6 * unit
        return x

    def each(self, colour):
        self.pixels = [[(*colour(x, y), 1.0) for x in range(self.width)] for y in range(self.height)]

    def save(self, name, alpha=True):
        raw = bytearray()
        for row in self.pixels:
            raw.append(0)
            for r, g, b, a in row:
                a8 = round(a * 255)
                parts = [min(255, max(0, round(c / a * 255))) if a8 else 0 for c in (r, g, b)]
                raw.extend(parts + [a8] if alpha else parts)

        def chunk(kind, data):
            return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)

        with open(os.path.join(HERE, name), "wb") as out:
            out.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.width, self.height, 8, 6 if alpha else 2, 0, 0, 0))
                      + chunk(b"IDAT", zlib.compress(bytes(raw), 9)) + chunk(b"IEND", b""))


BLACK, WHITE = (.06, .06, .06), (1, 1, 1)


def logo(name, colour, ground=None):
    """A mark of a disc with a bite and the word BROT, 132x32."""
    picture = Picture(132, 32, (*ground, 1) if ground else (0, 0, 0, 0))
    picture.shape(lambda x, y: (x - 16) ** 2 + (y - 16) ** 2 <= 169 and (x - 25) ** 2 + (y - 9) ** 2 > 49, colour, 1, (2, 2, 30, 30))
    picture.text(38, 5.5, 3, "BROT"[:4], colour)
    picture.save(name, alpha=ground is None)


def text_picture(name, first, second, ground=None):
    """Two lines of words as a picture, 300x72."""
    picture = Picture(300, 72, (*ground, 1) if ground else (0, 0, 0, 0))
    picture.text(6, 8, 4, "DIE KARTE", first)
    picture.text(6, 50, 2, "BROT UND BUTTER", second)
    picture.save(name, alpha=ground is None)


def dusk():
    """A landscape at dusk: sky from blue to orange, a low sun, hills, a
    lake; grain, so that no two pixels are quite the same."""
    grain = random.Random(7)
    picture = Picture(200, 100)
    ridge = lambda x: 58 + 7 * math.sin(x / 23) + 4 * math.sin(x / 9 + 1)
    near = lambda x: 74 + 5 * math.sin(x / 31 + 2)

    def colour(x, y):
        t = y / 60
        base = (.16 + .82 * t, .2 + .42 * t, .42 - .1 * t) if y < ridge(x) else (.2, .15, .24) if y < near(x) else (.09 + .003 * (y - 74), .1, .13)
        sun = math.exp(-((x - 130) ** 2 + (y - 46) ** 2) / 260)
        n = grain.uniform(-.02, .02)
        return tuple(min(1, max(0, c + s * sun * (1 if y < ridge(x) else .25) + n)) for c, s in zip(base, (.5, .45, .3)))
    picture.each(colour)
    picture.save("dusk.png", alpha=False)


def snow():
    """Snow under a pale sky: a photo that is bright all over."""
    grain = random.Random(11)
    picture = Picture(200, 100)
    hill = lambda x: 46 + 9 * math.sin(x / 37)

    def colour(x, y):
        n = grain.uniform(-.015, .015)
        if y < hill(x):
            return (.72 + .002 * y + n, .82 + .0015 * y + n, .93 + n)
        shade = .06 * math.sin(x / 11 + y / 5) + .05 * math.sin(y / 3)
        return (.88 + shade + n, .91 + shade + n, min(1, .96 + shade / 2 + n))
    picture.each(colour)
    for x, h in ((40, 26), (58, 20), (150, 30)):
        picture.shape(lambda px, py, x=x, h=h: 0 <= py - (60 - h) <= h and abs(px - x) < (py - 60 + h) * .3, (.12, .26, .2), 1, (x - 12, 20, x + 12, 62))
    picture.save("snow.png", alpha=False)


def loaf():
    """A product photo: a loaf with its soft shadow on a white ground."""
    grain = random.Random(3)
    picture = Picture(120, 90)

    def colour(x, y):
        d = ((x - 60) / 40) ** 2 + ((y - 46) / 22) ** 2
        shadow = .28 * math.exp(-(((x - 62) / 44) ** 2 + ((y - 70) / 7) ** 2) * 1.6)
        if d < 1:
            light = 1 - .55 * d + .1 * math.sin((x + y * .6) / 4)
            n = grain.uniform(-.03, .03)
            return tuple(min(1, max(0, c * light + n)) for c in (.86, .55, .26))
        return (1 - shadow,) * 3
    picture.each(colour)
    picture.save("loaf.png", alpha=False)


def tiles():
    dots = Picture(16, 16, (.992, .965, .89, 1))
    dots.disc(4, 4, 1.6, (.9, .82, .66))
    dots.disc(12, 12, 1.6, (.9, .82, .66))
    dots.save("dots.png", alpha=False)

    marble = Picture(128, 64)
    grain = random.Random(5)

    def colour(x, y):
        u, v = 2 * math.pi * x / 128, 2 * math.pi * y / 64
        vein = abs(math.sin(u + 1.7 * math.sin(v) + .8 * math.sin(2 * u + v)))
        light = .95 - .16 * math.exp(-vein * 9) + grain.uniform(-.008, .008)
        return (light, light * .995, light * .985)
    marble.each(colour)
    marble.save("marble.png", alpha=False)


def sprite():
    """Four black icons in a row, 24x24 each: house, glass, heart, bars."""
    picture = Picture(96, 24)
    picture.shape(lambda x, y: (abs(x - 12) < y - 2 and y < 12) or (5 <= x < 19 and 11 <= y < 21 and not (10 <= x < 14 and y >= 15)), BLACK, 1, (0, 0, 24, 24))
    picture.shape(lambda x, y: 25 <= (x - 34) ** 2 + (y - 10) ** 2 <= 49 or (abs((x - 34) - (y - 10)) < 1.8 and 38.5 <= x < 45 and y < 22), BLACK, 1, (24, 0, 48, 24))
    picture.shape(lambda x, y: (x - 56) ** 2 + (y - 9) ** 2 < 22 or (x - 64) ** 2 + (y - 9) ** 2 < 22 or (y >= 9 and abs(x - 60) < 21.5 - y), BLACK, 1, (48, 0, 72, 24))
    picture.shape(lambda x, y: 75 <= x < 93 and (5 <= y < 8 or 11 <= y < 14 or 17 <= y < 20), BLACK, 1, (72, 0, 96, 24))
    picture.save("sprite.png")


def chart():
    """A chart as a picture: bars and axes on white, 200x120."""
    picture = Picture(200, 120, (1, 1, 1, 1))
    for i, (h, c) in enumerate(((40, (.1, .35, .75)), (72, (.1, .35, .75)), (56, (.85, .4, .05)), (90, (.1, .35, .75)))):
        picture.box(34 + i * 40, 104 - h, 58 + i * 40, 104, c)
    picture.box(20, 10, 22, 106, BLACK)
    picture.box(20, 104, 192, 106, BLACK)
    picture.text(24, 109, 1, "MO", BLACK)
    picture.save("chart.png", alpha=False)


def map_tiles():
    """A map's tiles, 256x256: a plain with a border and a name, a coast,
    the open sea; and names on nothing that lie on all of them."""
    land, water, border, name = (.949, .937, .914), (.667, .827, .875), (.76, .64, .76), (.42, .29, .48)
    plain = Picture(256, 256, (*land, 1))
    plain.shape(lambda x, y: 0 <= y - 60 - .2 * x < 2, border, 1, (0, 60, 256, 114))
    plain.disc(190, 190, 9, water)
    plain.text(60, 140, 2, "PLAINS", name)
    plain.save("map-plain.png", alpha=False)
    coast = Picture(256, 256, (*land, 1))
    coast.shape(lambda x, y: x > 120 + 30 * math.sin(y / 40) + 8 * math.sin(y / 9), water, 1, (70, 0, 256, 256))
    coast.shape(lambda x, y: 0 <= y - 111 - .1 * x < 2 and x < 100, border, 1, (0, 111, 100, 124))
    coast.save("map-coast.png", alpha=False)
    Picture(256, 256, (*water, 1)).save("map-sea.png", alpha=False)
    names = Picture(256, 256)
    names.text(30, 60, 2, "NORTH SEA", (.2, .2, .25))
    names.save("map-names.png")


def main():
    os.makedirs(HERE, exist_ok=True)
    logo("logo-black.png", BLACK)
    logo("logo-on-white.png", (.0, .3, .6), WHITE)
    logo("logo-white.png", WHITE)
    text_picture("text-red.png", (.45, .05, .08), (.2, .12, .1))
    text_picture("text-on-white.png", BLACK, (.3, .3, .3), WHITE)
    dusk()
    snow()
    loaf()
    tiles()
    sprite()
    chart()
    map_tiles()


if __name__ == "__main__":
    main()

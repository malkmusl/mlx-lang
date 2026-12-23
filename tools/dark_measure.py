#!/usr/bin/env python3
"""What an automatic dark mode made of a page, in numbers (PORT.md,
"Forced dark mode"): from a picture of the page as it is, one of it
darkened (of the same layout) and the list of its texts, pictures and
boxes (projects/webkit/tests/dark/collect.js, run in the page).

    dark_measure.py BEFORE AFTER RUNS            the numbers, as JSON
    dark_measure.py --texts BEFORE AFTER RUNS    each text's contrast
    dark_measure.py --check BEFORE AFTER RUNS    the page's own demands
                                                 (its data-dark attributes)
    dark_measure.py --glare PICTURE...           the share of bright blocks
    dark_measure.py --frames MOST RECORD...      each frame of a record
                                                 (tools/wayland-test-host's
                                                 `record`): fails when one has
                                                 more than MOST percent of
                                                 bright blocks

The pictures are PNG or PPM (P6) of one size. Only what is seen counts: a
text is measured from the pixels its glyphs and its ground have in both
pictures, not from the page's style sheet; so any browser's pictures can
be measured with the texts that browser laid out.

Numbers:
  bright      share of 8x8 blocks of the view brighter than a middle grey
              (relative luminance 0.4); bright-outside: those that no
              picture (img, video, canvas, background image) covers
  mean        the view's mean relative luminance
  texts       texts measured; poor: those under WCAG AA (4.5:1, 3:1 for
              large text) that were not before; worse: those with less
              contrast than the author's (or than 7:1, if his was above);
              lost: under 1.6:1; contrast/contrast-before: medians
  order       boxes lighter or darker than what surrounds them, both light
              and grey before: kept, flat (no longer told apart), turned
              (without what is as small as a button, 48 by 400 pixels,
              which dark designs lift from their ground)
  tints       boxes of a pale colour of their own: how many are as distinct
              from what surrounds them as before (3/4 of it at least)
  pictures    pictures whose pixels are the same, changed, and glaring
              (more than half of it bright on a dark page)

Demands (data-dark="A; B"), each of the element's own rectangle:
  dark, light           its ground is dark (light) after
  kept [N]              its pixels as before (N: a mean difference allowed)
  same                  its ground's colour as before (its edge)
  contrast N            each text in it has N:1 at least
  own-contrast          each text in it keeps its colour's contrast or 7:1
  above, below          its ground lighter (darker) than what surrounds it
  distinct R            as far (OKLab) from its surroundings as R times before
  hue N                 its ground's hue as before, within N degrees
  mark N                what is drawn in it (a logo, an icon) has N:1
                        against the ground around it
  faint N               and no more than N:1
  mark-hue N            that mark's hue as before, within N degrees
  no-glare [P]          at most P (10) percent of it bright
  shadow                its shadow no lighter than the page farther out
"""
import json
import math
import re
import struct
import sys
import zlib
from collections import Counter

LINEAR = [c / 255 / 12.92 if c / 255 <= 0.04045 else ((c / 255 + 0.055) / 1.055) ** 2.4 for c in range(256)]
RED = [0.2126 * v for v in LINEAR]
GREEN = [0.7152 * v for v in LINEAR]
BLUE = [0.0722 * v for v in LINEAR]
BRIGHT = 0.4


class Picture:
    """WIDTH x HEIGHT pixels, three bytes each, in rows of DATA."""

    def __init__(self, path):
        with open(path, "rb") as source:
            data = source.read()
        if data[:2] == b"P6":
            self.ppm(data)
        else:
            self.png(data)

    def ppm(self, data, start=0):
        """The PPM picture at START of DATA: where the next one begins."""
        fields = re.compile(rb"P6\s+(?:#\s*(\d+)[^\n]*\n)?(\d+)\s+(\d+)\s+\d+\s").match(data, start)
        self.time = int(fields.group(1) or 0)
        self.width, self.height = int(fields.group(2)), int(fields.group(3))
        end = fields.end() + self.width * self.height * 3
        self.data = data[fields.end():end]
        return end

    def png(self, data):
        at, body, header = 8, bytearray(), None
        while at < len(data):
            length, kind = struct.unpack(">I4s", data[at:at + 8])
            chunk = data[at + 8:at + 8 + length]
            at += 12 + length
            if kind == b"IHDR":
                header = struct.unpack(">IIBBBBB", chunk)
            elif kind == b"IDAT":
                body += chunk
        self.width, self.height, depth, colour = header[:4]
        if depth != 8 or colour not in (2, 6) or header[6]:
            raise ValueError("a PNG of another kind than 8 bit RGB or RGBA")
        size = 4 if colour == 6 else 3
        raw, stride = zlib.decompress(bytes(body)), self.width * size
        rows, above = [], bytes(stride)
        for y in range(self.height):
            start = y * (stride + 1)
            kind, row = raw[start], bytearray(raw[start + 1:start + 1 + stride])
            if kind == 1:
                for i in range(size, stride):
                    row[i] = (row[i] + row[i - size]) & 255
            elif kind == 2:
                row = bytearray([(a + b) & 255 for a, b in zip(row, above)])
            elif kind == 3:
                for i in range(stride):
                    row[i] = (row[i] + (((row[i - size] if i >= size else 0) + above[i]) >> 1)) & 255
            elif kind == 4:
                for i in range(stride):
                    a = row[i - size] if i >= size else 0
                    b, c = above[i], above[i - size] if i >= size else 0
                    p = a + b - c
                    pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                    row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
            above = bytes(row)
            if size == 4:
                plain = bytearray(self.width * 3)
                plain[0::3], plain[1::3], plain[2::3] = row[0::4], row[1::4], row[2::4]
                rows.append(bytes(plain))
            else:
                rows.append(above)
        self.data = b"".join(rows)

    def at(self, x, y):
        i = (y * self.width + x) * 3
        return tuple(self.data[i:i + 3])

    def rect(self, x0, y0, x1, y1, step=1):
        """The pixels of a rectangle, by rows."""
        out = []
        for y in range(y0, y1, step):
            row = self.data[(y * self.width + x0) * 3:(y * self.width + x1) * 3]
            out.extend(zip(row[0::3 * step], row[1::3 * step], row[2::3 * step]))
        return out


def luminance(p):
    return RED[p[0]] + GREEN[p[1]] + BLUE[p[2]]


def contrast(p, q):
    a, b = luminance(p), luminance(q)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)


def lab(p):
    r, g, b = LINEAR[p[0]], LINEAR[p[1]], LINEAR[p[2]]
    l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def chroma(p):
    return math.hypot(*lab(p)[1:])


def apart(p, q):
    return math.dist(lab(p), lab(q))


def hue_apart(p, q):
    """The angle between two colours' hues, in degrees; 0 for greys."""
    a, b = lab(p), lab(q)
    if math.hypot(a[1], a[2]) < 0.012 or math.hypot(b[1], b[2]) < 0.012:
        return 0.0
    turn = abs(math.degrees(math.atan2(a[2], a[1]) - math.atan2(b[2], b[1]))) % 360
    return min(turn, 360 - turn)


def middle(pixels):
    """The median, channel by channel."""
    half = len(pixels) // 2
    return tuple(sorted(p[c] for p in pixels)[half] for c in range(3))


def colour_of(text):
    """A computed colour, (r, g, b, alpha); None for one not told so."""
    found = re.match(r"rgba?\(([^)]*)\)", text or "")
    if not found:
        return None
    parts = [float(v) for v in re.split(r"[,\s/]+", found.group(1).strip())]
    return (round(parts[0]), round(parts[1]), round(parts[2]), parts[3] if len(parts) > 3 else 1.0)


def difference(p, q):
    return abs(p[0] - q[0]) + abs(p[1] - q[1]) + abs(p[2] - q[2])


def clipped(picture, item, grow=0):
    x0 = max(0, math.floor(item["x"]) - grow)
    y0 = max(0, math.floor(item["y"]) - grow)
    x1 = min(picture.width, math.ceil(item["x"] + item["w"]) + grow)
    y1 = min(picture.height, math.ceil(item["y"] + item["h"]) + grow)
    return x0, y0, x1, y1


def fifth(values):
    """The value a fifth of VALUES is under: nearly the worst."""
    return sorted(values)[len(values) // 5]


def measure_text(before, after, run):
    """(contrast before, after) of a text's glyphs against the pixels
    around them, or None when nothing of it is seen."""
    x0, y0, x1, y1 = clipped(before, run)
    if x1 - x0 < 3 or y1 - y0 < 5 or (x1 - x0) * (y1 - y0) < 0.5 * run["w"] * run["h"]:
        return None
    step = 1 + int(math.sqrt((x1 - x0) * (y1 - y0) / 24000))
    old, new = before.rect(x0, y0, x1, y1, step), after.rect(x0, y0, x1, y1, step)
    named = colour_of(run.get("color"))
    if named and named[3] < 0.08:
        return None
    common, count = Counter(old).most_common(1)[0]
    flat = sum(1 for p in old if difference(p, common) <= 9) >= 0.4 * len(old)
    if flat:
        # Its ground is one colour: the glyphs are the pixels farthest
        # from it. What part of them the ink covers (thin small letters
        # never cover a pixel whole) is known from the author's colour.
        far = [difference(p, common) for p in old]
        most = max(far)
        if most < 12:
            return None
        order = sorted(range(len(old)), key=far.__getitem__, reverse=True)
        ink = [i for i in order if far[i] >= 0.85 * most]
        if len(ink) < 3:
            ink = order[:3]
        ground = [i for i in range(len(old)) if far[i] <= 0.06 * most]
        drawn = middle([old[i] for i in ink])
        cover = 1.0
        if named and named[3] > 0.99:
            whole = [named[c] - common[c] for c in range(3)]
            part = [drawn[c] - common[c] for c in range(3)]
            length = math.sqrt(sum(v * v for v in whole))
            if length > 20:
                along = sum(a * b for a, b in zip(whole, part)) / length
                if along < 0.5 * math.sqrt(sum(v * v for v in part)):
                    # (Something else lies over it: a closed menu's text.)
                    return None
                if along > 0.9 * math.sqrt(sum(v * v for v in part)):
                    cover = min(1.0, max(0.35, along / length))
        full = lambda ink_colour, base: tuple(min(255, max(0, round(base[c] + (ink_colour[c] - base[c]) / cover))) for c in range(3))
        old_ratio = contrast(full(drawn, common), common)
        base = middle([new[i] for i in ground])
        text = full(middle([new[i] for i in ink]), base)
        seen = Counter(new[i] for i in ground)
        ratios = []
        for p, times in seen.items():
            ratios.extend([contrast(text, p)] * times)
        return old_ratio, fifth(ratios)
    # A ground of many colours (a photo, a gradient): the glyphs are the
    # pixels of the author's colour, the ground those far from it.
    if not named or named[3] < 0.99:
        return None
    far = [difference(p, named) for p in old]
    ink = [i for i in range(len(old)) if far[i] <= 24]
    if len(ink) < 6:
        ink = sorted(range(len(old)), key=far.__getitem__)[:6]
        if far[ink[-1]] > 160:
            return None
    ground = [i for i in range(len(old)) if far[i] > 90]
    if len(ground) < 20 or len(ink) > 0.6 * len(old):
        return None
    drawn, text = middle([old[i] for i in ink]), middle([new[i] for i in ink])
    return fifth([contrast(drawn, old[i]) for i in ground]), fifth([contrast(text, new[i]) for i in ground])


def needed(run):
    large = run["size"] >= 24 or (run["size"] >= 18.6 and run["weight"] >= 700)
    return 3.0 if large else 4.5


SCROLLBAR = 15


def edges(picture, item, off=6):
    """(the colour inside a box's edge, the one around it), None when the
    view does not show both. Rounded corners are kept away from."""
    x, y, w, h = item["x"], item["y"], item["w"], item["h"]
    inside, outside = [], []
    depth = min(4, w / 4, h / 4)
    # (What a box that is as wide as the page has beside it is the page's
    # scrollbar, in a browser that shows one.)
    width = picture.width - (SCROLLBAR if x + w >= picture.width - SCROLLBAR else 0)
    for k in range(1, 12):
        along = 0.15 + 0.7 * k / 12
        for (ix, iy), (ox, oy) in (((x + w * along, y + depth), (x + w * along, y - off)),
                                   ((x + w * along, y + h - 1 - depth), (x + w * along, y + h + off)),
                                   ((x + depth, y + h * along), (x - off, y + h * along)),
                                   ((x + w - 1 - depth, y + h * along), (x + w + off, y + h * along))):
            ix, iy, ox, oy = int(ix), int(iy), int(ox), int(oy)
            if 0 <= ix < width and 0 <= iy < picture.height and 0 <= ox < width and 0 <= oy < picture.height:
                inside.append(picture.at(ix, iy))
                outside.append(picture.at(ox, oy))
    if len(inside) < 11:
        return None
    return middle(inside), middle(outside)


def inner(picture, item):
    """The colour of an element's ground: the one most of it shows."""
    x0, y0, x1, y1 = clipped(picture, item)
    if x1 - x0 < 1 or y1 - y0 < 1:
        return None
    step = 1 + int(math.sqrt((x1 - x0) * (y1 - y0) / 24000))
    return Counter(picture.rect(x0, y0, x1, y1, step)).most_common(1)[0][0]


def mean_difference(before, after, item):
    # (The pixels the element is painted into: its edges rounded.)
    x0, y0 = max(0, round(item["x"])), max(0, round(item["y"]))
    x1, y1 = min(before.width, round(item["x"] + item["w"])), min(before.height, round(item["y"] + item["h"]))
    total = count = worst = 0
    for y in range(y0, y1):
        a = before.data[(y * before.width + x0) * 3:(y * before.width + x1) * 3]
        b = after.data[(y * after.width + x0) * 3:(y * after.width + x1) * 3]
        count += len(a)
        if a != b:
            row = [abs(p - q) for p, q in zip(a, b)]
            total += sum(row)
            worst = max(worst, max(row))
    return (total / count if count else 0.0), worst


def record(path):
    """The frames of a record, one after the other."""
    with open(path, "rb") as source:
        data = source.read()
    at = 0
    while at < len(data):
        frame = Picture.__new__(Picture)
        at = frame.ppm(data, at)
        if len(frame.data) == frame.width * frame.height * 3:
            yield frame


def frames(most, path):
    """Prints the frames of a record that are too bright; whether none is."""
    count, worst, worst_time, over = 0, 0.0, 0, 0
    for frame in record(path):
        count += 1
        share = bright_blocks(frame)[0]
        if share > worst:
            worst, worst_time = share, frame.time
        if share * 100 > most:
            over += 1
            if over <= 5:
                print("%s: at %d ms %.1f %% bright" % (path, frame.time, share * 100))
    print("%s: %d frames, the brightest %.2f %% (at %d ms), %d above %g %%" % (path, count, worst * 100, worst_time, over, most))
    return count > 0 and not over


def bright_blocks(picture, covered=()):
    """(share of bright blocks, the same of those no rectangle of COVERED
    covers, the mean luminance)."""
    bright = open_blocks = open_bright = blocks = 0
    total = 0.0
    data, width = picture.data, picture.width
    for top in range(0, picture.height - 7, 8):
        rows = [data[(top + dy) * width * 3:(top + dy + 1) * width * 3] for dy in (1, 3, 5, 7)]
        for left in range(0, width - 7, 8):
            value = 0.0
            for row in rows:
                for x in (left + 1, left + 3, left + 5, left + 7):
                    i = x * 3
                    value += RED[row[i]] + GREEN[row[i + 1]] + BLUE[row[i + 2]]
            value /= 16
            blocks += 1
            total += value
            shines = value > BRIGHT
            bright += shines
            cx, cy = left + 4, top + 4
            if not any(x0 <= cx < x1 and y0 <= cy < y1 for x0, y0, x1, y1 in covered):
                open_blocks += 1
                open_bright += shines
    return bright / blocks, (open_bright / open_blocks if open_blocks else 0.0), total / blocks


def glare(picture, item):
    x0, y0, x1, y1 = clipped(picture, item)
    pixels = picture.rect(x0, y0, x1, y1, 1 + int(math.sqrt(max(1, (x1 - x0) * (y1 - y0)) / 12000)))
    return sum(1 for p in pixels if luminance(p) > BRIGHT) / max(1, len(pixels))


def mark(before, after, item):
    """What is drawn in a picture (a logo, an icon): (its colour before,
    after, what surrounds it before, after). The mark is what is farthest
    from the ground in the light picture, where its author saw it."""
    around = edges(before, item, 3)
    around_after = edges(after, item, 3)
    if not around or not around_after:
        return None
    x0, y0, x1, y1 = clipped(before, item)
    step = 1 + int(math.sqrt((x1 - x0) * (y1 - y0) / 24000))
    old, new = before.rect(x0, y0, x1, y1, step), after.rect(x0, y0, x1, y1, step)
    far = [difference(p, around[1]) for p in old]
    most = max(far)
    if most < 12:
        return None
    ink = [i for i in range(len(old)) if far[i] >= 0.8 * most]
    return middle([old[i] for i in ink]), middle([new[i] for i in ink]), around[1], around_after[1]


def numbers(before, after, items):
    pictures = [i for i in items if i["kind"] == "image"]
    covered = [clipped(before, i) for i in pictures if i["what"] != "svg" and (i["w"] < 0.9 * before.width or i["h"] < 0.9 * before.height)]
    bright, outside, mean = bright_blocks(after, covered)
    was, _, _ = bright_blocks(before)
    texts = poor = worse = lost = 0
    all_before, all_after = [], []
    for run in items:
        # (A smiley has colours of its own.)
        if run["kind"] != "text" or not any(c.isalnum() for c in run["text"]):
            continue
        found = measure_text(before, after, run)
        if not found:
            continue
        old, new = found
        texts += 1
        all_before.append(old)
        all_after.append(new)
        poor += new < 0.95 * needed(run) <= old
        worse += new < 0.9 * min(old, 7.0)
        lost += new < 1.6 <= old
    order, tints, close = Counter(), 0, 0
    seen = set()
    for item in items:
        if item["kind"] != "box":
            continue
        place = tuple(clipped(before, item))
        if place in seen:
            continue
        seen.add(place)
        old, new = edges(before, item), edges(after, item)
        if not old or not new:
            continue
        gap = apart(*old)
        if gap < 0.008:
            continue
        inside, around = lab(old[0]), lab(old[1])
        coloured = max(chroma(old[0]), chroma(old[1])) > 0.012
        if inside[0] > 0.8 and around[0] > 0.8 and not coloured:
            if item["h"] <= 48 and item["w"] <= 400:
                continue
            now = lab(new[0])[0] - lab(new[1])[0]
            order["flat" if abs(now) < 0.006 else "kept" if (now > 0) == (inside[0] > around[0]) else "turned"] += 1
        elif inside[0] > 0.8 and coloured and gap < 0.2:
            tints += 1
            close += apart(*new) >= 0.75 * gap
    same = changed = shining = 0
    for item in pictures:
        if item["w"] < 8 or item["h"] < 8:
            continue
        average, _ = mean_difference(before, after, item)
        same += average < 1.5
        changed += average >= 1.5
        shining += mean < 0.3 and glare(after, item) > 0.5
    half = lambda values: round(sorted(values)[len(values) // 2], 2) if values else None
    return {
        "bright-before": round(was, 4), "bright": round(bright, 4), "bright-outside": round(outside, 4), "mean": round(mean, 4),
        "texts": texts, "poor": poor, "worse": worse, "lost": lost, "contrast-before": half(all_before), "contrast": half(all_after),
        "order": {"kept": order["kept"], "flat": order["flat"], "turned": order["turned"]},
        "tints": {"distinct": close, "of": tints},
        "pictures": {"same": same, "changed": changed, "glaring": shining},
    }


def texts_in(items, item):
    grown = (item["x"] - 1, item["y"] - 1, item["x"] + item["w"] + 1, item["y"] + item["h"] + 1)
    return [t for t in items if t["kind"] == "text" and t["x"] >= grown[0] and t["y"] >= grown[1] - 4 and t["x"] + t["w"] <= grown[2] and t["y"] + t["h"] <= grown[3] + 4]


def demand(before, after, items, item, words):
    """Whether ITEM's element is as WORDS ask, and what was found."""
    name, value = words[0], float(words[1]) if len(words) > 1 else None
    if name in ("dark", "light"):
        ground = inner(after, item)
        y = luminance(ground)
        return (y < 0.08 if name == "dark" else y > 0.6), "#%02x%02x%02x" % ground
    if name == "kept":
        average, worst = mean_difference(before, after, item)
        return (worst <= 2 if value is None else average <= value), "mean difference %.2f, largest %d" % (average, worst)
    if name == "same":
        old, new = inner(before, item), inner(after, item)
        return max(abs(a - b) for a, b in zip(old, new)) <= 3, "#%02x%02x%02x, was #%02x%02x%02x" % (new + old)
    if name in ("contrast", "own-contrast"):
        found = [(measure_text(before, after, t), t) for t in texts_in(items, item)]
        found = [(m, t) for m, t in found if m]
        if not found:
            return False, "no text seen"
        if name == "contrast":
            worst = min(found, key=lambda f: f[0][1])
            return worst[0][1] >= 0.95 * value, "%.1f:1 \"%s\"" % (worst[0][1], worst[1]["text"])
        worst = min(found, key=lambda f: f[0][1] / min(f[0][0], 7))
        return worst[0][1] >= 0.9 * min(worst[0][0], 7), "%.1f:1, was %.1f:1 \"%s\"" % (worst[0][1], worst[0][0], worst[1]["text"])
    if name in ("above", "below", "distinct"):
        old, new = edges(before, item), edges(after, item)
        if not old or not new:
            return False, "its edges are not in view"
        if name == "distinct":
            return apart(*new) >= value * apart(*old), "%.3f apart, was %.3f" % (apart(*new), apart(*old))
        step = lab(new[0])[0] - lab(new[1])[0]
        return (step > 0.01 if name == "above" else step < -0.01), "#%02x%02x%02x in #%02x%02x%02x" % (new[0] + new[1])
    if name == "hue":
        old, new = inner(before, item), inner(after, item)
        turn = hue_apart(old, new)
        kept = chroma(new) >= 0.012 or chroma(old) < 0.012
        return turn <= value and kept, "%.0f degrees, #%02x%02x%02x, was #%02x%02x%02x" % ((turn,) + new + old)
    if name in ("mark", "faint", "mark-hue"):
        found = mark(before, after, item)
        if not found:
            return False, "nothing drawn in it"
        old, new, _, around = found
        if name != "mark-hue":
            seen = contrast(new, around)
            return (seen >= 0.95 * value if name == "mark" else seen <= value), "%.1f:1, #%02x%02x%02x on #%02x%02x%02x" % ((seen,) + new + around)
        turn = hue_apart(old, new)
        return turn <= value and (chroma(new) >= 0.012 or chroma(old) < 0.012), "%.0f degrees, #%02x%02x%02x, was #%02x%02x%02x" % ((turn,) + new + old)
    if name == "shadow":
        near, far = edges(after, item, 3), edges(after, item, 40)
        if not near or not far:
            return False, "its edges are not in view"
        return luminance(near[1]) <= luminance(far[1]) + 0.004, "#%02x%02x%02x beside it, #%02x%02x%02x farther out" % (near[1] + far[1])
    if name == "no-glare":
        share = 100 * glare(after, item)
        return share <= (10 if value is None else value), "%.0f%% of it bright" % share
    return False, "an unknown demand"


def check(before, after, items):
    """The demands of a page: (lines, how many were not met)."""
    lines, failed = [], 0
    for item in items:
        if item["kind"] != "expect":
            continue
        name = item["id"] or "%s \"%s\"" % (item["tag"], item["text"])
        for words in (part.split() for part in item["what"].split(";")):
            if not words:
                continue
            met, found = demand(before, after, items, item, words)
            failed += not met
            lines.append("%s %s: %s (%s)" % ("ok  " if met else "FAIL", name, " ".join(words), found))
    return lines, failed


def read_items(path):
    with open(path, encoding="utf-8") as source:
        return [json.loads(line) for line in source if line.strip()]


def main(arguments):
    option = arguments[0] if arguments and arguments[0].startswith("--") else ""
    files = arguments[1:] if option else arguments
    if option == "--glare" and files:
        for path in files:
            share, _, mean = bright_blocks(Picture(path))
            print("%s bright %.4f mean %.4f" % (path, share, mean))
        return 0
    if option == "--frames" and len(files) > 1:
        fine = [frames(float(files[0]), path) for path in files[1:]]
        return 0 if all(fine) else 1
    if len(files) != 3 or option not in ("", "--texts", "--check"):
        print(__doc__, file=sys.stderr)
        return 2
    before, after, items = Picture(files[0]), Picture(files[1]), read_items(files[2])
    if (before.width, before.height) != (after.width, after.height):
        print("dark_measure.py: the pictures are of two sizes", file=sys.stderr)
        return 2
    if option == "--check":
        lines, failed = check(before, after, items)
        print("\n".join(lines))
        return 1 if failed or not lines else 0
    if option == "--texts":
        for run in items:
            found = measure_text(before, after, run) if run["kind"] == "text" else None
            if found:
                note = "poor" if found[1] < 0.95 * needed(run) <= found[0] else "worse" if found[1] < 0.9 * min(found[0], 7.0) else ""
                print("%6.2f %6.2f %-5s %4d,%-4d %4.1fpx %s %s" % (found[0], found[1], note, run["x"], run["y"], run["size"], run["color"], run["text"]))
        return 0
    print(json.dumps(numbers(before, after, items)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

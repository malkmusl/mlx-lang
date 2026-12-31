#!/usr/bin/env python3
"""Makes the pictures of site/pictures.html (site/pictures): one picture in
each format the port's image decoders read, whole, turned by its EXIF
orientation, animated, cut off and larger. Needs Pillow; the files are kept
in the repository.

    python3 projects/webkit/tests/network/make_pictures.py
"""
import os

from PIL import Image, ImageDraw

SITE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "site", "pictures")


def quarters(width, height, see_through=True):
    """Red, green (half there), blue (a quarter there) and nothing, with a
    yellow box in the last quarter."""
    image = Image.new("RGBA", (width, height), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    x, y = width // 2, height // 2
    draw.rectangle((0, 0, x - 1, y - 1), fill=(255, 0, 0, 255))
    draw.rectangle((x, 0, width - 1, y - 1), fill=(0, 255, 0, 128))
    draw.rectangle((0, y, x - 1, height - 1), fill=(0, 0, 255, 64))
    draw.rectangle((x + x // 4, y + y // 4, width - x // 4, height - y // 4), fill=(240, 200, 16, 255))
    if see_through:
        return image
    ground = Image.new("RGBA", image.size, (255, 255, 255, 255))
    ground.alpha_composite(image)
    return ground.convert("RGB")


def vast(animation, out):
    """The animation, whose header (VP8X) now claims 6000 x 6000 pixels."""
    with open(animation, "rb") as file:
        whole = bytearray(file.read())
    assert whole[12:16] == b"VP8X"
    whole[24:30] = 2 * (6000 - 1).to_bytes(3, "little")
    with open(out, "wb") as file:
        file.write(whole)


def moving_gif(out):
    """64 x 64, for ever: red; a green box in the first quarter, which goes
    again; a blue one there, which brings back what was before it; and the
    whole picture yellow but for a see-through box there, of a frame with
    colours of its own."""
    def frame(place, size, colour, rows, disposal, clear=None):
        image = Image.new("P", size)
        image.putpalette(colour)
        image.putdata(rows)
        data = b"".join(blocks(image))
        head = b"\x21\xf9\4" + bytes([disposal << 2 | (clear is not None), 6, 0, clear or 0, 0])
        head += b"," + b"".join(number.to_bytes(2, "little") for number in (*place, *size)) + b"\x81"
        return head + bytes((colour + [0] * 12)[:12]) + b"\2" + data
    red, green, blue, yellow = [255, 0, 0], [0, 255, 0], [0, 0, 255], [255, 255, 0]
    hole = [1 if x < 32 and y < 32 else 0 for y in range(64) for x in range(64)]
    with open(out, "wb") as file:
        file.write(b"GIF89a\x40\0\x40\0\0\0\0\x21\xff\x0bNETSCAPE2.0\3\1\0\0\0")
        file.write(frame((0, 0), (64, 64), red, [0] * 4096, 1))
        file.write(frame((8, 8), (24, 24), green, [0] * 576, 2))
        file.write(frame((8, 8), (24, 24), blue, [0] * 576, 3))
        file.write(frame((0, 0), (64, 64), yellow + red, hole, 1, 1))
        file.write(b";")


def blocks(image):
    """The compressed data of a GIF frame of at most four colours, as
    codes that are never strings (each three bits, the strings begun anew
    before they need four)."""
    codes = []
    for index, number in enumerate(image.getdata()):
        if index % 2 == 0:
            codes.append(4)
        codes.append(number)
    codes.append(5)
    bits = sum(code << 3 * index for index, code in enumerate(codes))
    data = bits.to_bytes((3 * len(codes) + 7) // 8, "little")
    for start in range(0, len(data), 255):
        block = data[start:start + 255]
        yield bytes([len(block)]) + block
    yield b"\0"


def main():
    os.makedirs(SITE, exist_ok=True)

    def path(name):
        return os.path.join(SITE, name)

    small, solid = quarters(96, 64), quarters(96, 64, False)
    small.save(path("a.png"))
    small.save(path("lossless.webp"), lossless=True, exact=True)
    small.save(path("alpha.webp"), quality=90)
    solid.save(path("lossy.webp"), quality=90)
    solid.save(path("baseline.jpg"), quality=92)
    solid.save(path("progressive.jpg"), quality=92, progressive=True)
    turned = Image.Exif()
    turned[0x112] = 6
    solid.save(path("turned.jpg"), quality=92, exif=turned)
    solid.convert("P", palette=Image.Palette.ADAPTIVE).save(path("palette.png"))
    quarters(48, 48).save(path("icon.ico"), sizes=[(16, 16), (48, 48)])
    frames = [Image.new("RGB", (64, 64), colour) for colour in ((255, 0, 0), (0, 255, 0), (0, 0, 255))]
    frames[0].save(path("moving.webp"), save_all=True, append_images=frames[1:], duration=60, loop=0, lossless=True)
    vast(path("moving.webp"), path("vast.webp"))
    solid.convert("P", palette=Image.Palette.ADAPTIVE).save(path("whole.gif"), interlace=0)
    # (Four colours and nothing; the rows in four passes.)
    flat = Image.new("P", (96, 64), 3)
    flat.putpalette([255, 0, 0, 0, 255, 0, 0, 0, 255, 9, 9, 9, 240, 200, 16])
    for box, number in (((0, 0, 48, 32), 0), ((48, 0, 96, 32), 1), ((0, 32, 48, 64), 2), ((60, 40, 84, 56), 4)):
        flat.paste(number, box)
    flat.save(path("passes.gif"), interlace=1, transparency=3)
    moving_gif(path("moving.gif"))
    # The header of a picture of one pixel and nothing else, as pages have
    # it for no picture.
    with open(path("tiny.gif"), "wb") as file:
        file.write(b"GIF89a\1\0\1\0\0\0\0,")
    quarters(900, 600, False).convert("P", palette=Image.Palette.ADAPTIVE).save(path("large.gif"), interlace=0)
    quarters(900, 600).save(path("large.webp"), lossless=True, exact=True)
    quarters(900, 600, False).save(path("large.jpg"), quality=60)
    with open(path("large.jpg"), "rb") as file:
        whole = file.read()
    with open(path("cut.jpg"), "wb") as file:
        file.write(whole[:len(whole) // 2])
    with open(path("large.gif"), "rb") as file:
        whole = file.read()
    with open(path("cut.gif"), "wb") as file:
        file.write(whole[:len(whole) // 2])
    with open(path("a.png"), "rb") as file:
        whole = file.read()
    with open(path("no.png"), "wb") as file:
        file.write(whole[:20])


if __name__ == "__main__":
    main()

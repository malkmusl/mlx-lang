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
    quarters(900, 600).save(path("large.webp"), lossless=True, exact=True)
    quarters(900, 600, False).save(path("large.jpg"), quality=60)
    with open(path("large.jpg"), "rb") as file:
        whole = file.read()
    with open(path("cut.jpg"), "wb") as file:
        file.write(whole[:len(whole) // 2])
    with open(path("a.png"), "rb") as file:
        whole = file.read()
    with open(path("no.png"), "wb") as file:
        file.write(whole[:20])


if __name__ == "__main__":
    main()

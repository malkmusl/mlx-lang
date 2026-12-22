#!/usr/bin/env python3
"""The Lander installer app's icon (projects/desktop/apps/Lander.app/icon.png,
256x256): a crisp white landing arrow descending onto a storage volume bar
with a prism accent line, on a deep indigo-to-violet-to-cyan rounded square
matching Comet.app and Pulsar.app; drawn at 4x and scaled down.

    python3 tools/icons/lander.py projects/desktop/apps/Lander.app/icon.png
"""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 4
N = 256 * S
RADIUS = 48 * S


def lerp(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(len(a)))


def diagonal_gradient(size, c0, c1, c2):
    # Fast low-res gradient upscaled smoothly
    small = Image.new("RGBA", (64, 64))
    px = small.load()
    for y in range(64):
        for x in range(64):
            t = (x + y) / 126.0
            if t < 0.52:
                px[x, y] = lerp(c0, c1, t / 0.52)
            else:
                px[x, y] = lerp(c1, c2, (t - 0.52) / 0.48)
    return small.resize((size, size), Image.BICUBIC)


def horizontal_gradient(w, h, c0, c1, c2):
    small = Image.new("RGBA", (64, 2))
    px = small.load()
    for x in range(64):
        t = x / 63.0
        col = lerp(c0, c1, t / 0.5) if t < 0.5 else lerp(c1, c2, (t - 0.5) / 0.5)
        px[x, 0] = col
        px[x, 1] = col
    return small.resize((w, h), Image.BICUBIC)


def rounded_mask(size, inset, radius):
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        [inset, inset, size - 1 - inset, size - 1 - inset],
        radius=radius,
        fill=255,
    )
    return mask


def radial_glow(size, cx, cy, radius, color, strength):
    glow = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    px = glow.load()
    sc = 64.0 / size
    scx, scy, sr = cx * sc, cy * sc, radius * sc
    for y in range(64):
        for x in range(64):
            dx = x + 0.5 - scx
            dy = y + 0.5 - scy
            d = (dx * dx + dy * dy) ** 0.5 / sr
            if d < 1.0:
                fall = (1.0 - d) * (1.0 - d)
                px[x, y] = (color[0], color[1], color[2], round(fall * strength * 255))
    return glow.resize((size, size), Image.BICUBIC)


def arrow_mask(size):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    cx = size // 2
    # Vertical shaft with rounded top cap, extending seamlessly into the chevron
    shaft_w = 28 * S
    top_y = 44 * S
    mid_y = 146 * S
    d.rounded_rectangle(
        [cx - shaft_w // 2, top_y, cx + shaft_w // 2, mid_y],
        radius=shaft_w // 2,
        fill=255,
    )
    # Bold rounded chevron arrowhead pointing down onto the drive bay
    tip_y = 152 * S
    wing_x = 56 * S
    wing_y = 100 * S
    stroke = 26 * S
    d.line([(cx - wing_x, wing_y), (cx, tip_y)], fill=255, width=stroke, joint="curve")
    d.line([(cx + wing_x, wing_y), (cx, tip_y)], fill=255, width=stroke, joint="curve")
    for px, py in [(cx - wing_x, wing_y), (cx + wing_x, wing_y), (cx, tip_y)]:
        r = stroke // 2
        d.ellipse([px - r, py - r, px + r, py + r], fill=255)
    return mask


def drive_mask(size):
    mask = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(mask)
    x0, y0, x1, y1 = 44 * S, 168 * S, 212 * S, 212 * S
    d.rounded_rectangle([x0, y0, x1, y1], radius=16 * S, fill=255)
    return mask


def main():
    out_path = sys.argv[1]
    tile_mask = rounded_mask(N, 0, RADIUS)

    # Full-bleed rounded square matching Comet.app and Pulsar.app (radius 48).
    bg = diagonal_gradient(
        N,
        (36, 48, 134, 255),   # deep indigo
        (106, 62, 198, 255),  # violet
        (46, 168, 224, 255),  # cyan
    )
    icon = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    icon.paste(bg, (0, 0), tile_mask)

    # Soft prism glow beneath the arrow
    glow = radial_glow(N, N / 2, 162 * S, 108 * S, (125, 220, 255), 0.38)
    clipped_glow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    clipped_glow.paste(glow, (0, 0), tile_mask)
    icon = Image.alpha_composite(icon, clipped_glow)

    glow2 = radial_glow(N, 76 * S, 64 * S, 96 * S, (165, 130, 255), 0.25)
    clipped_glow2 = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    clipped_glow2.paste(glow2, (0, 0), tile_mask)
    icon = Image.alpha_composite(icon, clipped_glow2)

    # Combined foreground shape masks
    arrow = arrow_mask(N)
    drive = drive_mask(N)
    combined = Image.new("L", (N, N), 0)
    combined.paste(255, (0, 0), arrow)
    combined.paste(255, (0, 0), drive)

    # Soft drop shadow
    shadow = Image.new("RGBA", (N, N), (14, 18, 42, 0))
    shadow.putalpha(combined.filter(ImageFilter.GaussianBlur(7 * S)).point(lambda v: round(v * 0.48)))
    shadow_shifted = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    shadow_shifted.paste(shadow, (0, 5 * S))
    shadow_clipped = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    shadow_clipped.paste(shadow_shifted, (0, 0), tile_mask)
    icon = Image.alpha_composite(icon, shadow_clipped)

    # Crisp white storage drive pad
    drive_fill = diagonal_gradient(
        N,
        (252, 253, 255, 255),
        (235, 240, 252, 255),
        (214, 224, 246, 255),
    )
    icon.paste(drive_fill, (0, 0), drive)

    # Prism accent progress stripe inside the drive bar + status LED dot
    sx0, sy0, sx1, sy1 = 62 * S, 186 * S, 174 * S, 194 * S
    stripe_mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(stripe_mask).rounded_rectangle([sx0, sy0, sx1, sy1], radius=4 * S, fill=255)
    stripe_grad = horizontal_gradient(
        sx1 - sx0,
        sy1 - sy0,
        (114, 92, 246, 255),
        (78, 174, 250, 255),
        (232, 92, 160, 255),
    )
    icon.paste(stripe_grad, (sx0, sy0), stripe_mask.crop((sx0, sy0, sx1, sy1)))

    # Status dot on the right of the drive bar
    led_cx, led_cy, led_r = 190 * S, 190 * S, 5 * S
    led_mask = Image.new("L", (N, N), 0)
    ImageDraw.Draw(led_mask).ellipse(
        [led_cx - led_r, led_cy - led_r, led_cx + led_r, led_cy + led_r], fill=255
    )
    icon.paste(Image.new("RGBA", (N, N), (64, 204, 164, 255)), (0, 0), led_mask)

    # Crisp white landing arrow
    arrow_fill = Image.new("RGBA", (N, N), (255, 255, 255, 255))
    icon.paste(arrow_fill, (0, 0), arrow)

    # Re-clip outer rounded corners cleanly
    final = Image.new("RGBA", (N, N), (0, 0, 0, 0))
    final.paste(icon, (0, 0), tile_mask)

    final.resize((256, 256), Image.LANCZOS).save(out_path, optimize=True)


if __name__ == "__main__":
    main()

"""Draws the addon's own art into Media/ as .tga files the game loads.

    python tools/make_art.py            write every file
    python tools/make_art.py --preview FILE   also write FILE (.png): every image on a dark background

Needs Pillow (pip install pillow). Everything is drawn from shapes at four times its size and scaled
down, so edges stay smooth; the output is deterministic, so re-running only changes what the code
changes. WoW needs power-of-two sizes and 32-bit images with alpha.

    Icons/Levels, Icons/Trophy, Icons/Target, Icons/Star, Icons/Skull   64x64, the dashboard's icons
    Banner/Cloth   128x256  grey banner cloth with folds; the game tints it with the team's color
    Banner/Trim    128x256  the gold edge and rod drawn over the cloth (not tinted)
    Frame/Plaque   512x128  the title plate across the top of the window
    Frame/Corner   64x64    the gold bracket in each corner of the window (the top-left one; the game
                            flips it for the others)
"""
from __future__ import annotations

import argparse
import math
import random
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
MEDIA = ROOT / "Media"
SS = 4  # supersampling

GOLD_TOP, GOLD_BOTTOM, GOLD_EDGE = (255, 238, 150, 255), (178, 112, 20, 255), (62, 36, 4, 255)
IRON_TOP, IRON_BOTTOM = (64, 58, 54, 255), (20, 18, 17, 255)


# ---------------------------------------------------------------------------------------------
# Drawing helpers (all at supersampled size)
# ---------------------------------------------------------------------------------------------

def blank(w: int, h: int) -> Image.Image:
    return Image.new("RGBA", (w, h), (0, 0, 0, 0))


def mask(size: tuple[int, int], draw) -> Image.Image:
    m = Image.new("L", size, 0)
    draw(ImageDraw.Draw(m))
    return m


def gradient(size: tuple[int, int], top, bottom) -> Image.Image:
    """Vertical gradient from `top` to `bottom`."""
    ramp = Image.linear_gradient("L").resize(size)
    return Image.composite(Image.new("RGBA", size, bottom), Image.new("RGBA", size, top), ramp)


def paint(dst: Image.Image, m: Image.Image, fill) -> None:
    """Composites `fill` (a color or an image) onto dst through mask m."""
    layer = Image.new("RGBA", dst.size, fill) if isinstance(fill, tuple) else fill.copy()
    alpha = ImageChops.multiply(m, layer.getchannel("A"))
    layer.putalpha(alpha)
    dst.alpha_composite(layer)


def grow(m: Image.Image, px: int) -> Image.Image:
    return m.filter(ImageFilter.MaxFilter(px * 2 + 1)) if px > 0 else m


def shrink(m: Image.Image, px: int) -> Image.Image:
    return m.filter(ImageFilter.MinFilter(px * 2 + 1)) if px > 0 else m


def minus(a: Image.Image, b: Image.Image) -> Image.Image:
    return ImageChops.subtract(a, b)


def both(a: Image.Image, b: Image.Image) -> Image.Image:
    return ImageChops.multiply(a, b)


def either(a: Image.Image, b: Image.Image) -> Image.Image:
    return ImageChops.lighter(a, b)


def scaled(m: Image.Image, alpha: float) -> Image.Image:
    return m.point(lambda v: int(v * alpha))


def solid_object(img: Image.Image, shape: Image.Image, top, bottom, edge, outline: int, bevel: int) -> None:
    """A filled shape with a dark outline, a vertical gradient and a soft darker rim inside."""
    paint(img, grow(shape, outline), edge)
    paint(img, shape, gradient(img.size, top, bottom))
    rim = minus(shape, shrink(shape, bevel)).filter(ImageFilter.GaussianBlur(bevel / 2))
    paint(img, both(rim, shape), (0, 0, 0, 70))


def finish(img: Image.Image, size: tuple[int, int]) -> Image.Image:
    return img.resize(size, Image.LANCZOS)


# ---------------------------------------------------------------------------------------------
# Icons (64x64)
# ---------------------------------------------------------------------------------------------

S = 64 * SS


def icon_levels() -> Image.Image:
    img = blank(S, S)
    arrow = mask((S, S), lambda d: d.polygon(
        [(128, 18), (236, 126), (170, 126), (170, 236), (86, 236), (86, 126), (20, 126)], fill=255))
    solid_object(img, arrow, (170, 255, 140, 255), (24, 140, 36, 255), (8, 42, 10, 255), 10, 14)
    left = mask((S, S), lambda d: d.rectangle((0, 0, 127, S), fill=255))
    paint(img, both(arrow, left), (255, 255, 255, 46))
    return finish(img, (64, 64))


def icon_trophy() -> Image.Image:
    img = blank(S, S)

    def cup(d):
        d.chord((56, -100, 200, 158), 0, 180, fill=255)
        d.polygon([(112, 150), (144, 150), (152, 198), (104, 198)], fill=255)
        d.rounded_rectangle((88, 186, 168, 206), 6, fill=255)
        d.rounded_rectangle((68, 200, 188, 238), 10, fill=255)
        d.ellipse((20, 42, 96, 122), outline=255, width=16)
        d.ellipse((160, 42, 236, 122), outline=255, width=16)

    shape = mask((S, S), cup)
    solid_object(img, shape, GOLD_TOP, GOLD_BOTTOM, GOLD_EDGE, 9, 14)
    paint(img, mask((S, S), lambda d: d.ellipse((60, 18, 196, 44), fill=255)), (150, 92, 14, 255))
    paint(img, mask((S, S), lambda d: d.ellipse((60, 18, 196, 44), outline=255, width=5)), (255, 240, 170, 255))
    shine = mask((S, S), lambda d: d.ellipse((78, 46, 104, 132), fill=255)).filter(ImageFilter.GaussianBlur(4))
    paint(img, both(shine, shape), (255, 255, 255, 110))
    return finish(img, (64, 64))


def icon_target() -> Image.Image:
    img = blank(S, S)
    c = 128

    def ring(r):
        return mask((S, S), lambda d: d.ellipse((c - r, c - r, c + r, c + r), fill=255))

    def ticks(d):
        for x0, y0, x1, y1 in ((120, 4, 136, 64), (120, 192, 136, 252), (4, 120, 64, 136), (192, 120, 252, 136)):
            d.rectangle((x0, y0, x1, y1), fill=255)

    whole = either(ring(100), mask((S, S), ticks))
    paint(img, grow(whole, 8), (40, 6, 6, 255))
    red = gradient((S, S), (255, 92, 72, 255), (150, 14, 14, 255))
    white = gradient((S, S), (252, 248, 238, 255), (196, 186, 176, 255))
    for r, fill in ((100, red), (78, white), (56, red), (34, white), (14, red)):
        paint(img, ring(r), fill)
    paint(img, mask((S, S), ticks), (48, 10, 10, 255))
    gloss = mask((S, S), lambda d: d.ellipse((52, 40, 150, 110), fill=255)).filter(ImageFilter.GaussianBlur(10))
    paint(img, both(gloss, ring(100)), (255, 255, 255, 60))
    return finish(img, (64, 64))


def icon_star() -> Image.Image:
    img = blank(S, S)
    cx, cy, outer, inner = 128, 136, 114, 48
    points = []
    for i in range(10):
        a = -math.pi / 2 + i * math.pi / 5
        r = outer if i % 2 == 0 else inner
        points.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    shape = mask((S, S), lambda d: d.polygon(points, fill=255))
    solid_object(img, shape, (255, 242, 160, 255), (208, 132, 18, 255), GOLD_EDGE, 9, 10)
    # Facets: every other triangle from the center is a little darker, so the star looks cut.
    for i in range(0, 10, 2):
        facet = mask((S, S), lambda d, i=i: d.polygon([(cx, cy), points[i], points[(i + 1) % 10]], fill=255))
        paint(img, both(facet, shape), (90, 50, 0, 60))
    return finish(img, (64, 64))


def icon_skull() -> Image.Image:
    img = blank(S, S)

    def head(d):
        d.ellipse((38, 14, 218, 188), fill=255)
        d.rounded_rectangle((74, 132, 182, 238), 22, fill=255)

    shape = mask((S, S), head)
    solid_object(img, shape, (252, 248, 236, 255), (176, 166, 150, 255), (24, 20, 18, 255), 9, 16)
    dark = (24, 18, 16, 255)
    paint(img, mask((S, S), lambda d: (d.ellipse((60, 92, 122, 150), fill=255), d.ellipse((134, 92, 196, 150), fill=255))), dark)
    paint(img, mask((S, S), lambda d: d.polygon([(128, 152), (112, 182), (144, 182)], fill=255)), dark)

    def teeth(d):
        d.line((90, 210, 166, 210), fill=255, width=5)
        for x in (104, 120, 136, 152):
            d.line((x, 196, x, 232), fill=255, width=5)

    paint(img, both(mask((S, S), teeth), shape), (60, 52, 46, 255))
    shine = mask((S, S), lambda d: d.ellipse((70, 26, 150, 80), fill=255)).filter(ImageFilter.GaussianBlur(10))
    paint(img, both(shine, shape), (255, 255, 255, 80))
    return finish(img, (64, 64))


# ---------------------------------------------------------------------------------------------
# Banner (128x256): a swallowtail cloth with folds, and its gold trim and rod
# ---------------------------------------------------------------------------------------------

BW, BH = 128 * SS, 256 * SS
CLOTH = [(64, 80), (448, 80), (448, 1000), (256, 856), (64, 1000)]


def banner_cloth() -> Image.Image:
    shape = mask((BW, BH), lambda d: d.polygon(CLOTH, fill=255))
    # Brightness across the cloth: darker toward the edges, with two soft folds.
    row = []
    for x in range(BW):
        u = min(max((x - 64) / 384, 0), 1)
        b = 0.6 + 0.4 * math.sin(math.pi * u) ** 0.7 + 0.08 * math.sin(2 * math.pi * 2.5 * u)
        row.append(int(max(0, min(1, b)) * 255))
    across = Image.new("L", (BW, 1))
    across.putdata(row)
    across = across.resize((BW, BH))
    down = Image.linear_gradient("L").resize((BW, BH)).point(lambda v: 255 - int(v * 0.22))
    light = ImageChops.multiply(across, down)
    random.seed(7)
    noise = Image.effect_noise((BW // 4, BH // 4), 10).resize((BW, BH)).point(lambda v: 255 - abs(v - 128) // 3)
    light = ImageChops.multiply(light, noise)
    # Shade under the rod.
    under_rod = Image.linear_gradient("L").resize((BW, 120)).point(lambda v: 150 + int(v * 105 / 255))
    shade = Image.new("L", (BW, BH), 255)
    shade.paste(under_rod, (0, 80))
    light = ImageChops.multiply(light, shade)
    img = Image.merge("RGBA", (light, light, light, shape))
    return finish(img, (128, 256))


def banner_trim() -> Image.Image:
    img = blank(BW, BH)
    shape = mask((BW, BH), lambda d: d.polygon(CLOTH, fill=255))
    no_top = mask((BW, BH), lambda d: d.rectangle((0, 110, BW, BH), fill=255))
    paint(img, both(minus(grow(shape, 6), shape), no_top), GOLD_EDGE)
    band = both(minus(shape, shrink(shape, 16)), no_top)
    paint(img, band, gradient((BW, BH), GOLD_TOP, GOLD_BOTTOM))
    paint(img, both(minus(shrink(shape, 16), shrink(shape, 20)), no_top), (40, 24, 4, 200))

    def rod(d):
        d.rounded_rectangle((24, 62, 488, 100), 16, fill=255)
        d.ellipse((4, 54, 58, 108), fill=255)
        d.ellipse((454, 54, 508, 108), fill=255)

    rod_shape = mask((BW, BH), rod)
    solid_object(img, rod_shape, (255, 236, 150, 255), (150, 92, 14, 255), GOLD_EDGE, 6, 8)
    return finish(img, (128, 256))


# ---------------------------------------------------------------------------------------------
# Window pieces
# ---------------------------------------------------------------------------------------------

PW, PH = 512 * SS, 128 * SS


def plaque() -> Image.Image:
    img = blank(PW, PH)

    def p(points):
        return [(x * SS, y * SS) for x, y in points]

    plate = mask((PW, PH), lambda d: d.polygon(p([(58, 22), (454, 22), (494, 64), (454, 106), (58, 106), (18, 64)]), fill=255))
    wings = mask((PW, PH), lambda d: (
        d.polygon(p([(30, 46), (2, 26), (14, 64), (2, 102), (30, 82)]), fill=255),
        d.polygon(p([(482, 46), (510, 26), (498, 64), (510, 102), (482, 82)]), fill=255)))
    paint(img, grow(wings, 2 * SS), GOLD_EDGE)
    paint(img, wings, gradient((PW, PH), (92, 84, 78, 255), (26, 23, 21, 255)))
    paint(img, minus(grow(wings, 1 * SS), wings), (200, 150, 60, 255))

    paint(img, grow(plate, 2 * SS), GOLD_EDGE)
    paint(img, plate, gradient((PW, PH), IRON_TOP, IRON_BOTTOM))
    random.seed(11)
    grain = Image.effect_noise((PW // 8, PH // 8), 12).resize((PW, PH)).point(lambda v: abs(v - 128) // 2)
    paint(img, both(plate, grain), (0, 0, 0, 255))
    band = minus(plate, shrink(plate, 5 * SS))
    paint(img, band, gradient((PW, PH), GOLD_TOP, GOLD_BOTTOM))
    inner = minus(shrink(plate, 9 * SS), shrink(plate, 10 * SS))
    paint(img, inner, (214, 160, 60, 255))
    for x in (40, 472):
        rivet = mask((PW, PH), lambda d, x=x: d.ellipse(((x - 5) * SS, 59 * SS, (x + 5) * SS, 69 * SS), fill=255))
        solid_object(img, rivet, GOLD_TOP, GOLD_BOTTOM, GOLD_EDGE, SS, 2 * SS)
    return finish(img, (512, 128))


def corner() -> Image.Image:
    img = blank(S, S)

    def bracket(d):
        d.polygon([(0, 0), (210, 0), (186, 26), (26, 26), (26, 186), (0, 210)], fill=255)
        d.polygon([(64, 40), (88, 64), (64, 88), (40, 64)], fill=255)

    shape = mask((S, S), bracket)
    solid_object(img, shape, GOLD_TOP, GOLD_BOTTOM, GOLD_EDGE, 6, 8)
    rivet = mask((S, S), lambda d: d.ellipse((4, 4, 22, 22), fill=255))
    paint(img, rivet, (120, 76, 12, 255))
    return finish(img, (64, 64))


ART = {
    "Icons/Levels": icon_levels,
    "Icons/Trophy": icon_trophy,
    "Icons/Target": icon_target,
    "Icons/Star": icon_star,
    "Icons/Skull": icon_skull,
    "Banner/Cloth": banner_cloth,
    "Banner/Trim": banner_trim,
    "Frame/Plaque": plaque,
    "Frame/Corner": corner,
}


def preview(images: dict[str, Image.Image], path: Path) -> None:
    sheet = Image.new("RGBA", (1100, 620), (34, 30, 27, 255))
    x = y = 16
    row_height = 0
    for name, img in images.items():
        shown = img
        if name == "Banner/Cloth":  # as the game shows it: tinted, with the trim on top
            tinted = ImageChops.multiply(img, Image.new("RGBA", img.size, (60, 110, 255, 255)))
            tinted.alpha_composite(images["Banner/Trim"])
            shown = tinted
        big = shown.resize((shown.width * 2, shown.height * 2), Image.NEAREST) if shown.width <= 64 else shown
        if x + big.width > sheet.width - 16:
            x, y, row_height = 16, y + row_height + 16, 0
        sheet.alpha_composite(big, (x, y))
        x += big.width + 16
        row_height = max(row_height, big.height)
    sheet.save(path)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--preview", type=Path, metavar="FILE", help="also write a preview of every image")
    args = parser.parse_args()
    images = {}
    for name, draw in ART.items():
        img = draw()
        out = MEDIA / f"{name}.tga"
        out.parent.mkdir(parents=True, exist_ok=True)
        img.save(out, format="TGA")
        images[name] = img
        print(f"wrote {out.relative_to(ROOT)} {img.size[0]}x{img.size[1]}")
    if args.preview:
        preview(images, args.preview)
        print(f"wrote {args.preview}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

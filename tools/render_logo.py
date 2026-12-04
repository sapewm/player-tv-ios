"""Renders the Player TV logo (the P whose bowl is a play button) into the iOS asset catalog.

Geometry copied from the Player TV branding (256-unit grid). Run: python tools/render_logo.py
Needs Pillow. Writes App/Resources/Assets.xcassets/{AppIcon.appiconset, LogoDark.imageset, LogoLight.imageset}.
"""
import json
import math
import os

from PIL import Image, ImageDraw

INK = (0x0B, 0x10, 0x20)
LAGON = (0x1F, 0xC8, 0xA9)
LAGON_DEEP = (0x0A, 0x7A, 0x68)
WHITE = (255, 255, 255)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "App", "Resources", "Assets.xcassets")


def quad(p0, c, p1, n=24):
    return [((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * c[0] + t ** 2 * p1[0],
             (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * c[1] + t ** 2 * p1[1]) for t in (i / n for i in range(1, n + 1))]


def p_shape():
    pts = [(68, 36), (134, 36)]
    # Arc of radius 66 centred on (134, 102), from the top (-90 deg) through the right side to the bottom (+90 deg).
    pts += [(134 + 66 * math.cos(a), 102 + 66 * math.sin(a)) for a in (math.radians(-90 + i * 180 / 96) for i in range(1, 97))]
    pts += [(100, 168), (100, 212)]
    pts += quad((100, 212), (100, 220), (92, 220))
    pts += [(68, 220)]
    pts += quad((68, 220), (60, 220), (60, 212))
    pts += [(60, 44)]
    pts += quad((60, 44), (60, 36), (68, 36))
    return pts


def triangle():
    pts = [(100, 72)]
    pts += quad((100, 72), (100, 65), (106.06, 68.5))
    pts += [(158.02, 98.5)]
    pts += quad((158.02, 98.5), (164.09, 102), (158.02, 105.5))
    pts += [(106.06, 135.5)]
    pts += quad((106.06, 135.5), (100, 139), (100, 132))
    return pts


def render(size, bg, p_color, tri_color, scale_in_grid=1.0, offset=(0.0, 0.0)):
    ss = 4  # supersampling
    big = size * ss
    img = Image.new("RGBA", (big, big), bg if bg else (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    k = big / 256.0

    def tr(pts):
        return [((offset[0] + x * scale_in_grid) * k, (offset[1] + y * scale_in_grid) * k) for x, y in pts]

    d.polygon(tr(p_shape()), fill=p_color)
    d.polygon(tr(triangle()), fill=tri_color)
    return img.resize((size, size), Image.LANCZOS)


def write_imageset(name, renders):
    folder = os.path.join(ROOT, name + ".imageset")
    os.makedirs(folder, exist_ok=True)
    images = []
    for scale, img in renders:
        fn = f"{name.lower()}@{scale}x.png"
        img.save(os.path.join(folder, fn))
        images.append({"idiom": "universal", "filename": fn, "scale": f"{scale}x"})
    with open(os.path.join(folder, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump({"images": images, "info": {"author": "xcode", "version": 1}}, f, indent=2)


def main():
    # App icon: full-bleed ink square (iOS draws the rounded corners), symbol as on the Android icon.
    icon = render(1024, INK + (255,), WHITE, LAGON, 0.74, (33.8, 33.28)).convert("RGB")
    folder = os.path.join(ROOT, "AppIcon.appiconset")
    os.makedirs(folder, exist_ok=True)
    icon.save(os.path.join(folder, "icon-1024.png"))
    with open(os.path.join(folder, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump({"images": [{"filename": "icon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
                   "info": {"author": "xcode", "version": 1}}, f, indent=2)
    # Symbols for the top bar: white P on dark screens, ink P on light screens (36 pt high).
    write_imageset("LogoDark", [(s, render(36 * s, None, WHITE, LAGON)) for s in (1, 2, 3)])
    write_imageset("LogoLight", [(s, render(36 * s, None, INK, LAGON_DEEP)) for s in (1, 2, 3)])
    # Launch screen logo (centred on ink).
    write_imageset("LaunchLogo", [(s, render(120 * s, None, WHITE, LAGON)) for s in (1, 2, 3)])
    print("logo ok")


if __name__ == "__main__":
    main()

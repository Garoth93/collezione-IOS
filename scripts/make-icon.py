#!/usr/bin/env python3
"""Generates the app icon: three collectible covers fanned out on an indigo
gradient. No transparency (App Store).
   python3 scripts/make-icon.py apps/Collezione/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png"""
import math
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 2
W = 1024 * S
a, b = (124, 104, 240), (58, 40, 158)
small = Image.new("RGB", (256, 256))
px = small.load()
for y in range(256):
    for x in range(256):
        t = (x * 0.35 + y * 0.65) / 255
        px[x, y] = tuple(round(a[i] + (b[i] - a[i]) * t) for i in range(3))
icon = small.resize((W, W), Image.BICUBIC).convert("RGBA")


def cookie(d, cx, cy, r, lobes, depth, fill, rot=0.0):
    pts = []
    for i in range(720):
        t = i / 720 * 2 * math.pi
        k = r * (1 - depth + depth * math.cos(lobes * t))
        pts.append((cx + k * math.cos(t + rot), cy + k * math.sin(t + rot)))
    d.polygon(pts, fill=fill)


def card(color, shape, lobes, depth, angle, dx, dy, w=390, h=560):
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    x0, y0 = W / 2 - w * S / 2, W / 2 - h * S / 2
    x1, y1 = x0 + w * S, y0 + h * S
    d.rounded_rectangle([x0, y0, x1, y1], radius=64 * S, fill=(255, 251, 255, 255))
    m = 26 * S
    d.rounded_rectangle([x0 + m, y0 + m, x1 - m, y1 - m], radius=42 * S, fill=color)
    cookie(d, W / 2, W / 2, 118 * S, lobes, depth, shape, 0.2)
    layer = layer.rotate(angle, resample=Image.BICUBIC, center=(W / 2, W / 2 + 420 * S), translate=(dx * S, dy * S))
    shadow = Image.new("RGBA", (W, W), (20, 8, 80, 0))
    shadow.putalpha(layer.getchannel("A").point(lambda v: int(v * 0.42)))
    icon.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(22 * S)), (0, 12 * S))
    icon.alpha_composite(layer)


card((0, 150, 136, 255), (178, 240, 230, 255), 4, 0.16, 17, 0, 30)
card((232, 96, 76, 255), (255, 218, 208, 255), 8, 0.12, -17, 0, 30)
card((255, 196, 60, 255), (92, 62, 0, 255), 9, 0.09, 0, 0, -6)
icon.convert("RGB").resize((1024, 1024), Image.LANCZOS).save(sys.argv[1], optimize=True)

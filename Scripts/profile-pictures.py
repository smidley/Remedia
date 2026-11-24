#!/usr/bin/env python3
"""Draws the fifteen profile pictures that are a scene or a thing, with nobody in them.

They join the pictures that have a character, at high quality and resolution. Their look follows
the made-up films of tools/screenshots/demo/remedia (a lantern on a night sea, a lit arc over a
desert dish, a gilded lobby, a misty mountain lake) and the scenes docs-site/shots/art.py draws.

    python3 Scripts/profile-pictures.py              draws all fifteen into Branding/ProfilePictures
                                                     and lists them, then run Scripts/make-icons.py
    python3 Scripts/profile-pictures.py lighthouse   draws the named ones only
    python3 Scripts/profile-pictures.py --sheet f    also saves them side by side, to look at

A picture is 1024 px, round, drawn to its edge, at twice that size and scaled down. Every number
that is random has a seed, so a picture is the same each time it is drawn. A file's name is what
a saved choice holds: a picture that has shipped is drawn again under its name, never renamed.
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PICTURES = os.path.join(ROOT, "Branding", "ProfilePictures")
SIZE = 1024
R = SIZE * 2  # the size drawn at
Y, X = (np.mgrid[0:R, 0:R].astype(np.float32) + 0.5) / R  # every pixel's place, 0 to 1


# MARK: - The tools

def c(colour):
    return np.array([int(colour[i:i + 2], 16) for i in (1, 3, 5)], np.float32) / 255


def lerp(a, b, t):
    return a + (b - a) * t


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def ramp(t, stops):
    """Colours along t: stops are (place, colour)."""
    places = [p for p, _ in stops]
    colours = np.array([c(h) for _, h in stops])
    return np.stack([np.interp(t, places, colours[:, k]) for k in range(3)], -1).astype(np.float32)


def put(img, colour, mask):
    """`colour` laid over the picture where the mask is."""
    return img + (np.asarray(colour, np.float32) - img) * mask[..., None]


def add(img, colour, mask):
    """Light added to the picture where the mask is."""
    return img + np.asarray(colour, np.float32) * mask[..., None]


def dist(cx, cy, sx=1.0, sy=1.0):
    return np.hypot((X - cx) / sx, (Y - cy) / sy)


def disc(cx, cy, r, soft=1.5):
    return np.clip((r - dist(cx, cy)) * R / soft, 0, 1)


def glow(img, cx, cy, r, colour, k=1.0, sx=1.0, sy=1.0):
    return add(img, c(colour) * k, np.exp(-(dist(cx, cy, sx, sy) / r) ** 2))


def resized(a, n, how):
    return np.asarray(Image.fromarray(np.ascontiguousarray(a, np.float32)).resize((n, n), how))


def blur(a, sigma):
    """A Gaussian blur, sigma as a share of the picture. Worked at a quarter of the size."""
    n, pad = R // 4, R // 16
    f = np.fft.fftfreq(n + 2 * pad)
    kernel = np.exp(-2 * (np.pi * sigma * n) ** 2 * (f[:, None] ** 2 + f[None, :] ** 2))
    layers = a[..., None] if a.ndim == 2 else a
    out = []
    for k in range(layers.shape[-1]):
        small = np.pad(resized(layers[..., k], n, Image.BOX), pad, mode="edge")
        soft = np.fft.ifft2(np.fft.fft2(small) * kernel).real[pad:-pad, pad:-pad]
        out.append(resized(soft, R, Image.BICUBIC))
    out = np.stack(out, -1)
    return out[..., 0] if a.ndim == 2 else out


def bloom(img, over=0.7, sigma=0.02, k=0.7):
    """What is bright spills light around itself."""
    return img + blur(np.clip(img - over, 0, None), sigma) * k


def noise(seed, cells=4, octaves=5, stretch=(1.0, 1.0)):
    """Cloud-like noise, 0 to 1. `stretch` is how many more cells across and down."""
    rng = np.random.default_rng(seed)
    total, weight, amp = np.zeros((R, R), np.float32), 0.0, 1.0
    for o in range(octaves):
        w = max(2, round(cells * 2 ** o * stretch[0])) + 3
        h = max(2, round(cells * 2 ** o * stretch[1])) + 3
        grid = Image.fromarray(rng.random((h, w)).astype(np.float32))
        total += np.asarray(grid.resize((R, R), Image.BICUBIC)) * amp
        weight += amp
        amp *= 0.5
    return np.clip((total / weight - 0.5) * 2.2 + 0.5, 0, 1)


class Mask:
    """Shapes drawn with hard edges, read back soft."""

    def __init__(self):
        self.image = Image.new("L", (R, R), 0)
        self.draw = ImageDraw.Draw(self.image)

    def poly(self, points, v=255):
        self.draw.polygon([(x * R, y * R) for x, y in points], fill=int(v))
        return self

    def rect(self, x0, y0, x1, y1, v=255):
        self.draw.rectangle((x0 * R, y0 * R, x1 * R, y1 * R), fill=int(v))
        return self

    def circle(self, x, y, r, v=255, ry=None):
        ry = r if ry is None else ry
        self.draw.ellipse(((x - r) * R, (y - ry) * R, (x + r) * R, (y + ry) * R), fill=int(v))
        return self

    def line(self, points, width, v=255):
        self.draw.line([(x * R, y * R) for x, y in points], fill=int(v), width=max(1, round(width * R)), joint="curve")
        return self

    def a(self, soft=0.9):
        image = self.image.filter(ImageFilter.GaussianBlur(soft)) if soft else self.image
        return np.asarray(image, np.float32) / 255


def bezier(p0, p1, p2, p3, n=120):
    t = np.linspace(0, 1, n)[:, None]
    p0, p1, p2, p3 = (np.array(p, np.float64) for p in (p0, p1, p2, p3))
    return (1 - t) ** 3 * p0 + 3 * (1 - t) ** 2 * t * p1 + 3 * (1 - t) * t ** 2 * p2 + t ** 3 * p3


def ridge(seed, base, rough, detail=6):
    """A skyline of land: how far down the picture it stands at each x."""
    rng = np.random.default_rng(seed)
    x = np.linspace(0, 1, R)
    y = np.zeros(R)
    for k in range(1, detail + 1):
        y += np.sin(x * 2 * np.pi * k * rng.uniform(0.6, 1.6) + rng.uniform(0, 6.3)) / k ** 1.25
    return (base + y / 2.2 * rough).astype(np.float32)


def under(profile, soft=2.0):
    return np.clip((Y - profile[None, :]) * R / soft, 0, 1)


def pine(mask, x, y, h, v=255):
    mask.rect(x - h * 0.03, y - h * 0.15, x + h * 0.03, y, v)
    for base, top, wide in ((0.08, 0.52, 1.0), (0.28, 0.70, 0.78), (0.48, 0.86, 0.56), (0.66, 1.0, 0.36)):
        mask.poly([(x - h * 0.19 * wide, y - h * base), (x, y - h * top), (x + h * 0.19 * wide, y - h * base)], v)


def pines(seed, profile, h, thick=1.0, vary=0.4):
    """Pines standing along a ridge."""
    rng = np.random.default_rng(seed)
    mask, x = Mask(), -0.03
    while x < 1.03:
        tall = h * rng.uniform(1 - vary, 1 + vary)
        pine(mask, x, float(profile[int(np.clip(x, 0, 1) * (R - 1))]) + tall * 0.12, tall)
        x += h * rng.uniform(0.2, 0.46) / thick
    return mask.a()


def stars(img, seed, count, bottom=1.0, k=1.0):
    rng = np.random.default_rng(seed)
    mask = Mask()
    for _ in range(count):
        r = rng.choice([0.0006, 0.0009, 0.0013, 0.002], p=[0.5, 0.3, 0.15, 0.05])
        mask.circle(rng.random(), rng.random() * bottom, r, rng.uniform(80, 255))
    a = mask.a(0.8)
    fade = np.clip((bottom - Y) / (bottom * 0.3), 0, 1)
    return add(img, np.ones(3) * k, (a * 1.5 + blur(a, 0.003) * 2.5) * fade)


def sparkle(img, x, y, size, colour="#ffffff", k=1.0):
    """A star with four points."""
    dx, dy = np.abs(X - x) / size, np.abs(Y - y) / size
    rays = np.exp(-dx * 14) * np.exp(-dy ** 2 * 3) + np.exp(-dy * 14) * np.exp(-dx ** 2 * 3)
    return add(img, c(colour) * k, np.clip(rays + np.exp(-(dx ** 2 + dy ** 2) * 60), 0, 1.5))


def glints(seed, cx, top, near, far, count, bottom=1.0, long=(0.008, 0.04)):
    """Short lines of light on water, under a light at cx: wider apart and longer nearer us."""
    rng = np.random.default_rng(seed)
    mask = Mask()
    for _ in range(count):
        f = rng.random() ** 1.4
        y = top + 0.004 + f * (bottom - top)
        x = cx + rng.normal(0, near + (far - near) * f)
        half = rng.uniform(*long) * (0.35 + f)
        mask.line([(x - half, y), (x + half, y)], 0.0012 + 0.003 * f, rng.uniform(90, 255) * (1 - 0.45 * f))
    return mask.a(1.1)


def mirror(img, axis, seed=0, ripple=0.003):
    """The picture above `axis` as water under it shows it."""
    rows = np.clip((2 * axis * R - np.arange(R)).astype(int), 0, R - 1)
    depth = np.clip(np.arange(R) / R - axis, 0, 1)
    phase = np.random.default_rng(seed).uniform(0, 6.3, 2)
    shift = (np.sin(depth * R / 5.5 + phase[0]) + 0.6 * np.sin(depth * R / 2.1 + phase[1])) * ripple * R * (0.25 + depth * 5)
    cols = np.clip(np.arange(R)[None, :] + shift[:, None], 0, R - 1).astype(int)
    return img[rows[:, None], cols]


def finish(img, name):
    """Grain, a darker rim and the round cut. Returns the picture, 1024 px."""
    img = img * (1 - 0.34 * smooth(0.30, 0.50, dist(0.5, 0.5)) ** 1.5)[..., None]
    img = img + np.random.default_rng(len(name)).normal(0, 0.006, (R, R, 1)).astype(np.float32)
    out = Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)).resize((SIZE, SIZE), Image.LANCZOS)
    cut = Image.new("L", (R, R), 0)
    ImageDraw.Draw(cut).ellipse((0, 0, R - 1, R - 1), fill=255)
    out.putalpha(cut.resize((SIZE, SIZE), Image.LANCZOS))
    return out


# MARK: - The pictures

def lantern_sea():
    h = 0.50
    img = ramp(Y / h, [(0, "#050826"), (0.55, "#0f1d55"), (1, "#1f5a86")])
    band = np.exp(-(((X - 0.45) * 0.55 + (Y - 0.18)) / 0.10) ** 2) * noise(3, 4, 5)
    img = add(img, c("#7f8ee0") * 0.30, band)
    img = stars(img, 1, 520, h)
    depth = np.clip((Y - h) / (1 - h), 0, 1)
    sea = ramp(depth, [(0, "#1e7f93"), (0.18, "#0f5373"), (1, "#031631")])
    sea = sea * (0.70 + 0.60 * noise(4, 5, 4, (0.25, 6)))[..., None]
    img = put(img, sea, (Y > h).astype(np.float32))
    img = add(img, c("#58d2d8") * 0.16, np.exp(-((Y - h) / 0.022) ** 2))
    rng = np.random.default_rng(7)
    for _ in range(10):  # lanterns far off
        x, y = rng.uniform(0.10, 0.90), h + rng.uniform(0.012, 0.085)
        s = 0.0035 + (y - h) * 0.06
        img = glow(img, x, y, s * 4.5, "#ff8f33", 0.45)
        img = glow(img, x, y, s, "#fff0b0", 1.0)
        img = add(img, c("#ff9a3d") * 0.4, np.exp(-((X - x) / (s * 1.3)) ** 2) * np.exp(-np.clip(Y - y, 0, None) / (s * 9)) * (Y > y))
    cx, cy, a, b = 0.5, 0.635, 0.105, 0.125
    bottom = cy + b + 0.010
    streaks = smooth(0.40, 0.72, noise(9, 6, 3, (0.3, 9)))
    img = add(img, c("#ff8a2a") * 0.9, np.exp(-((X - cx) / 0.115) ** 2) * np.exp(-np.clip(Y - bottom, 0, None) / 0.13) * (Y > bottom) * (0.25 + streaks))
    img = glow(img, cx, cy, 0.30, "#ff7f22", 0.42)
    body = np.clip((1 - (np.abs((X - cx) / a) ** 3.2 + np.abs((Y - cy) / b) ** 3.2)) * 40, 0, 1)
    paper = ramp(np.clip(dist(cx, cy + 0.015, a, b), 0, 1.2) / 1.2, [(0, "#fffbe0"), (0.35, "#ffd772"), (0.75, "#ff9d34"), (1, "#d9601f")])
    ribs = np.abs(np.sin((Y - cy) / b * np.pi * 3.5 - ((X - cx) / a) ** 2 * 0.55)) < 0.06
    img = put(img, paper * (1 - 0.20 * ribs)[..., None], body)
    trim = Mask()
    trim.rect(cx - 0.050, cy - b - 0.012, cx + 0.050, cy - b + 0.012).rect(cx - 0.066, cy + b - 0.008, cx + 0.066, cy + b + 0.014)
    trim.line([tuple(p) for p in bezier((cx - 0.03, cy - b - 0.01), (cx - 0.03, cy - b - 0.075), (cx + 0.03, cy - b - 0.075), (cx + 0.03, cy - b - 0.01), 30)], 0.006)
    img = put(img, c("#2b140c"), trim.a())
    return bloom(img, 0.75, 0.025, 0.8)


def radio_telescope():
    h = 0.76
    img = ramp(Y / h, [(0, "#080b2a"), (0.45, "#1b2262"), (0.75, "#56407e"), (0.93, "#d07a52"), (1, "#f6b26a")])
    img = stars(img, 2, 600, h * 0.85)
    clouds = smooth(0.50, 0.75, noise(21, 3, 5, (0.3, 3))) * np.exp(-((Y - 0.60) / 0.06) ** 2)
    img = put(img, c("#2a1f4a"), clouds * 0.75)
    d, r = dist(0.5, 1.12), 0.76
    reach = np.exp(-((X - 0.5) / 0.34) ** 2) * (Y < h)
    img = add(img, c("#ffb469") * 0.45, np.exp(-((d - r) / 0.035) ** 2) * reach)
    img = add(img, c("#fff1cf") * 1.4, np.exp(-((d - r) / 0.0035) ** 2) * reach)
    img = put(img, c("#2b2145"), under(ridge(5, h - 0.012, 0.022, 4)))
    ground = ramp((Y - h) / (1 - h), [(0, "#1b1529"), (1, "#06050b")])
    img = put(img, ground, under(ridge(6, h + 0.012, 0.012, 3)))
    img = add(img, c("#f6a35e") * 0.10, np.exp(-((Y - h - 0.02) / 0.03) ** 2))

    # The dish, turned up and to the left, towards the arc.
    cx, cy, s, turn = 0.66, 0.50, 0.185, math.radians(32)

    def at(u, v):
        return (cx + s * (u * math.cos(turn) + v * math.sin(turn)), cy + s * (-u * math.sin(turn) + v * math.cos(turn)))

    us = np.linspace(-1, 1, 60)
    back = [at(u, 0.42 * (1 - u * u)) for u in us] + [at(u, -0.14 * math.sqrt(1 - u * u)) for u in us[::-1]]
    bowl = [at(u, 0.14 * math.sqrt(1 - u * u)) for u in us] + [at(u, -0.14 * math.sqrt(1 - u * u)) for u in us[::-1]]
    focus, pivot = at(0, -0.66), at(0, 0.36)
    frame = Mask().poly(back)
    frame.poly([(pivot[0] - 0.014, pivot[1] - 0.01), (pivot[0] + 0.014, pivot[1] - 0.01), (pivot[0] + 0.055, h + 0.03), (pivot[0] - 0.055, h + 0.03)])
    for a, b in ((at(-0.92, 0), focus), (at(0.92, 0), focus), (at(0, 0.12), focus)):
        frame.line([a, b], 0.0035)
    frame.circle(focus[0], focus[1], 0.011)
    img = put(img, c("#0d0a17"), frame.a())
    inside = Mask().poly(bowl).a()
    img = put(img, ramp(np.clip((X - cx) / s * 0.5 + 0.5, 0, 1), [(0, "#7a5368"), (1, "#2b2240")]), inside)
    brace = Mask()
    for k in range(5):  # the tower's cross-braces, a shade lighter
        y0, y1 = pivot[1] + 0.02 + k * 0.035, pivot[1] + 0.055 + k * 0.035
        w0, w1 = 0.014 + (y0 - pivot[1]) * 0.26, 0.014 + (y1 - pivot[1]) * 0.26
        brace.line([(pivot[0] - w0, y0), (pivot[0] + w1, y1)], 0.002).line([(pivot[0] + w0, y0), (pivot[0] - w1, y1)], 0.002)
    img = put(img, c("#3a2c4f"), brace.a() * (Y < h + 0.02))
    img = glow(img, focus[0], focus[1], 0.012, "#ff5a3a", 0.9)
    # A small observatory far off, lit from inside.
    dome = Mask().rect(0.215, h - 0.022, 0.275, h + 0.004).circle(0.245, h - 0.022, 0.024)
    img = put(img, c("#15101f"), dome.a())
    for x in (0.228, 0.245, 0.262):
        img = glow(img, x, h - 0.008, 0.005, "#ffd08a", 1.0)
    img = glow(img, 0.245, h - 0.004, 0.05, "#ffb060", 0.25, 1.6, 0.5)
    return bloom(img, 0.8, 0.02, 0.7)


def misty_pines():
    img = ramp(Y, [(0, "#5f97b8"), (0.22, "#c9b0a4"), (0.40, "#f2bd8c"), (0.55, "#f9dcae"), (1, "#f9dcae")])
    img = glow(img, 0.63, 0.33, 0.15, "#ffe9b0", 0.30)
    img = glow(img, 0.63, 0.33, 0.07, "#fff6d8", 0.45)
    img = put(img, c("#fffdf2"), disc(0.63, 0.33, 0.047))
    for i, colour in enumerate(["#a9c2bd", "#7ea69f", "#4f827c", "#2a5a57", "#123536", "#061a1c"]):
        base = 0.46 + i * 0.097
        line = ridge(30 + i, base, 0.10 - i * 0.008, 5)
        trees = pines(40 + i, line, 0.034 + i * 0.030, thick=1.15)
        img = put(img, c(colour), np.maximum(under(line), trees))
        if i < 5:
            mist = np.exp(-((Y - (base + 0.078)) / 0.034) ** 2) * (0.30 + 0.70 * noise(50 + i, 3, 4, (1, 2.5)))
            img = put(img, c("#f6e3c4"), mist * 0.58)
    return bloom(img, 0.97, 0.02, 0.5)


def peak(seed, ax, ay, half, base, rough=0.03):
    x = np.linspace(0, 1, R)
    lift = np.clip(1 - np.abs(x - ax) / half, 0, 1)
    return (base - (base - ay) * lift ** 1.25 + (ridge(seed, 0, rough, 9) - 0.0) * np.minimum(lift * 3, 1) * (1 - lift ** 3)).astype(np.float32)


def mountain_lake():
    h = 0.62
    img = ramp(Y / h, [(0, "#243a78"), (0.42, "#7d6db2"), (0.72, "#f09a80"), (1, "#ffdba6")])
    img = glow(img, 0.28, 0.60, 0.24, "#ffe2a8", 0.5)
    clouds = smooth(0.52, 0.78, noise(61, 3, 5, (0.35, 3))) * np.exp(-((Y - 0.22) / 0.13) ** 2)
    img = put(img, ramp(Y / h, [(0, "#c98bb8"), (0.6, "#ffb89a"), (1, "#ffd9a8")]), clouds * 0.8)
    far = np.minimum(peak(11, 0.14, 0.40, 0.30, h), peak(12, 0.90, 0.38, 0.30, h))
    img = put(img, ramp(Y / h, [(0.5, "#8d7bb3"), (1, "#c79aa8")]), under(far))
    tri = lambda t: np.abs(t % 1 - 0.5) * 2 - 0.5  # a zigzag, -0.5 to 0.5
    for seed, ax, ay, half, rough in ((2, 0.33, 0.31, 0.26, 0.04), (1, 0.56, 0.17, 0.42, 0.045)):  # the nearer peak last
        line = peak(seed, ax, ay, half, h, rough)
        # Each peak has a lit face and a shaded one, parted by a ridge that zigzags down from its top.
        shade = smooth(-0.004, 0.004, X - (ax + 0.20 * (Y - ay) + 0.030 * tri(Y * 11 + seed * 0.3) + 0.012 * tri(Y * 29)))
        rock = lerp(c("#c98592"), c("#3d3769"), shade[..., None])
        rock = lerp(rock, c("#9a86b0"), smooth(0.40, 0.62, Y)[..., None] * 0.55)
        snowline = ay + 0.19 + 0.035 * tri(X * 23 + seed * 0.4) + 0.020 * tri(X * 53) + 0.03 * shade
        snow = lerp(c("#fff4e8"), c("#a7a7dd"), shade[..., None])
        rock = lerp(rock, snow, smooth(0.004, -0.004, Y - snowline)[..., None])
        img = put(img, rock, under(line))
    trees = ridge(70, h - 0.030, 0.018, 6)
    img = put(img, c("#17263f"), np.maximum(under(trees), pines(71, trees, 0.036, thick=1.3)))
    water = mirror(img, h, 3, 0.0028) * 0.80 + c("#101c40") * 0.10
    water = water * (0.86 + 0.28 * noise(65, 5, 3, (0.2, 9)))[..., None]
    img = put(img, water, (Y > h).astype(np.float32))
    img = add(img, c("#ffe9c4") * 0.5, glints(66, 0.28, h, 0.03, 0.10, 90, 0.95))
    img = put(img, c("#0d1830"), np.exp(-((Y - h) / 0.004) ** 2) * 0.8)
    return bloom(img, 0.85, 0.025, 0.5)


def northern_lights():
    img = ramp(Y, [(0, "#030618"), (0.55, "#081a38"), (1, "#103454")])
    img = stars(img, 3, 700, 0.82)
    curtains = [(0.50, 0.070, 0.10, "#3dffa6", "#7b52ff", 0.80, 81),
                (0.37, 0.050, 0.55, "#35f0c0", "#5a60ff", 0.45, 82),
                (0.60, 0.040, 0.82, "#7dff8a", "#39c9ff", 0.38, 83)]
    light = np.zeros((R, R, 3), np.float32)
    for y0, amp, phase, low, high, k, seed in curtains:
        curve = y0 + amp * np.sin(2 * np.pi * (X * 1.1 + phase)) + 0.5 * amp * np.sin(2 * np.pi * (X * 2.3 + phase * 2))
        up = np.clip(curve - Y, 0, None)
        rays = noise(seed, 16, 3, (1, 0.06))
        strength = np.where(Y < curve, np.exp(-up / 0.17), np.exp(-((Y - curve) / 0.012) ** 2)) * (0.22 + 0.78 * rays)
        light += lerp(c(low), c(high), np.clip(up / 0.24, 0, 1)[..., None]) * (strength * k)[..., None]
    img = img + light
    hills = ridge(85, 0.80, 0.05, 4)
    snow = ramp((Y - 0.74) / 0.26, [(0, "#2f7a78"), (0.4, "#184a5e"), (1, "#081a2e")])
    img = put(img, snow * (0.9 + 0.2 * noise(87, 4, 3, (0.4, 3)))[..., None], under(hills))
    img = put(img, c("#030a12"), pines(86, hills, 0.13, thick=0.55, vary=0.5))
    return bloom(img, 0.6, 0.03, 0.6)


def volcano():
    img = ramp(Y, [(0, "#0a0616"), (0.45, "#2a0f30"), (0.80, "#7a1f2c"), (1, "#b83a24")])
    img = stars(img, 4, 380, 0.5)
    top = 0.37
    rise = np.clip(top - Y, 0, None)
    column = np.exp(-((X - 0.5 - rise * 0.45) / (0.07 + rise * 0.55)) ** 2) * (Y < top + 0.02)
    smoke = smooth(0.30, 0.62, noise(91, 5, 5) * 0.55 + column * 0.75) * np.clip(column * 1.6, 0, 1)
    img = put(img, ramp(Y / top, [(0, "#2a1a30"), (0.55, "#6a2a34"), (1, "#ff8a30")]), smoke * 0.92)
    img = glow(img, 0.5, top, 0.17, "#ff6a1a", 0.85)
    x = np.linspace(0, 1, R)
    line = (np.maximum(0.86 - 0.52 * np.clip(1 - np.abs(x - 0.5) / 0.52, 0, 1) ** 1.7, top) + ridge(92, 0, 0.010, 9)).astype(np.float32)
    cone = under(line)
    rock = ramp(Y, [(0.35, "#3b151a"), (0.6, "#1d0e15"), (1, "#0b0710")]) * (0.75 + 0.5 * noise(93, 10, 4))[..., None]
    img = put(img, rock, cone)
    lava = Mask()
    for path in (bezier((0.485, top), (0.44, 0.50), (0.38, 0.58), (0.30, 0.80)),
                 bezier((0.505, top), (0.54, 0.47), (0.50, 0.60), (0.57, 0.86)),
                 bezier((0.52, top), (0.60, 0.48), (0.68, 0.56), (0.74, 0.72)),
                 bezier((0.44, 0.50), (0.46, 0.58), (0.42, 0.66), (0.44, 0.78))):
        for k in range(len(path) - 1):
            lava.line([tuple(path[k]), tuple(path[k + 1])], 0.011 * (1 - 0.55 * k / len(path)))
    flow = lava.a(1.5) * cone
    img = add(img, c("#ff3310") * 1.0, blur(flow, 0.012) * 2.0 * cone)
    img = put(img, ramp(Y, [(top, "#fff3a8"), (0.6, "#ffb93a"), (0.86, "#ff6a1e")]), flow)
    img = put(img, c("#fff3b0"), Mask().circle(0.5, top + 0.004, 0.048, ry=0.008).a(2))
    rng = np.random.default_rng(94)
    for _ in range(46):  # sparks thrown up
        ang, far = rng.normal(0, 0.45), rng.uniform(0.03, 0.22)
        img = glow(img, 0.5 + math.sin(ang) * far, top - math.cos(ang) * far, rng.uniform(0.0015, 0.004), "#ffc45a", 1.1)
    front = ridge(95, 0.87, 0.035, 5)
    img = put(img, c("#07050b"), np.maximum(under(front), pines(96, front, 0.075, thick=0.8)))
    return bloom(img, 0.7, 0.025, 0.9)


def city_lights():
    w = 0.74
    img = ramp(Y / w, [(0, "#060922"), (0.5, "#1a1d5c"), (0.82, "#6b2f80"), (1, "#f0688a")])
    img = stars(img, 5, 380, 0.5)
    img = glow(img, 0.27, 0.22, 0.13, "#cfd8ff", 0.32)
    img = put(img, c("#f6f2e4") * (0.90 + 0.14 * noise(101, 12, 3))[..., None], disc(0.27, 0.22, 0.056))
    rng = np.random.default_rng(102)
    layers = [("#3b2b6b", 0.36, 0.030, 0.060, 0.006, 0.20), ("#1f1845", 0.27, 0.035, 0.080, 0.0075, 0.30), ("#0c0a1e", 0.17, 0.040, 0.090, 0.009, 0.36)]
    for colour, tall, narrow, wide, pane, lit in layers:
        towers, warm, cool = Mask(), Mask(), Mask()
        x = -0.02
        while x < 1.02:
            bw = rng.uniform(narrow, wide)
            bh = tall * rng.uniform(0.35, 1.0) * (0.50 + 0.50 * math.exp(-((x + bw / 2 - 0.5) / 0.27) ** 2))
            towers.rect(x, w - bh, x + bw, w + 0.002)
            if rng.random() < 0.3:
                towers.rect(x + bw * 0.42, w - bh - rng.uniform(0.01, 0.06), x + bw * 0.58, w - bh)
            for wy in np.arange(w - bh + pane * 1.4, w - pane, pane * 2.0):
                for wx in np.arange(x + pane * 0.7, x + bw - pane * 1.3, pane * 1.55):
                    if rng.random() < lit:
                        (cool if rng.random() < 0.18 else warm).rect(wx, wy, wx + pane * 0.85, wy + pane * 1.1, rng.uniform(120, 255))
            x += bw + rng.uniform(0, 0.008)
        img = put(img, c(colour), towers.a(0.6))
        img = put(img, c("#ffd98a"), warm.a(0.6))
        img = put(img, c("#9fe9ff"), cool.a(0.6))
    img = bloom(img, 0.72, 0.012, 0.9)
    water = mirror(img, w, 5, 0.0015) * 0.62 + c("#0a0c2a") * 0.12
    water = water * (0.80 + 0.40 * noise(103, 5, 3, (0.2, 9)))[..., None]
    img = put(img, water, (Y > w).astype(np.float32))
    return put(img, c("#05040e"), np.exp(-((Y - w) / 0.003) ** 2))


def crescent_moon():
    img = ramp(Y, [(0, "#060620"), (0.6, "#1a1752"), (1, "#3b2b72")])
    img = add(img, c("#5a54c0") * 0.22, noise(111, 3, 5) * np.exp(-(dist(0.5, 0.42) / 0.45) ** 2))
    img = stars(img, 6, 520, 0.9)
    for x, y, s in ((0.22, 0.26, 0.05), (0.80, 0.20, 0.04), (0.74, 0.56, 0.032), (0.30, 0.62, 0.028), (0.60, 0.13, 0.024)):
        img = sparkle(img, x, y, s, "#fff6dc", 0.9)
    cx, cy, r = 0.50, 0.42, 0.215
    img = glow(img, cx - 0.05, cy + 0.02, 0.30, "#ffe9b0", 0.22)
    whole = disc(cx, cy, r)
    bite = np.clip((0.205 - dist(cx + 0.085, cy - 0.045)) * R / 3, 0, 1)
    face = ramp(dist(cx - 0.10, cy + 0.06) / 0.30, [(0, "#fffbe8"), (0.6, "#ffe9b5"), (1, "#f4c77e")])
    face = face * (0.93 + 0.10 * noise(112, 14, 3))[..., None]
    img = put(img, face, whole * (1 - bite))
    img = bloom(img, 0.8, 0.03, 0.6)
    for seed, level, light, dark, alpha in ((113, 0.78, "#9d8fe0", "#3a2f7a", 0.85), (114, 0.90, "#6f62c2", "#1c1647", 1.0)):
        puff = noise(seed, 3, 5, (0.8, 1.6))
        cloud = smooth(0.48, 0.62, puff * 0.55 + (Y - level) * 2.6 + 0.5)
        tone = ramp(np.clip((level + 0.06 - Y) * 5 + (puff - 0.5) * 0.9, 0, 1), [(0, dark), (1, light)])
        img = put(img, tone, cloud * alpha)
    return img


def lighthouse():
    h = 0.68
    img = ramp(Y / h, [(0, "#061224"), (0.55, "#0f3550"), (0.9, "#2f7a86"), (1, "#7fb7a8")])
    img = stars(img, 7, 480, h * 0.8)
    clouds = smooth(0.52, 0.80, noise(121, 3, 5, (0.4, 2.5))) * np.exp(-((Y - 0.50) / 0.10) ** 2)
    img = put(img, c("#0c2238"), clouds * 0.7)
    depth = np.clip((Y - h) / (1 - h), 0, 1)
    sea = ramp(depth, [(0, "#2a7078"), (0.2, "#12465a"), (1, "#04121f")]) * (0.74 + 0.52 * noise(122, 5, 4, (0.25, 7)))[..., None]
    img = put(img, sea, (Y > h).astype(np.float32))
    lx, ly = 0.585, 0.335  # the lamp
    for direction, tilt in ((-1, -0.10), (1, 0.06)):  # its two beams
        along = (X - lx) * direction
        off = (Y - ly) - tilt * along
        beam = np.exp(-(off / (0.008 + along * 0.11)) ** 2) * np.clip(along * 40, 0, 1) * np.exp(-along / 0.42)
        img = add(img, c("#fff2b4") * 0.60, beam)
    rocks = np.minimum(ridge(123, 0.70, 0.025, 7) + np.clip(0.42 - np.linspace(0, 1, R), 0, 1) * 0.9, 1.2).astype(np.float32)
    land = under(rocks)
    img = put(img, ramp(Y, [(0.66, "#182a34"), (1, "#060b12")]) * (0.8 + 0.4 * noise(124, 12, 3))[..., None], land)
    base, top = 0.705, 0.37
    f = np.clip((Y - top) / (base - top), 0, 1)
    half = 0.028 + 0.022 * f
    tower = np.clip((half - np.abs(X - lx)) * R / 2, 0, 1) * (Y > top) * (Y < base)
    stripes = (np.floor(f * 5) % 2 == 0)
    paint = np.where(stripes[..., None], c("#f1e7d4"), c("#c4443c"))
    round_ = 0.45 + 0.75 * np.clip(0.5 - (X - lx) / half * 0.5, 0, 1) ** 1.2
    img = put(img, paint * round_[..., None], tower)
    trim = Mask().rect(lx - 0.040, top - 0.008, lx + 0.040, top + 0.006).rect(lx - 0.026, top - 0.058, lx + 0.026, top - 0.050)
    trim.poly([(lx - 0.032, top - 0.056), (lx, top - 0.098), (lx + 0.032, top - 0.056)])
    for x in (lx - 0.024, lx, lx + 0.024):
        trim.line([(x, top - 0.052), (x, top - 0.006)], 0.003)
    trim.rect(lx - 0.012, base - 0.045, lx + 0.012, base)
    for wy in (0.47, 0.57):
        trim.rect(lx - 0.007, wy, lx + 0.007, wy + 0.022)
    lamp = Mask().rect(lx - 0.024, top - 0.050, lx + 0.024, top - 0.008).a()
    img = put(img, c("#fff6c8"), lamp)
    img = put(img, c("#12181f"), trim.a())
    img = glow(img, lx, ly, 0.06, "#fff0a8", 0.9)
    img = add(img, c("#fff2b4") * 0.55, glints(126, 0.30, h, 0.05, 0.16, 110, 0.97) * (1 - land))
    return bloom(img, 0.75, 0.02, 0.8)


def golden_sunburst():
    ox, oy = 0.5, 0.66
    d, ang = dist(ox, oy), np.arctan2(X - ox, oy - Y)  # the angle from straight up
    img = ramp(dist(0.5, 0.56) / 0.6, [(0, "#6a1322"), (0.5, "#33080f"), (1, "#0e0205")])
    folds = 0.86 + 0.14 * np.sin(X * np.pi * 15 + 2.2 * noise(131, 2, 3)) ** 2
    img = img * folds[..., None]
    shapes = Mask()
    count = 17
    for i in range(count):
        a = math.radians(-88 + 176 * i / (count - 1))
        near, far, half = 0.155, (0.44 if i % 2 == 0 else 0.34), math.radians(2.6 if i % 2 == 0 else 1.7)
        shapes.poly([(ox + math.sin(a - half * 0.35) * near, oy - math.cos(a - half * 0.35) * near),
                     (ox + math.sin(a - half) * far, oy - math.cos(a - half) * far),
                     (ox + math.sin(a) * (far + 0.018), oy - math.cos(a) * (far + 0.018)),
                     (ox + math.sin(a + half) * far, oy - math.cos(a + half) * far),
                     (ox + math.sin(a + half * 0.35) * near, oy - math.cos(a + half * 0.35) * near)])
    gold = shapes.a()
    above = (Y < oy + 0.002)
    gold = np.maximum(gold, disc(ox, oy, 0.105) * above)                                   # the sun itself
    gold = np.maximum(gold, np.clip(1 - np.abs(d - 0.135) * R / 12, 0, 1) * above)         # a band round it
    steps = Mask()
    for k, (wide, y0) in enumerate(((0.50, 0.000), (0.40, 0.026), (0.30, 0.052), (0.20, 0.078))):  # the stepped foot
        steps.rect(ox - wide / 2, oy + y0 + 0.006, ox + wide / 2, oy + y0 + 0.024)
    gold = np.maximum(gold, steps.a())
    gold = np.maximum(gold, np.clip(1 - np.abs(dist(0.5, 0.5) - 0.455) * R / 6, 0, 1))      # a ring round it all
    sheen = 0.5 + 0.5 * np.sin(ang * 5.0 + d * 13 + 4 * (Y - 0.5))
    metal = ramp(sheen, [(0, "#74430f"), (0.35, "#c8912f"), (0.62, "#ffe9a6"), (0.8, "#d9a23c"), (1, "#8a5413")])
    metal = metal * (0.92 + 0.16 * noise(132, 40, 2))[..., None]
    img = add(img, c("#ff9a30") * 0.35, blur(gold, 0.02))
    img = put(img, c("#1a0508"), np.clip(blur(gold, 0.004) * 1.6, 0, 1) * 0.7)  # a shadow under the metal
    img = put(img, metal, gold)
    for x, y, s in ((ox, oy - 0.455, 0.05), (ox - 0.27, oy - 0.35, 0.03), (ox + 0.30, oy - 0.20, 0.028), (ox - 0.02, oy - 0.10, 0.035)):
        img = sparkle(img, x, y, s, "#fff6d0", 0.8)
    return bloom(img, 0.8, 0.02, 0.6)


def film_reel():
    img = ramp(dist(0.40, 0.34) / 0.85, [(0, "#1c5a7c"), (0.5, "#0d2c4a"), (1, "#050d1c")])
    img = img * (0.92 + 0.16 * noise(141, 3, 4))[..., None]
    cx, cy, r = 0.50, 0.44, 0.305
    # The strip of film that has run off the reel.
    spine = np.concatenate([bezier((cx + r * 0.80, cy + r * 0.55), (0.90, 0.78), (0.70, 0.96), (0.46, 0.86), 80),
                            bezier((0.46, 0.86), (0.34, 0.81), (0.22, 0.86), (0.10, 0.80), 50)[1:]])
    step = np.gradient(spine, axis=0)
    normal = np.stack([-step[:, 1], step[:, 0]], 1) / np.linalg.norm(step, axis=1)[:, None]
    half = 0.046
    strip, holes, frames = Mask(), Mask(), Mask()
    for k in range(len(spine) - 1):
        a, b, na, nb = spine[k], spine[k + 1], normal[k], normal[k + 1]
        strip.poly([tuple(a + na * half), tuple(b + nb * half), tuple(b - nb * half), tuple(a - na * half)])
    travelled = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(spine, axis=0), axis=1))])

    def along(s, side):
        k = min(int(np.searchsorted(travelled, s)), len(spine) - 1)
        return spine[k] + normal[k] * side, step[k] / np.linalg.norm(step[k]), normal[k]

    for s in np.arange(0.012, travelled[-1] - 0.012, 0.021):
        for side in (-0.037, 0.037):
            p, t, n = along(s, side)
            holes.poly([tuple(p + t * 0.006 + n * 0.0045), tuple(p - t * 0.006 + n * 0.0045), tuple(p - t * 0.006 - n * 0.0045), tuple(p + t * 0.006 - n * 0.0045)])
    for s in np.arange(0.04, travelled[-1] - 0.04, 0.075):
        p, t, n = along(s, 0)
        frames.poly([tuple(p + t * 0.031 + n * 0.027), tuple(p - t * 0.031 + n * 0.027), tuple(p - t * 0.031 - n * 0.027), tuple(p + t * 0.031 - n * 0.027)])
    band = strip.a()
    img = put(img, c("#03070f"), np.clip(blur(band, 0.012) * 1.3, 0, 1) * 0.6)
    img = put(img, c("#17120f"), band)
    img = put(img, ramp(noise(142, 9, 3), [(0, "#7a3b16"), (0.5, "#d98a35"), (1, "#ffd27a")]), frames.a() * 0.9)
    img = put(img, ramp(dist(0.40, 0.34) / 0.85, [(0, "#1c5a7c"), (0.5, "#0d2c4a"), (1, "#050d1c")]), holes.a(0.6))
    # The reel.
    d, ang = dist(cx, cy), np.arctan2(Y - cy, X - cx)
    img = put(img, c("#02060d"), np.clip(blur(disc(cx + 0.012, cy + 0.02, r), 0.015) * 1.2, 0, 1) * 0.65)
    wound = ramp(d / r, [(0, "#0c0907"), (0.75, "#2a1c12"), (0.86, "#3b2616")]) * (0.80 + 0.20 * np.sin(d * R * 0.42))[..., None]
    img = put(img, wound, disc(cx, cy, r * 0.90))
    sheen = 0.5 + 0.5 * np.cos(2 * (ang - 0.9))
    steel = ramp(np.clip(sheen * 0.85 + 0.15 * noise(143, 3, 3), 0, 1), [(0, "#39424f"), (0.4, "#8f9cab"), (0.75, "#e6edf5"), (1, "#ffe2b0")])
    steel = steel * (0.96 + 0.04 * np.sin(d * R * 0.9))[..., None]
    plate = disc(cx, cy, r)
    for k in range(5):  # the five windows in the plate
        a = math.radians(-90 + 72 * k)
        plate = plate * (1 - disc(cx + math.cos(a) * r * 0.54, cy + math.sin(a) * r * 0.54, r * 0.255))
    plate = plate * (1 - disc(cx, cy, r * 0.055))
    img = put(img, c("#05090f"), np.clip(blur(plate, 0.004) * 1.5, 0, 1) * 0.5 * disc(cx, cy, r))
    img = put(img, steel, plate)
    edge = np.clip(1 - np.abs(d - r * 0.985) * R / 9, 0, 1) + np.clip(1 - np.abs(d - r * 0.17) * R / 6, 0, 1)
    img = put(img, c("#f7fbff"), np.clip(edge, 0, 1) * (0.25 + 0.6 * sheen))
    img = sparkle(img, cx - r * 0.60, cy - r * 0.66, 0.06, "#ffffff", 0.9)
    return bloom(img, 0.8, 0.02, 0.5)


def balloon(img, cx, cy, r, colours, haze=0.0, tint="#cfe0f2"):
    y1, mouth = cy + 0.45 * r, cy + 1.25 * r
    circle = np.sqrt(np.clip(r * r - (Y - cy) ** 2, 0, None))
    half = np.where(Y < y1, circle, lerp(0.893 * r, 0.17 * r, np.clip((Y - y1) / (mouth - y1), 0, 1)))
    shape = np.clip((half - np.abs(X - cx)) * R / 2, 0, 1) * (Y > cy - r) * (Y < mouth)
    u = np.clip((X - cx) / np.maximum(half, 1e-4), -1, 1)
    v = np.clip((Y - cy) / r, -1, 0.85)
    gore = np.floor((np.arcsin(u) / np.pi + 0.5) * 8).astype(int)
    gore = np.where(np.abs(v + 0.05) < 0.10, gore + 2, gore) % len(colours)  # a band round the middle
    cloth = np.array([c(h) for h in colours])[gore]
    lit = np.clip(-0.45 * u * np.sqrt(1 - v * v) - 0.50 * v + 0.74 * np.sqrt(1 - u * u) * np.sqrt(1 - v * v), 0, 1)
    cloth = cloth * (0.42 + 0.78 * lit)[..., None]
    cloth = lerp(cloth, c(tint), haze)
    img = put(img, cloth, shape)
    below = Mask()
    top, deck = mouth, mouth + 0.36 * r
    for side in (-1, 1):
        below.line([(cx + side * 0.15 * r, top), (cx + side * 0.10 * r, deck)], 0.012 * r).line([(cx + side * 0.05 * r, top), (cx + side * 0.04 * r, deck)], 0.010 * r)
    img = put(img, lerp(c("#3a2a22"), c(tint), haze), below.a())
    basket = Mask().rect(cx - 0.115 * r, deck, cx + 0.115 * r, deck + 0.17 * r).a()
    weave = 0.8 + 0.2 * np.sin(Y * R * 0.5) * np.sin(X * R * 0.5)
    img = put(img, lerp(c("#8a5326") * weave[..., None], c(tint), haze), basket)
    if not haze:
        img = glow(img, cx, mouth + 0.02 * r, 0.05 * r, "#ffc35a", 0.9)
    return img


def hot_air_balloon():
    img = ramp(Y, [(0, "#3b6cc2"), (0.45, "#9cc3ec"), (0.72, "#ffdcbc"), (0.88, "#ffc596")])
    img = glow(img, 0.16, 0.80, 0.32, "#fff0c0", 0.42)
    for seed, level, alpha in ((151, 0.62, 0.85), (152, 0.30, 0.55)):
        puff = noise(seed, 3, 5, (0.7, 1.8))
        cloud = smooth(0.56, 0.74, puff) * np.exp(-((Y - level) / 0.13) ** 2)
        tone = ramp(np.clip(puff * 1.3 - (Y - level) * 2.2, 0, 1), [(0, "#e6a9a4"), (0.6, "#ffe6d6"), (1, "#ffffff")])
        img = put(img, tone, cloud * alpha)
    img = balloon(img, 0.80, 0.34, 0.045, ["#7a5ac0", "#fff0cf", "#e8483f", "#fff0cf"], haze=0.45)
    img = balloon(img, 0.19, 0.50, 0.058, ["#2f9aa8", "#fff0cf", "#ffb53e", "#fff0cf"], haze=0.35)
    for i, colour in enumerate(["#9bbfb4", "#6fa58a", "#3f8259", "#235c3c"]):
        line = ridge(153 + i, 0.80 + i * 0.045, 0.045, 3)
        img = put(img, c(colour), under(line))
        img = put(img, c("#ffeccf"), np.exp(-((Y - line[None, :] - 0.03) / 0.022) ** 2) * 0.35 * (i < 3))
    img = balloon(img, 0.50, 0.385, 0.215, ["#e8483f", "#ffb53e", "#fff0cf", "#2f9aa8"])
    return bloom(img, 0.92, 0.03, 0.4)


def evening_sail():
    h = 0.60
    img = ramp(Y / h, [(0, "#262a72"), (0.38, "#7a4a98"), (0.72, "#ee6f82"), (1, "#ffb878")])
    sx, sy = 0.66, h + 0.012
    img = glow(img, sx, sy, 0.17, "#ffc98a", 0.30)
    img = put(img, c("#fff6d8"), disc(sx, sy, 0.085))
    clouds = smooth(0.55, 0.78, noise(161, 3, 5, (0.3, 3.5))) * np.exp(-((Y - 0.30) / 0.17) ** 2)
    tone = ramp(Y / h, [(0, "#6a4a9a"), (0.5, "#f08a90"), (1, "#ffc890")])
    img = put(img, tone, clouds * 0.85)
    depth = np.clip((Y - h) / (1 - h), 0, 1)
    sea = ramp(depth, [(0, "#f2a07a"), (0.12, "#a8588a"), (0.5, "#4a3478"), (1, "#151238")])
    sea = sea * (0.80 + 0.40 * noise(162, 5, 4, (0.25, 7)))[..., None]
    img = put(img, sea, (Y > h).astype(np.float32))
    img = add(img, c("#ffe2a8") * 0.85, glints(163, sx, h, 0.035, 0.12, 170, 0.98))
    # The boat, dark against the light, its sails lit through.
    bx, wl = 0.40, 0.700
    hull = Mask().poly([(bx - 0.105, wl - 0.030), (bx + 0.115, wl - 0.030), (bx + 0.085, wl + 0.004), (bx - 0.080, wl + 0.004)])
    hull.line([(bx + 0.005, wl - 0.03), (bx + 0.005, wl - 0.365)], 0.005)
    main = [(bx + 0.016, wl - 0.355)] + [tuple(p) for p in bezier((bx + 0.016, wl - 0.355), (bx + 0.085, wl - 0.24), (bx + 0.125, wl - 0.12), (bx + 0.130, wl - 0.048), 30)] + [(bx + 0.016, wl - 0.048)]
    jib = [(bx - 0.004, wl - 0.33)] + [tuple(p) for p in bezier((bx - 0.004, wl - 0.33), (bx - 0.060, wl - 0.20), (bx - 0.090, wl - 0.10), (bx - 0.098, wl - 0.045), 30)] + [(bx - 0.004, wl - 0.045)]
    sails = Mask().poly(main).poly(jib).a()
    cloth = ramp(np.clip((wl - Y) / 0.36, 0, 1), [(0, "#ffd9a8"), (0.6, "#fff1dc"), (1, "#ffe6c8")])
    cloth = cloth * (0.78 + 0.30 * smooth(bx - 0.10, bx + 0.13, X))[..., None]
    seam = (np.abs(np.sin((wl - Y) * 46)) < 0.04) * 0.10
    img = put(img, cloth * (1 - seam)[..., None], sails)
    img = put(img, c("#1c1230"), hull.a())
    wake = mirror(img, wl + 0.004, 8, 0.004)
    near = np.exp(-((X - bx) / 0.16) ** 2) * np.clip((Y - wl - 0.004) * 60, 0, 1) * np.exp(-np.clip(Y - wl, 0, None) / 0.16)
    img = put(img, wake * 0.85, near * 0.75)
    return bloom(img, 0.93, 0.02, 0.45)


def spiral_galaxy():
    img = np.zeros((R, R, 3), np.float32) + c("#03040d")
    img = add(img, c("#3a2a8a") * 0.35, noise(171, 2, 5) ** 2)
    img = add(img, c("#8a2a6a") * 0.22, noise(172, 3, 5) ** 3)
    img = stars(img, 8, 900, 1.0, 0.8)
    turn = math.radians(-24)
    u = (X - 0.5) * math.cos(turn) + (Y - 0.5) * math.sin(turn)
    v = (-(X - 0.5) * math.sin(turn) + (Y - 0.5) * math.cos(turn)) / 0.58
    r, ang = np.hypot(u, v), np.arctan2(v, u)
    arms = (0.5 + 0.5 * np.cos(2 * (ang - 3.1 * np.log(r + 0.004)))) ** 2.2
    cloud = 0.55 + 0.9 * noise(173, 9, 4)
    body = np.exp(-r / 0.17) * smooth(0.52, 0.30, r)
    lit = body * (0.16 + 1.25 * arms * cloud)
    colour = ramp(np.clip(r / 0.36, 0, 1), [(0, "#fff0c8"), (0.25, "#ffc9a0"), (0.55, "#9fb4ff"), (1, "#6a6aff")])
    img = img + colour * (lit * 1.9)[..., None]
    knots = smooth(0.80, 0.97, noise(174, 110, 2)) * arms * body * 3.5
    img = add(img, c("#ff6fb0") * 0.8, knots)
    img = add(img, c("#bfe0ff") * 0.8, smooth(0.84, 0.98, noise(175, 150, 2)) * arms * body * 3)
    lanes = (0.5 + 0.5 * np.cos(2 * (ang - 3.1 * np.log(r + 0.004)) + 2.2)) ** 3 * body * smooth(0.02, 0.08, r)
    img = img * (1 - 0.45 * np.clip(lanes * 3, 0, 1))[..., None]
    img = add(img, c("#fff4d8") * 1.2, np.exp(-(r / 0.035) ** 2))
    img = add(img, c("#ffd9a0") * 0.5, np.exp(-(r / 0.09) ** 2))
    for x, y, s in ((0.20, 0.24, 0.05), (0.82, 0.72, 0.045), (0.76, 0.18, 0.03), (0.24, 0.80, 0.028)):
        img = sparkle(img, x, y, s, "#eaf2ff", 0.9)
    return bloom(img, 0.6, 0.02, 0.7)


def snowy_cabin():
    img = ramp(Y, [(0, "#0a1030"), (0.45, "#1f2f6c"), (0.72, "#4b4c90")])
    img = stars(img, 9, 520, 0.6)
    img = glow(img, 0.24, 0.20, 0.11, "#dfe6ff", 0.30)
    img = put(img, c("#f3f4ff"), disc(0.24, 0.20, 0.042))
    far = ridge(181, 0.56, 0.05, 5)
    img = put(img, c("#1a2a58"), np.maximum(under(far), pines(182, far, 0.07, thick=1.3)))
    mid = ridge(183, 0.63, 0.03, 4)
    img = put(img, c("#101c42"), np.maximum(under(mid), pines(184, mid, 0.12, thick=0.9)))
    ground = ridge(185, 0.735, 0.012, 3)
    snow = ramp((Y - 0.72) / 0.28, [(0, "#b9c6ee"), (0.35, "#8e9dd6"), (1, "#3c4a8c")])
    snow = snow * (0.93 + 0.14 * noise(186, 4, 3, (0.4, 2.5)))[..., None]
    img = put(img, snow, under(ground))
    cx, floor, eave, peak_y = 0.50, 0.745, 0.615, 0.495
    walls = Mask().rect(cx - 0.125, eave, cx + 0.125, floor).poly([(cx - 0.125, eave + 0.002), (cx, peak_y + 0.02), (cx + 0.125, eave + 0.002)])
    walls.rect(cx + 0.062, peak_y - 0.005, cx + 0.098, eave - 0.02)
    logs = 0.82 + 0.18 * (np.sin((Y - eave) * R * 0.19) > -0.6)
    img = put(img, ramp(X, [(cx - 0.125, "#4a2c1c"), (cx + 0.125, "#2c1810")]) * logs[..., None], walls.a())
    roof = Mask()
    for side in (-1, 1):  # snow lying on the roof
        roof.poly([(cx, peak_y), (cx + side * 0.160, eave + 0.006), (cx + side * 0.152, eave + 0.034), (cx, peak_y + 0.034)])
    roof.rect(cx + 0.056, peak_y - 0.022, cx + 0.104, peak_y - 0.002)
    img = put(img, ramp(X, [(cx - 0.16, "#eef2ff"), (cx + 0.16, "#aab6e6")]), roof.a())
    panes = Mask()
    for x in (cx - 0.075, cx + 0.075):
        panes.rect(x - 0.030, eave + 0.030, x + 0.030, eave + 0.085)
    panes.rect(cx - 0.012, peak_y + 0.065, cx + 0.012, peak_y + 0.090)
    lit = panes.a()
    bars = Mask()
    for x in (cx - 0.075, cx + 0.075):
        bars.line([(x, eave + 0.030), (x, eave + 0.085)], 0.004).line([(x - 0.030, eave + 0.0575), (x + 0.030, eave + 0.0575)], 0.004)
    bars.rect(cx - 0.024, eave + 0.035, cx + 0.024, floor)
    img = put(img, c("#ffd27a"), lit)
    img = put(img, c("#24130c"), bars.a())
    for x in (cx - 0.075, cx + 0.075):  # the windows' light on the snow, and around them
        img = glow(img, x, eave + 0.057, 0.075, "#ff9a3a", 0.30)
        img = put(img, c("#ffbf6e"), np.exp(-(dist(x + (x - cx) * 0.25, floor + 0.045, 0.085, 0.030)) ** 2) * under(ground) * 0.55)
    rise = np.clip(peak_y - 0.02 - Y, 0, None)
    plume = np.exp(-((X - (cx + 0.08) - rise * 0.5 - 0.03 * np.sin(rise * 22)) / (0.012 + rise * 0.22)) ** 2) * (Y < peak_y - 0.015) * np.exp(-rise / 0.20)
    img = put(img, c("#8d8fc4"), np.clip(plume * (0.4 + 0.9 * noise(187, 8, 4)), 0, 1) * 0.6)
    front = Mask()
    for x, tall in ((0.10, 0.50), (0.22, 0.30), (0.90, 0.52), (0.79, 0.28)):
        pine(front, x, 0.93, tall)
    trees = front.a()
    img = put(img, c("#070d24"), trees)
    caps = np.clip(trees - np.roll(np.roll(trees, int(0.009 * R), axis=0), int(0.004 * R), axis=1), 0, 1)
    img = put(img, c("#c9d4f5"), caps * 0.8)
    rng = np.random.default_rng(189)
    flakes = Mask()
    for _ in range(170):
        flakes.circle(rng.random(), rng.random(), rng.choice([0.0012, 0.0018, 0.0028]), rng.uniform(90, 230))
    img = add(img, np.ones(3) * 0.75, flakes.a(1.6))
    return bloom(img, 0.8, 0.02, 0.8)


# In the order the selector shows them, after the pictures that were there: "33-" onwards.
DRAWN = [lantern_sea, radio_telescope, misty_pines, mountain_lake, northern_lights, volcano, city_lights, crescent_moon,
         lighthouse, golden_sunburst, film_reel, hot_air_balloon, evening_sail, spiral_galaxy, snowy_cabin]
FIRST = 33


def main():
    args = sys.argv[1:]
    sheet = args[args.index("--sheet") + 1] if "--sheet" in args else None
    only = [a for a in args if not a.startswith("--") and a != sheet]
    made = []
    for number, draw in enumerate(DRAWN, FIRST):
        slug = draw.__name__.replace("_", "-")
        if only and slug not in only and draw.__name__ not in only:
            continue
        name = f"{number}-{slug}.png"
        picture = finish(draw(), name)
        picture.save(os.path.join(PICTURES, name), optimize=True)
        made.append((name, picture))
        print(name, os.path.getsize(os.path.join(PICTURES, name)) // 1024, "KB")

    # The list beside them, which Scripts/make-icons.py holds the files to.
    path = os.path.join(PICTURES, "manifest.json")
    entries = json.load(open(path))
    listed = {entry["filename"] for entry in entries}
    for number, draw in enumerate(DRAWN, FIRST):
        name = f"{number}-{draw.__name__.replace('_', '-')}.png"
        if name not in listed and os.path.exists(os.path.join(PICTURES, name)):
            entries.append({"id": str(number), "name": " ".join(w.capitalize() for w in draw.__name__.split("_")), "filename": name})
    with open(path, "w") as f:
        json.dump(entries, f, indent=2)
        f.write("\n")

    if sheet and made:
        across, cell = 5, 400
        page = Image.new("RGB", (across * cell, -(-len(made) // across) * cell), (12, 12, 20))
        for i, (_, picture) in enumerate(made):
            small = picture.resize((cell - 20, cell - 20), Image.LANCZOS)
            page.paste(small, (i % across * cell + 10, i // across * cell + 10), small)
        page.save(sheet, quality=90)


if __name__ == "__main__":
    main()

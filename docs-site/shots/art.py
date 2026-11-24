"""Draws the artwork of the made-up library the docs' screenshots show: a scene, by script.

Nothing here is a real film's art. A scene is a sky, a sun or moon, and a few layers of
land, drawn from a kind, a palette and a seed, so the same title always gets the same picture.

    scene(kind, palette, seed, w, h)            the picture, no words
    poster(title, tagline, font, ...)           1000 x 1500, with the title on it
    logo(title, font)                           the title alone, white on nothing
"""
import math
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

SUP = "/System/Library/Fonts/Supplemental/"
FONTS = {  # name: (file, face index, upper case, letter spacing as a share of the size)
    "futura": (SUP + "Futura.ttc", 4, True, 0.04),
    "futura-light": (SUP + "Futura.ttc", 0, True, 0.22),
    "avenir": ("/System/Library/Fonts/Avenir Next.ttc", 8, True, 0.10),
    "avenir-thin": ("/System/Library/Fonts/Avenir Next.ttc", 10, True, 0.30),
    "condensed": ("/System/Library/Fonts/Avenir Next Condensed.ttc", 8, True, 0.06),
    "didot": (SUP + "Didot.ttc", 0, True, 0.16),
    "didot-italic": (SUP + "Didot.ttc", 1, False, 0.0),
    "baskerville": (SUP + "Baskerville.ttc", 5, False, 0.0),
    "bodoni": (SUP + "Bodoni 72.ttc", 2, True, 0.08),
    "rockwell": (SUP + "Rockwell.ttc", 2, True, 0.06),
    "gill": (SUP + "GillSans.ttc", 4, True, 0.14),
    "copperplate": (SUP + "Copperplate.ttc", 2, False, 0.06),
    "typewriter": (SUP + "AmericanTypewriter.ttc", 0, False, 0.02),
    "rounded": ("/System/Library/Fonts/SFCompactRounded.ttf", 0, False, 0.0),
}

PALETTES = {  # sky top, sky middle, horizon, far land, near land, light
    "dusk": ("#1b1740", "#6b3a78", "#f08a5d", "#5a3f6e", "#161224", "#ffd9a0"),
    "dawn": ("#27406b", "#e49a8c", "#ffd9a8", "#6f7fa3", "#1d2740", "#fff1cf"),
    "night": ("#05081c", "#0f1f4a", "#27457a", "#16264d", "#04060f", "#dfe9ff"),
    "ember": ("#2a0c12", "#8a2a1d", "#f2a03d", "#6a2418", "#170708", "#ffe0a3"),
    "teal": ("#06272e", "#0f6a70", "#8fd6c4", "#1d5a61", "#04161b", "#eafff5"),
    "noon": ("#2f6fb6", "#7fb6e6", "#e8f3fb", "#6c93b8", "#22384f", "#ffffff"),
    "rose": ("#3a1d44", "#b9577e", "#ffc3a8", "#7d4a72", "#22122b", "#fff0e0"),
    "moss": ("#14251d", "#3f6b4a", "#d7d49a", "#35573f", "#0b1711", "#fbf6cf"),
    "sand": ("#7a4a2a", "#d99a5b", "#f7dba7", "#b9773f", "#4a2a17", "#fff6dc"),
    "ice": ("#16304f", "#5c8fba", "#dcefff", "#8fb3d1", "#22405f", "#ffffff"),
    "violet": ("#120a2e", "#44267a", "#c77dd1", "#3c2468", "#0b0619", "#f4dcff"),
    "storm": ("#11151c", "#39434f", "#93a0a8", "#3f4a54", "#0a0d11", "#e7eef2"),
}


def rgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)], dtype=np.float32)


def mix(a, b, t):
    return a + (b - a) * t


def ridge(rng, w, base, rough, detail=5):
    """A skyline of land: its height at each x, as a share of the picture's height."""
    x = np.linspace(0, 1, w)
    y = np.zeros(w)
    for k in range(1, detail + 1):
        y += np.sin(x * math.pi * 2 * k * rng.uniform(0.6, 1.6) + rng.uniform(0, 6.3)) / k ** 1.25
    return base + y / 2.2 * rough


def scene(kind, palette, seed, w, h, light_x=0.72, horizon=0.62):
    rng = random.Random(f"{kind}/{palette}/{seed}")
    top, mid, hor, far, near, light = (rgb(c) for c in PALETTES[palette])
    S = 2
    W, H = w * S, h * S
    yy = np.linspace(0, 1, H)[:, None]
    t = np.clip(yy / horizon, 0, 1)
    sky = np.where(t[..., None] < 0.55, mix(top, mid, (t / 0.55)[..., None]), mix(mid, hor, ((t - 0.55) / 0.45)[..., None]))
    img = np.repeat(sky, W, axis=1).astype(np.float32)

    # The light: a sun or moon and the glow around it.
    night = palette in ("night", "violet", "storm", "teal")
    cx, cy = light_x * W, (horizon - rng.uniform(0.10, 0.30)) * H
    if kind == "space":
        cy = rng.uniform(0.22, 0.4) * H
    X, Y = np.meshgrid(np.arange(W), np.arange(H))
    d = np.hypot(X - cx, Y - cy) / H
    radius = rng.uniform(0.045, 0.085) * (1.7 if kind == "space" else 1)
    img += (light - img) * (np.exp(-(d / 0.34) ** 2) * 0.42)[..., None]
    disc = np.clip((radius - d) * H / 3, 0, 1)
    img = mix(img, light, (disc * (0.95 if not night else 0.9))[..., None])
    if kind == "space":  # a ringed planet instead of a sun
        ring = np.exp(-(((X - cx) / (radius * H * 2.3)) ** 2 + ((Y - cy) / (radius * H * 0.42)) ** 2 - 1) ** 2 * 60)
        img = mix(img, light, (ring * 0.55 * (1 - disc))[..., None])

    # Stars, where the sky is dark.
    if night or kind == "space" or palette in ("dusk",):
        stars = Image.new("L", (W, H), 0)
        sd = ImageDraw.Draw(stars)
        for _ in range(int(W * H / 9000)):
            x, y = rng.randrange(W), int(rng.random() ** 1.6 * horizon * H)
            r = rng.choice((1, 1, 1, 2, 2, 3))
            sd.ellipse((x - r, y - r, x + r, y + r), fill=rng.randint(90, 255))
        img = mix(img, np.array([255, 255, 255], np.float32), (np.asarray(stars, np.float32) / 255 * 0.8)[..., None])

    canvas = Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))
    draw = ImageDraw.Draw(canvas, "RGBA")

    def fill(profile, colour, alpha=255):
        pts = [(x, float(profile[x]) * H) for x in range(0, W, 4)] + [(W, float(profile[-1]) * H), (W, H), (0, H)]
        draw.polygon(pts, fill=tuple(int(c) for c in colour) + (alpha,))

    layers = {"mountains": 5, "forest": 5, "dunes": 5, "sea": 2, "city": 3, "canyon": 4, "space": 3, "snow": 5, "island": 2, "fields": 4}[kind]
    rough = {"mountains": 0.20, "forest": 0.10, "dunes": 0.08, "sea": 0.03, "city": 0.05, "canyon": 0.16, "space": 0.10, "snow": 0.22, "island": 0.03, "fields": 0.05}[kind]
    for i in range(layers):
        f = i / max(layers - 1, 1)
        base = horizon - 0.05 + f * (1 - horizon) * 0.78 + (0.03 if kind in ("sea", "island") else 0)
        prof = ridge(rng, W, base, rough * (1 - f * 0.45) * (1.0 if kind != "dunes" else 0.9), detail=3 if kind in ("dunes", "fields") else 6)
        colour = mix(mix(far, hor, 0.45 * (1 - f)), near, f ** 0.8)
        if kind in ("sea", "island") and i == 0:
            # Water: the sky's colours again, darker, with lines of light under the sun.
            water = mix(mid, near, 0.55)
            fill(np.full(W, horizon + 0.012), water)
            for _ in range(70):
                y = rng.uniform(horizon + 0.02, 1.0)
                spread = (y - horizon) * 0.5 + 0.03
                x0 = (light_x + rng.uniform(-spread, spread)) * W
                ln = rng.uniform(0.01, 0.07) * W
                draw.line((x0 - ln, y * H, x0 + ln, y * H), fill=tuple(int(c) for c in light) + (rng.randint(40, 150),), width=S * 2)
            if kind == "island":
                isl = ridge(rng, W, horizon + 0.02, 0.0)
                bump = np.exp(-((np.linspace(0, 1, W) - rng.uniform(0.25, 0.5)) / 0.11) ** 2) * 0.13 * (1 + 0.25 * np.sin(np.linspace(0, 40, W)))
                fill(isl - bump, mix(far, near, 0.6))
            continue
        if kind == "city" and i < 2:
            # A skyline: towers with lit windows.
            x = 0
            while x < W:
                bw = rng.randint(int(W * 0.018), int(W * 0.05))
                bh = rng.uniform(0.05, 0.30 - i * 0.08) * H
                y0 = (horizon + 0.03 + i * 0.05) * H - bh
                draw.rectangle((x, y0, x + bw, H), fill=tuple(int(c) for c in colour) + (255,))
                for wy in range(int(y0) + 10, int((horizon + 0.2) * H), 16):
                    for wx in range(x + 6, x + bw - 6, 12):
                        if rng.random() < 0.34:
                            draw.rectangle((wx, wy, wx + 5, wy + 7), fill=tuple(int(c) for c in light) + (rng.randint(110, 230),))
                x += bw + rng.randint(0, int(W * 0.008))
            continue
        fill(prof, colour)
        if kind in ("forest", "mountains", "snow") and i >= layers - 3:
            # Pines along the nearer ridges.
            step = int(W * (0.016 - 0.003 * (i - (layers - 3))))
            for x in range(0, W, max(step, 8)):
                if rng.random() < (0.9 if kind == "forest" else 0.45):
                    th = rng.uniform(0.035, 0.09) * H * (0.6 + f)
                    y = float(prof[min(x, W - 1)]) * H + 6
                    hw = th * 0.2
                    draw.polygon([(x, y - th), (x - hw, y), (x + hw, y)], fill=tuple(int(c) for c in colour) + (255,))
        if kind == "snow" and i < 3:
            cap = prof + 0.012 + 0.02 * np.abs(np.sin(np.linspace(0, 60, W)))
            pts = [(x, float(prof[x]) * H) for x in range(0, W, 4)] + [(x, float(cap[x]) * H) for x in range(W - 1, -1, -4)]
            draw.polygon(pts, fill=tuple(int(c) for c in mix(light, hor, 0.25)) + (200 - i * 40,))

    out = canvas.resize((w, h), Image.LANCZOS)
    # Grain and a darker edge, so it reads as a photograph of a print and not a flat fill.
    arr = np.asarray(out, np.float32)
    g = np.random.default_rng(hash((kind, palette, seed)) % 2 ** 32).normal(0, 5.5, (h, w, 1))
    vx, vy = np.meshgrid(np.linspace(-1, 1, w), np.linspace(-1, 1, h))
    vig = 1 - 0.30 * np.clip(np.hypot(vx * 0.85, vy) - 0.45, 0, 1)[..., None]
    return Image.fromarray(np.clip((arr + g) * vig, 0, 255).astype(np.uint8))


def font(name, size):
    path, index, upper, track = FONTS[name]
    return ImageFont.truetype(path, size, index=index), upper, track


def lines_of(title, most):
    """The title broken into lines of about `most` letters, never mid-word."""
    words, lines = title.split(), [""]
    for word in words:
        if lines[-1] and len(lines[-1]) + 1 + len(word) > most:
            lines.append(word)
        else:
            lines[-1] = (lines[-1] + " " + word).strip()
    return lines


def write(draw, xy, text, f, track, fill, anchor="mm"):
    """Draws a line with letter spacing, centred on xy (or starting there with anchor 'lm')."""
    size = f.size
    widths = [draw.textlength(ch, font=f) + track * size for ch in text]
    total = sum(widths) - track * size
    x = xy[0] - total / 2 if anchor == "mm" else xy[0]
    for ch, wd in zip(text, widths):
        draw.text((x, xy[1]), ch, font=f, fill=fill, anchor="lm")
        x += wd
    return total


def fitted(draw, title, name, width, start, most, tall=None):
    """The font size at which every line of the title fits in `width`, and all of them in `tall`."""
    size = start
    while True:
        f, upper, track = font(name, size)
        text = title.upper() if upper else title
        ls = lines_of(text, most)
        widest = max(sum(draw.textlength(ch, font=f) + track * size for ch in line) for line in ls)
        if (widest <= width and (tall is None or len(ls) * size * 1.08 <= tall)) or size <= 24:
            return f, track, ls
        size = int(size * 0.94)


def poster(title, tagline, name, kind, palette, seed, w=1000, h=1500):
    img = scene(kind, palette, seed, w, h, light_x=0.5 + ((seed % 5) - 2) * 0.07, horizon=0.56).convert("RGBA")
    shade = Image.new("L", (w, h), 0)
    sd = np.linspace(0, 1, h)[:, None]
    shade = Image.fromarray((np.clip((sd - 0.50) / 0.40, 0, 1) ** 1.3 * 215).astype(np.uint8).repeat(w, axis=1))
    img = Image.composite(Image.new("RGBA", (w, h), (4, 5, 12, 255)), img, shade)
    draw = ImageDraw.Draw(img)
    f, track, ls = fitted(draw, title, name, w * 0.84, 150, 14)
    lh = f.size * 1.08
    # A title of three lines grows upwards, so its last line stays clear of the rule and the tagline.
    y = min(h * 0.845 + lh * (len(ls) - 1) / 2, h * 0.855) - lh * (len(ls) - 1)
    for line in ls:
        write(draw, (w / 2, y), line, f, track, (255, 255, 255, 255))
        y += lh
    tf = ImageFont.truetype(FONTS["gill"][0], 30, index=7)
    write(draw, (w / 2, h * 0.945), tagline.upper(), tf, 0.16, (255, 255, 255, 190))
    draw.line((w * 0.42, h * 0.918, w * 0.58, h * 0.918), fill=(255, 255, 255, 110), width=2)
    return img.convert("RGB")


def logo(title, name, w=1200, h=420):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    draw = ImageDraw.Draw(img)
    f, track, ls = fitted(draw, title, name, w * 0.94, 190, 16, tall=h * 0.9)
    lh = f.size * 1.06
    y = h / 2 - lh * (len(ls) - 1) / 2
    soft = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sdraw = ImageDraw.Draw(soft)
    for line in ls:
        write(sdraw, (w / 2, y + 4), line, f, track, (0, 0, 0, 150))
        y += lh
    img.alpha_composite(soft.filter(ImageFilter.GaussianBlur(8)))
    y = h / 2 - lh * (len(ls) - 1) / 2
    for line in ls:
        write(draw, (w / 2, y), line, f, track, (255, 255, 255, 255))
        y += lh
    box = img.getbbox()
    return img.crop((max(box[0] - 20, 0), max(box[1] - 20, 0), min(box[2] + 20, w), min(box[3] + 20, h)))


if __name__ == "__main__":  # a sheet of samples, to look at the drawing
    import sys
    kinds = ["mountains", "forest", "dunes", "sea", "city", "canyon", "space", "snow", "island", "fields"]
    pals = list(PALETTES)
    names = list(FONTS)
    sheet = Image.new("RGB", (10 * 250, 375 + 141 * 2), (10, 10, 16))
    for i, kind in enumerate(kinds):
        p = poster(["The Long Way Down", "Paper Lanterns", "Saltline", "Afterglow County", "North of Nowhere", "Quiet Engines", "Halcyon", "The Cartographer's Daughter", "Low Tide", "Glass Orchard"][i],
                   "a made-up film", names[i % len(names)], kind, pals[i % len(pals)], i + 3)
        sheet.paste(p.resize((250, 375)), (i * 250, 0))
        sheet.paste(scene(kind, pals[(i + 4) % len(pals)], i, 1920, 1080).resize((250, 141)), (i * 250, 375))
        lg = logo("Quiet Engines", names[(i + 5) % len(names)])
        lg.thumbnail((240, 130))
        sheet.paste(lg, (i * 250 + 5, 375 + 146), lg)
    sheet.save(sys.argv[1] if len(sys.argv) > 1 else "art-sheet.jpg", quality=88)

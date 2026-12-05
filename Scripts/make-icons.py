#!/usr/bin/env python3
"""Builds the icons and brand images from Branding/remedia-logo.png. Run from the repo root:

    python3 Scripts/make-icons.py && python3 Scripts/mac-icon.py
    python3 Scripts/make-icons.py --check    # writes nothing; exits 1 if an image is not what this makes

The logo is one flat picture: the mark and the wordmark on a dark field. This cuts the two
out of it (everything brighter than the field), then rebuilds each size from the mark on a
field drawn here, because Apple TV icons are wide and layered and iPhone icons are square.
No icon or banner carries the name, so the wordmark is cut and left out.
A new logo: replace the PNG, check MARK, WORD and R_TURN below, rerun.
"""
import json
import os
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image, ImageDraw

SRC = "Branding/remedia-logo.png"
# Where the pieces sit in the source, as fractions of its size (left, top, right, bottom).
MARK = (0.272, 0.180, 0.740, 0.655)
WORD = (0.128, 0.662, 0.872, 0.808)  # not drawn anywhere, but cut out so it is not read as field

TV = "Remedia/Assets.xcassets/"
BRAND = TV + "App Icon & Top Shelf Image.brandassets/"
IOS = "RemediaiOS/Assets.xcassets/"
VISION = "RemediaVision/Assets.xcassets/AppIcon.solidimagestack/"
MAPS = "Remedia/Views/Components/"  # the welcome backdrop's maps sit beside its shader

BASE = (0.030, 0.025, 0.190)  # the field, measured from the logo
# Its four corner glows: (corner, colour at the corner), measured the same way.
GLOWS = [((0, 0), (0.00, 0.32, 0.60)), ((1, 0), (0.50, 0.02, 0.85)),
         ((0, 1), (0.21, 0.03, 0.38)), ((1, 1), (0.02, 0.17, 0.39))]
FLAT = (0.035, 0.035, 0.090)  # the plain field of the two simple icons

# The welcome backdrop (see welcome()): how tall the R stands on the map script's canvas, how
# brightly it is drawn, and where its ribbon turns at the top left, as fractions of the mark.
R_HEIGHT, R_LIGHT, R_TURN = 0.9, 0.45, (0.14, 0.115)
FLOW_START = (0.31, 0.19)  # where tools/welcome/flow_map.py starts its path, as fractions of its canvas

PICTURES = "Branding/ProfilePictures/"      # the source profile pictures, with their list
FACES = "Remedia/Remedia/ProfilePictures/"  # the app's copies, which `RemediaProfilePictures` lists
FACE = 600  # pixels: in focus a face on Who's Watching is 285 points across, 570 pixels on a 4K Apple TV

CHECK = "--check" in sys.argv[1:]
STALE = []  # with --check: the images that are not what this script makes


def blur(x, sigma):
    """Gaussian blur of an HxW or HxWxC float array."""
    pad = int(3 * sigma) + 1
    padded = np.pad(x, [(pad, pad), (pad, pad)] + [(0, 0)] * (x.ndim - 2), mode="edge")
    fy = np.fft.fftfreq(padded.shape[0])[:, None]
    fx = np.fft.fftfreq(padded.shape[1])[None, :]
    kernel = np.exp(-2 * (np.pi * sigma) ** 2 * (fx ** 2 + fy ** 2))
    if x.ndim == 3:
        kernel = kernel[..., None]
    return np.fft.ifft2(np.fft.fft2(padded, axes=(0, 1)) * kernel, axes=(0, 1)).real[pad:-pad, pad:-pad]


def cut():
    """The source as straight-alpha RGBA with the dark field removed."""
    a = np.asarray(Image.open(SRC).convert("RGB"), np.float32) / 255
    value = a.max(2)
    alpha = np.clip((value - 0.36) / 0.26, 0, 1)  # around the logo the field stays under 0.35, the logo over 0.60
    alpha = alpha * alpha * (3 - 2 * alpha)
    h, w = value.shape
    inside = np.zeros_like(alpha)
    for box in (MARK, WORD):  # the tile's corner glows are as bright as the logo, so stay off them
        x0, y0, x1, y1 = (round(f * s) for f, s in zip(box, (w, h, w, h)))
        inside[y0:y1, x0:x1] = 1
    alpha *= inside
    # An edge pixel is part field. Take the field back out, or the edge carries a dark fringe.
    known = (blur(alpha, 3) < 0.004).astype(np.float32)
    field_here = blur(a * known[..., None], 24) / np.maximum(blur(known, 24), 1e-4)[..., None]
    rgb = (a - (1 - alpha)[..., None] * field_here) / np.maximum(alpha, 1e-3)[..., None]
    return np.dstack([np.clip(rgb, 0, 1), alpha]).astype(np.float32)


def piece(rgba, box):
    """One region of the cut source, trimmed to what is visible in it."""
    h, w = rgba.shape[:2]
    x0, y0, x1, y1 = (round(f * s) for f, s in zip(box, (w, h, w, h)))
    region = rgba[y0:y1, x0:x1]
    ys, xs = np.where(region[..., 3] > 0.02)
    return region[ys.min():ys.max() + 1, xs.min():xs.max() + 1]


def resized(rgba, height, how=Image.LANCZOS):
    """Resized to `height` pixels tall, premultiplied so the edges stay clean."""
    width = max(1, round(rgba.shape[1] * height / rgba.shape[0]))
    pre = rgba.copy()
    pre[..., :3] *= pre[..., 3:]
    out = np.dstack([np.asarray(Image.fromarray(pre[..., i]).resize((width, height), how)) for i in range(4)])
    out = np.clip(out, 0, 1)
    out[..., :3] /= np.maximum(out[..., 3:], 1e-3)
    return np.clip(out, 0, 1)


def pixelated(rgba, height, cells=22):
    return resized(resized(rgba, cells, Image.BOX), height, Image.NEAREST)


def white(rgba):
    out = rgba.copy()
    out[..., :3] = 1
    return out


def glow(rgba, strength=0.55):
    """A soft halo of the piece's own colours, on a canvas with room for it."""
    sigma = rgba.shape[0] * 0.09
    pad = int(3 * sigma)
    pre = np.pad(rgba, [(pad, pad), (pad, pad), (0, 0)])
    pre[..., :3] *= pre[..., 3:]
    soft = np.clip(blur(pre, sigma), 0, 1)
    soft[..., :3] /= np.maximum(soft[..., 3:], 1e-3)
    soft[..., 3] *= strength
    return np.clip(soft, 0, 1)


def field(w, h):
    """The logo's dark field with its corner glows, at any shape."""
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    out = np.empty((h, w, 3), np.float32)
    out[:] = BASE
    for (cx, cy), colour in GLOWS:
        distance = ((x - cx * w) ** 2 + (y - cy * h) ** 2) / min(w, h) ** 2
        out += np.exp(-distance / 0.059)[..., None] * np.float32(colour)
    return np.clip(out, 0, 1)


def flat(w, h):
    out = np.empty((h, w, 3), np.float32)
    out[:] = FLAT
    return out


def layer(w, h, rgba):
    """A transparent canvas with the piece centred on it."""
    out = np.zeros((h, w, 4), np.float32)
    ph, pw = rgba.shape[:2]
    y, x = (h - ph) // 2, (w - pw) // 2
    ys, xs = slice(max(y, 0), min(y + ph, h)), slice(max(x, 0), min(x + pw, w))
    out[ys, xs] = rgba[ys.start - y:ys.stop - y, xs.start - x:xs.stop - x]
    return out


def flatten(back, *layers):
    out = back.copy()
    for top in layers:
        out = top[..., :3] * top[..., 3:] + out * (1 - top[..., 3:])
    return out


def store(path, pixels):
    """Writes 8-bit pixels as they are, or with --check notes a file that differs from them."""
    assert os.path.exists(path), f"not an existing asset: {path}"  # a typo must not add a stray file
    if not CHECK:
        Image.fromarray(pixels).save(path, optimize=True)
    elif not np.array_equal(np.asarray(Image.open(path)), pixels):
        STALE.append(path)


def save(path, img):
    img = np.clip(img, 0, 1)
    if img.shape[2] == 3:  # a dark gradient bands at 8 bits without a little noise
        img = img + (np.random.default_rng(0).random(img.shape, np.float32) - 0.5) / 255
    store(path, (np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8))


def welcome(mark):
    """The welcome backdrop's maps and its sky (`WelcomeGlowView`); the launch splash shares the sky.

    The maps come from tools/welcome/flow_map.py, run as it is, so the maps are made by the version
    its shader was written for. It reads "the app icon's front layer" on a canvas of 480 by 288
    and starts its path at one fixed place on it. The mark
    is put where that place is the turn at its top left. The path then runs both ways round the
    ribbon, down the stem and across the top, and ends at the foot of the leg, so the shader's
    four colours lie along the R much as they do in the logo: cyan at the turn, blue on the stem
    and the top, violet round the bow, magenta at the foot.
    """
    w, h = 480, 288
    r = resized(mark, round(h * R_HEIGHT))
    assert r[round(R_TURN[1] * r.shape[0]), round(R_TURN[0] * r.shape[1]), 3] > 0.9, "R_TURN is not on the ribbon"
    # The shader's levels were set for thin strands of light. A solid ribbon at full strength floods the screen.
    r[..., 3] *= R_LIGHT
    rh, rw = r.shape[:2]
    x, y = int(FLOW_START[0] * w) - round(R_TURN[0] * rw), int(FLOW_START[1] * h) - round(R_TURN[1] * rh)
    front = np.zeros((h, w, 4), np.float32)
    front[y:y + rh, x:x + rw] = r
    with tempfile.TemporaryDirectory() as folder:
        paths = [os.path.join(folder, name) for name in ("front.png", "flow.png", "spill.png")]
        Image.fromarray((front * 255 + 0.5).astype(np.uint8)).save(paths[0])
        subprocess.run([sys.executable, "tools/welcome/flow_map.py", *paths], check=True)
        flow, spill = (np.asarray(Image.open(path)) for path in paths[1:])

    # How far along the path each place is, 0 to 1, as the shader reads it. The maps hold the
    # canvas in the middle half of one twice its size.
    along = (flow[..., 0] + flow[..., 2] / 255) / 256
    def place(fx, fy):
        return h // 2 + y + round(fy * rh), w // 2 + x + round(fx * rw)
    assert flow.shape == (2 * h, 2 * w, 3) and along[place(*R_TURN)] < 0.02 and along[place(0.86, 0.955)] > 0.9, \
        "tools/welcome/flow_map.py no longer starts its path where FLOW_START says: the R's colours would be out of place"
    store(MAPS + "WelcomeFlow.png", flow)
    store(MAPS + "WelcomeSpill.png", spill)

    # The sky behind the R is the field's own navy. The shader adds the glow to it and writes 8 bits,
    # and the glow's dark edge bands on a TV unless the sky has the grain a picture of one would.
    sky = np.empty((576, 960, 3), np.float32)
    sky[:] = BASE
    save(TV + "WelcomeStars.imageset/back.png", sky + np.random.default_rng(1).normal(0, 1 / 255, sky.shape))


def round_cut(img, inset, name):
    """A round picture cut to a circle inside its own edge, by `inset` of its radius.

    The 32 with a character (2026-11-16) are round pictures as an image tool drew them, and each has that
    tool's edge outside the drawing: a white ring, a checkerboard where the tool meant nothing to be, or a
    shadow down one side. A face is drawn round, to the edge of its file, so that edge would show.
    What was cleared in them was black, so the picture is laid on black first: two of them are a
    hundredth see-through all over."""
    left, top, right, bottom = img.getchannel("A").point(lambda a: 255 * (a > 128)).getbbox()
    r = max(right - left, bottom - top) / 2 * (1 - inset)
    side = round(2 * r)
    x, y = round((left + right) / 2 - r), round((top + bottom) / 2 - r)
    cut = img.crop((x, y, x + side, y + side))
    disc = Image.new("L", (side * 4, side * 4), 0)
    ImageDraw.Draw(disc).ellipse((0, 0, side * 4 - 1, side * 4 - 1), fill=255)
    disc = disc.resize((side, side), Image.LANCZOS)
    # The cut's one check: its circle lies inside the picture, so nothing clear is inside it.
    assert np.asarray(cut.getchannel("A"))[np.asarray(disc) == 255].min() > 128, f"{name}: the cut is not inside the picture"
    flat = Image.alpha_composite(Image.new("RGBA", cut.size, (0, 0, 0, 255)), cut)
    flat.putalpha(disc)
    return flat


def pictures():
    """The pictures a profile chooses from: the source pictures, no larger than the largest face drawn.

    A saved choice names its picture's file, so a file that has shipped is never renamed. The app
    says a picture's name from its file's name, so the list that came with them has to agree.

    The selector shows the pictures in the order of their files' names, and the list is in that
    order. The 32 with a character stand first, so their names sort first: "0001-" to
    "0032-", ahead of the earlier names, "11-" to "28-". Three digits would not do it: "010-"
    sorts after "01-". They took the place of every earlier picture with a character. The ten
    with none are kept as they were, and a set that is to stand after them goes on from "33-".

    An entry of the list with an "inset" is cut to a circle that far inside its own round edge
    (`round_cut`): those 32 are, by 0.08, which was the least that left none of any edge."""
    entries = json.load(open(PICTURES + "manifest.json"))
    # The app sorts the names without ".png", which differs when one name begins with another.
    order = [entry["filename"].removesuffix(".png") for entry in entries]
    assert order == sorted(order), \
        f"Branding/ProfilePictures: the selector would not show the list's order, from {next(a for a, b in zip(order, sorted(order)) if a != b)}"
    listed = {entry["filename"]: entry["name"] for entry in entries}
    insets = {entry["filename"]: entry["inset"] for entry in entries if "inset" in entry}
    files = sorted(name for name in os.listdir(PICTURES) if name.endswith(".png"))
    assert files == sorted(listed), "Branding/ProfilePictures: its list and its files differ"
    wanted = set()
    for name in files:
        said = " ".join(word.capitalize() for word in name[:-4].split("-")[1:])
        assert said == listed[name], f"{name}: the list says {listed[name]!r}, the app would say {said!r}"
        img = Image.open(PICTURES + name).convert("RGBA")
        assert img.width == img.height, f"{name} is not square"
        if name in insets:
            img = round_cut(img, insets[name], name)
        if img.width > FACE:
            img = img.resize((FACE, FACE), Image.LANCZOS)
        pixels = np.asarray(img)
        copy = "RemediaProfile-" + name
        wanted.add(copy)
        if not CHECK:
            os.makedirs(FACES, exist_ok=True)
            Image.fromarray(pixels).save(FACES + copy, optimize=True)
        elif not os.path.exists(FACES + copy) or not np.array_equal(np.asarray(Image.open(FACES + copy).convert("RGBA")), pixels):
            STALE.append(FACES + copy)
    # A copy whose picture is gone would still be offered.
    for extra in sorted(set(n for n in os.listdir(FACES) if n.endswith(".png")) - wanted) if os.path.isdir(FACES) else []:
        if CHECK:
            STALE.append(FACES + extra)
        else:
            os.remove(FACES + extra)


def main():
    source = cut()
    mark = piece(source, MARK)

    def stack(name, scale, back, front, middle=None):
        """One size of a layered Apple TV icon."""
        parts = {"Front": front, "Back": back, **({"Middle": middle} if middle is not None else {})}
        for part, img in parts.items():
            save(f"{name}/{part}.imagestacklayer/Content.imageset/{part.lower()}@{scale}x.png", img)

    # Apple TV: the mark over the field, with a halo between them for the parallax.
    for w, h, scale, name in ((400, 240, 1, "App Icon"), (800, 480, 2, "App Icon"),
                              (1280, 768, 1, "App Icon - App Store")):
        stack(BRAND + name + ".imagestack", scale, field(w, h),
              layer(w, h, resized(mark, round(h * 0.60))),
              layer(w, h, glow(resized(mark, round(h * 0.45)))))
    for w, h, scale in ((400, 240, 1), (800, 480, 2)):
        size = round(h * 0.56)
        stack(TV + "AppIconSimpleColor.imagestack", scale, flat(w, h), layer(w, h, resized(mark, size)))
        stack(TV + "AppIconSimpleWhite.imagestack", scale, flat(w, h), layer(w, h, white(resized(mark, size))))
        stack(TV + "AppIconPixel.imagestack", scale, field(w, h), layer(w, h, pixelated(mark, size)))

    # The icon picker's previews: each icon as one flat picture.
    w, h = 800, 480
    size = round(h * 0.56)
    previews = {
        "standard": flatten(field(w, h), layer(w, h, glow(resized(mark, round(h * 0.45)))),
                            layer(w, h, resized(mark, round(h * 0.60)))),
        "simpleColour": flatten(flat(w, h), layer(w, h, resized(mark, size))),
        "simpleWhite": flatten(flat(w, h), layer(w, h, white(resized(mark, size)))),
        "pixel": flatten(field(w, h), layer(w, h, pixelated(mark, size))),
    }
    for name, img in previews.items():
        save(f"{TV}AppIconArt-{name}.imageset/art@2x.png", img)

    # Top Shelf banners, shown when the app sits in the top row with nothing of its own to show.
    for w, h, path in ((1920, 720, "Top Shelf Image.imageset/topshelf-1920x720.png"),
                       (3840, 1440, "Top Shelf Image.imageset/topshelf-3840x1440.png"),
                       (2320, 720, "Top Shelf Image Wide.imageset/topbar small.png"),
                       (4640, 1440, "Top Shelf Image Wide.imageset/topbar.png")):
        save(BRAND + path, flatten(field(w, h), layer(w, h, glow(resized(mark, round(h * 0.375)))),
                                   layer(w, h, resized(mark, round(h * 0.50)))))

    # The launch animation pours and lights this shape, so it is the mark alone.
    save(TV + "LaunchRiver.imageset/river.png", layer(772, 658, resized(mark, 560)))
    welcome(mark)

    # iPhone and iPad: square, full bleed, no name. Scripts/mac-icon.py builds the Mac set from these.
    s = 1024
    size = round(s * 0.56)
    save(IOS + "AppIcon.appiconset/Remedia-iOS-1024.png",
         flatten(field(s, s), layer(s, s, glow(resized(mark, round(s * 0.42)))), layer(s, s, resized(mark, size))))
    save(IOS + "AppIconSimpleColor.appiconset/icon-1024.png", flatten(flat(s, s), layer(s, s, resized(mark, size))))
    save(IOS + "AppIconSimpleWhite.appiconset/icon-1024.png", flatten(flat(s, s), layer(s, s, white(resized(mark, size)))))
    save(IOS + "AppIconPixel.appiconset/icon-1024.png", flatten(field(s, s), layer(s, s, pixelated(mark, size))))
    # Apple Vision Pro: a layered icon, the mark alone over the field.
    save(VISION + "Back.solidimagestacklayer/Content.imageset/Back.png", field(s, s))
    save(VISION + "Front.solidimagestacklayer/Content.imageset/Front.png", layer(s, s, resized(mark, size)))
    pictures()
    if STALE:
        sys.exit("not what Scripts/make-icons.py makes:\n  " + "\n  ".join(STALE))
    print("every image is what this script makes" if CHECK else "icons written; now run Scripts/mac-icon.py")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Makes a screenshot ready for the docs: python3 docs-site/shots/web.py <shot.png> <name>

Writes docs-site/public/shots/<name>.webp, 1600 px wide, and prints the <figure> to paste into a page.
"""
import pathlib
import sys

from PIL import Image

OUT = pathlib.Path(__file__).resolve().parents[1] / "public" / "shots"


def main(source, name):
    OUT.mkdir(exist_ok=True)
    picture = Image.open(source).convert("RGB")
    height = round(picture.height * 1600 / picture.width)
    picture.resize((1600, height), Image.LANCZOS).save(OUT / f"{name}.webp", quality=84, method=6)
    print(f'<figure class="shot"><img src="/shots/{name}.webp" width="1600" height="{height}" loading="lazy" alt=""><figcaption></figcaption></figure>'
          f"   ({(OUT / f'{name}.webp').stat().st_size // 1024} KB)")


if __name__ == "__main__":
    main(*sys.argv[1:3])

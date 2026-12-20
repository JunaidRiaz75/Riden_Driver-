#!/usr/bin/env python3
"""Build the Android adaptive-icon layers from the square driver artwork.

Android masks an adaptive icon to the centre 72/108 of each layer, and the
RIDEN artwork is full-bleed — the wordmark runs edge to edge. Handed to
flutter_launcher_icons directly it loses the R and the N on any round-mask
launcher, so the layers are derived instead of used as-is:

  foreground  the artwork inset to ~62% of the canvas, transparent around it,
              which keeps every pixel inside the safe zone
  background  a heavily blurred, slightly dimmed copy of the same artwork, so
              the colours continue outward from wherever the sharp layer ends
              and the inset has no visible square edge

A flat colour or a linear gradient cannot do that job here: the water ring runs
off the left and right edges, so the artwork's border colour varies from dark
navy at the corners to bright teal at the mid-edges.

Usage:  python3 scripts/build_adaptive_icon.py
Then:   dart run flutter_launcher_icons
"""

from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "assets" / "app_icon_padded.png"
OUT_DIR = ROOT / "assets" / "android"

SIZE = 1024
INNER = 560  # ~54.7% — leaves room for the launcher mask and icon shape
BLUR_RADIUS = 70
BACKGROUND_DIM = 0.82


def main() -> None:
    # Accept either PNG or JPG source
    source = SOURCE
    if not source.exists():
        jpg_source = ROOT / "assets" / "riden_water_icon_src.jpg"
        if jpg_source.exists():
            source = jpg_source
        else:
            raise FileNotFoundError(f"No icon source found at {SOURCE} or {jpg_source}")

    src = Image.open(source).convert("RGB")

    if src.size != (SIZE, SIZE):
        src = src.resize((SIZE, SIZE), Image.LANCZOS)

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    offset = (SIZE - INNER) // 2

    foreground = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    foreground.paste(src.resize((INNER, INNER), Image.LANCZOS), (offset, offset))
    foreground.save(OUT_DIR / "riden_adaptive_foreground.png")

    background = src.filter(ImageFilter.GaussianBlur(BLUR_RADIUS))
    background = ImageEnhance.Brightness(background).enhance(BACKGROUND_DIM)
    background.save(OUT_DIR / "riden_adaptive_background.png")

    print(f"foreground: artwork inset {offset}px ({INNER / SIZE:.1%} of canvas)")
    print(f"background: blurred fill, dimmed to {BACKGROUND_DIM:.0%}")


if __name__ == "__main__":
    main()

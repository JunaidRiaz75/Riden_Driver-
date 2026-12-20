"""
Creates a properly padded app icon from new_app_icon.jpg.
Android adaptive icons mask/crop the center ~66% of the foreground layer,
so we need to shrink the logo and add dark background padding around it.
"""
from PIL import Image
import os

# Paths
script_dir = os.path.dirname(os.path.abspath(__file__))
project_dir = os.path.dirname(script_dir)
src_path = os.path.join(project_dir, "assets", "new_app_icon.jpg")
out_path = os.path.join(project_dir, "assets", "app_icon_padded.png")

# Target size — flutter_launcher_icons expects at least 1024x1024
TARGET_SIZE = 1024

# How much of the target to fill with the logo (0.75 = 75%)
# Android safe zone is ~66%, iOS uses a squircle — 75% gives nice margin
LOGO_SCALE = 0.65

logo_size = int(TARGET_SIZE * LOGO_SCALE)

# Open source image
src = Image.open(src_path).convert("RGBA")

# Resize logo (high quality)
logo = src.resize((logo_size, logo_size), Image.LANCZOS)

# Create dark navy background matching the logo background color
bg_color = (10, 14, 25, 255)  # #0A0E19 — matches the logo's dark navy background
canvas = Image.new("RGBA", (TARGET_SIZE, TARGET_SIZE), bg_color)

# Center the logo on the canvas
offset = (TARGET_SIZE - logo_size) // 2
canvas.paste(logo, (offset, offset), logo)

# Save as PNG (lossless, supports transparency)
canvas.save(out_path, "PNG")
print(f"[OK] Saved padded icon to: {out_path}")
print(f"     Canvas: {TARGET_SIZE}x{TARGET_SIZE}px")
print(f"     Logo:   {logo_size}x{logo_size}px ({int(LOGO_SCALE*100)}% fill)")
print(f"     Offset: {offset}px on each side")

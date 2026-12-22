#!/usr/bin/env python3
"""Thalia's app icons from the approved original (Unison App Icons, Original Look v1.0, Thalia package:
AppIcon.appiconset/AppIcon.png, 1024 px, opaque). The figure is never redrawn; only the frame is adapted:

- iPhone/iPad: the original file unchanged (iOS applies its own mask).
- Mac: Apple's grid – the original scaled to an 824 px rounded square (radius 185) in 1024 with a soft shadow,
  then 16…512@2x.
- Watch: the round mask would cut off the flag tip and the step, so the whole square is scaled to 80 % and the
  backdrop carried outward and smoothed (the old presentation tile's edge disappears); figure and contact
  shadows stay as they are.

Usage: pip install numpy pillow scipy; python3 -I scripts/design/thalia_app_icons.py <AppIcon.png> <repo root>
"""
import shutil
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter, distance_transform_edt, binary_opening

src, root = sys.argv[1], sys.argv[2]
im = Image.open(src).convert('RGB')
assert im.size == (1024, 1024), im.size
app = f'{root}/App/Resources/Assets.xcassets/AppIcon.appiconset'
shutil.copyfile(src, f'{app}/AppIcon-1024.png')  # byte for byte

# Mac
S = 4
mask = Image.new('L', (1024 * S, 1024 * S), 0)
ImageDraw.Draw(mask).rounded_rectangle([100 * S, 100 * S, 924 * S - 1, 924 * S - 1], 185 * S, fill=255)
mask = mask.resize((1024, 1024), Image.LANCZOS)
shadow = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
shadow.putalpha(mask.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.32)))
shadow = shadow.transform((1024, 1024), Image.AFFINE, (1, 0, 0, 0, 1, -12))
layer = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
layer.paste(im.resize((824, 824), Image.LANCZOS), (100, 100))
layer.putalpha(mask)
mac = Image.alpha_composite(shadow, layer)
for pt in (16, 32, 128, 256, 512):
    for scale, suffix in ((1, ''), (2, '@2x')):
        mac.resize((pt * scale, pt * scale), Image.LANCZOS).save(f'{app}/mac-{pt}{suffix}.png')

# Watch
s = 0.80
n = round(1024 * s); off = (1024 - n) // 2
small = np.asarray(im.resize((n, n), Image.LANCZOS)).astype(np.float32)
pad = np.pad(small, ((off, 1024 - n - off), (off, 1024 - n - off), (0, 0)), mode='edge')
r, g, b = pad[..., 0], pad[..., 1], pad[..., 2]
fig = binary_opening((b > 75) | (g > 178), iterations=2)  # star, sparkles, flag, step
dist = distance_transform_edt(~fig)
bgm = (dist > 60).astype(np.float32)
num = np.stack([gaussian_filter(pad[..., c] * bgm, 70) for c in range(3)], -1)
den = gaussian_filter(bgm, 70)[..., None]
field = num / np.maximum(den, 1e-4)  # the backdrop alone, smoothed
inside = np.zeros((1024, 1024), bool); inside[off:off + n, off:off + n] = True
d_in = distance_transform_edt(inside)
w_fig = np.clip((dist - 40) / 240, 0, 1) ** 1.5
w_edge = np.clip(1 - d_in / 110, 0, 1)
w = (np.maximum(w_fig, w_edge) * np.clip((dist - 12) / 36, 0, 1))[..., None]
watch = np.clip(pad * (1 - w) + field * w + 0.5, 0, 255).astype(np.uint8)
Image.fromarray(watch).save(f'{root}/Watch/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png')

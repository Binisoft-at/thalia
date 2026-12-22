#!/usr/bin/env python3
# Usage: pip install numpy pillow scipy shapely; python3 scripts/design/thalia_buddy.py <out-dir>
# Then copy buddy-*.png (cropped) into the ThaliaBuddy* image sets. Its icon-/watch-/mac-1024.png and avatar.png are no
# longer used: the app icons and ThaliaAvatar come from the approved original (scripts/design/thalia_app_icons.py).
"""Thalia buddy renderer: a soft satin five-point star with a coral flag (Unison Buddy Design System v1.0,
Thalia character bible). Draws in a 1000-unit space, supersampled, shaded from a blurred height map
(top-left key light). Outputs the app icon, the Mac icon and transparent in-app poses."""
import math, sys, os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy.ndimage import gaussian_filter
from shapely.geometry import Polygon, Point, LineString
from shapely import affinity

OUT = sys.argv[1] if len(sys.argv) > 1 else "out"
os.makedirs(OUT, exist_ok=True)

def hexc(h):
    h = h.lstrip('#'); return np.array([int(h[i:i+2], 16) / 255 for i in (0, 2, 4)])

BODY, HI, LO, FACE = hexc('#F6C85C'), hexc('#FFE397'), hexc('#DB9F2A'), hexc('#17213B')
CORAL, CORAL_HI, CORAL_LO = hexc('#F08463'), hexc('#FFB096'), hexc('#C9593F')
POLE, POLE_HI, POLE_LO = hexc('#E9876A'), hexc('#FFB59C'), hexc('#B85A43')
STEP, STEP_HI, STEP_LO = hexc('#D9B78F'), hexc('#F1D8B6'), hexc('#AE8961')
LIGHT = np.array([-0.55, -0.7, 0.62]); LIGHT /= np.linalg.norm(LIGHT)


def star(cx, cy, R, k=0.56, tip=0.16, inner=0.13, rot=0.0):
    pts = []
    for i in range(10):
        a = math.radians(-90 + i * 36 + rot)
        r = R if i % 2 == 0 else R * k
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    p = Polygon(pts)
    p = p.buffer(-tip * R, resolution=48).buffer(tip * R, resolution=48)       # round tips
    p = p.buffer(inner * R, resolution=48).buffer(-inner * R, resolution=48)   # round inner corners
    return p


def capsule(x0, y0, x1, y1, w):
    return LineString([(x0, y0), (x1, y1)]).buffer(w / 2, resolution=32)


def ellipse(cx, cy, rx, ry, rot=0):
    e = affinity.scale(Point(cx, cy).buffer(1, resolution=64), rx, ry)
    return affinity.rotate(e, rot) if rot else e


class Canvas:
    def __init__(self, size, ss=2):
        self.n = size * ss; self.size = size; self.s = self.n / 1000
        self.rgb = np.zeros((self.n, self.n, 3)); self.a = np.zeros((self.n, self.n))

    def mask(self, geom):
        im = Image.new('L', (self.n, self.n), 0); d = ImageDraw.Draw(im)
        geoms = getattr(geom, 'geoms', [geom])
        for g in geoms:
            d.polygon([(x * self.s, y * self.s) for x, y in g.exterior.coords], fill=255)
            for hole in g.interiors:
                d.polygon([(x * self.s, y * self.s) for x, y in hole.coords], fill=0)
        return np.asarray(im, dtype=float) / 255

    def over(self, color, alpha):
        a = alpha[..., None]
        self.rgb = color * a + self.rgb * (1 - a)
        self.a = alpha + self.a * (1 - alpha)

    def flat(self, geom, color, alpha=1.0):
        m = self.mask(geom) * alpha
        self.over(np.broadcast_to(color, self.rgb.shape), m)

    def soft(self, geom, base, hi, lo, depth=0.06, gloss=0.25):
        """Pillow shading: normals from a blurred height map, lit from the top left."""
        m = self.mask(geom)
        minx, miny, maxx, maxy = geom.bounds
        span = max(maxx - minx, maxy - miny) * self.s
        sigma = max(1.5, depth * span)
        h = gaussian_filter(m, sigma)
        gy, gx = np.gradient(h)
        S = sigma * 2.2
        n = np.dstack([-gx * S, -gy * S, np.ones_like(h)])
        n /= np.linalg.norm(n, axis=2, keepdims=True)
        d = n @ LIGHT
        t = d - LIGHT[2]                      # 0 on a flat face
        col = np.where(t[..., None] > 0,
                       base + (hi - base) * np.clip(t * 2.4, 0, 1)[..., None],
                       base + (lo - base) * np.clip(-t * 1.6, 0, 1)[..., None])
        # broad volume: lighter top left, deeper bottom right
        yy, xx = np.mgrid[0:self.n, 0:self.n] / self.s
        g = ((xx - minx) / max(1, maxx - minx) * 0.45 + (yy - miny) / max(1, maxy - miny) * 0.55)
        g = np.clip(g, 0, 1)[..., None]
        col = col + (hi - base) * np.clip(0.42 - g, 0, 1) * 0.9 - (base - lo) * np.clip(g - 0.62, 0, 1) * 0.9
        # soft satin sheen near the upper left
        if gloss:
            cx, cy = minx + (maxx - minx) * 0.34, miny + (maxy - miny) * 0.27
            r = np.hypot(xx - cx, yy - cy) / max(1, (maxx - minx) * 0.34)
            col = col + gloss * 0.35 * np.clip(1 - r, 0, 1)[..., None] ** 2
        self.over(np.clip(col, 0, 1), m)

    def shadow(self, geom, opacity=0.25, blur=0.02, color=(0.36, 0.22, 0.03)):
        m = gaussian_filter(self.mask(geom), blur * self.n) * opacity
        self.over(np.array(color), m)

    def image(self):
        rgba = np.dstack([self.rgb, self.a])
        im = Image.fromarray((np.clip(rgba, 0, 1) * 255).astype(np.uint8), 'RGBA')
        # un-premultiply for transparent output
        arr = np.asarray(im).astype(float)
        a = arr[..., 3:4] / 255
        arr[..., :3] = np.where(a > 0, arr[..., :3] / np.maximum(a, 1e-6), 0)
        im = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), 'RGBA')
        return im.resize((self.size, self.size), Image.LANCZOS)


def face(c, cx, cy, R, mood='idle'):
    # body bbox height ≈ 1.9 R; eye line ≈ 0.36, mouth ≈ 0.49 of the visible front (character bible)
    ey, my = cy - 0.06 * R, cy + 0.16 * R
    dx = 0.19 * R
    if mood == 'rest':
        for sx in (-1, 1):
            arc = LineString([(cx + sx * dx + t * 0.075 * R, ey + 0.035 * R * (1 - (t / 1) ** 2) - 0.01 * R)
                              for t in np.linspace(-1, 1, 24)]).buffer(0.026 * R, resolution=16)
            c.flat(arc, FACE)
    else:
        for sx in (-1, 1):
            c.flat(capsule(cx + sx * dx, ey - 0.055 * R, cx + sx * dx, ey + 0.055 * R, 0.085 * R), FACE)
    w = 0.13 * R
    smile = LineString([(cx + t * w, my + 0.06 * R * (1 - t * t) - 0.02 * R) for t in np.linspace(-1, 1, 32)])
    c.flat(smile.buffer(0.03 * R, resolution=16), FACE)


def sparkles(c, cx, cy, R, color=hexc('#FFE9A8')):
    for ang, ln in ((-150, 0.20), (-125, 0.24), (-100, 0.18)):
        a = math.radians(ang)
        x0, y0 = cx + math.cos(a) * 1.12 * R, cy + math.sin(a) * 1.12 * R
        x1, y1 = cx + math.cos(a) * (1.12 + ln) * R, cy + math.sin(a) * (1.12 + ln) * R
        c.flat(capsule(x0, y0, x1, y1, 0.07 * R), color)


def buddy(c, cx, cy, R, pose='idle', step=True, limbs=True, flag=True, ground=True):
    body = star(cx, cy, R, rot=-4)
    foot_y = cy + 0.96 * R
    if ground:
        c.shadow(ellipse(cx + 0.05 * R, foot_y + 0.10 * R, 0.95 * R, 0.11 * R), opacity=0.28, blur=0.012)
    if step and limbs:
        st = Polygon([(cx + 0.18 * R, foot_y + 0.10 * R), (cx + 1.05 * R, foot_y + 0.10 * R),
                      (cx + 1.05 * R, foot_y - 0.14 * R), (cx + 0.18 * R, foot_y - 0.14 * R)])
        st = st.buffer(-0.06 * R).buffer(0.06 * R, resolution=24)
        c.soft(st, STEP, STEP_HI, STEP_LO, depth=0.05, gloss=0.1)
    if limbs:
        # short feet tucked under the two lower tips: left on the ground, right on the step
        c.soft(ellipse(cx - 0.50 * R, foot_y - 0.04 * R, 0.25 * R, 0.14 * R, -6), BODY, HI, LO, depth=0.12, gloss=0.1)
        ry = foot_y - (0.24 * R if step else 0.0)
        c.soft(ellipse(cx + 0.56 * R, ry - 0.02 * R, 0.24 * R, 0.13 * R, 4), BODY, HI, LO, depth=0.12, gloss=0.1)
        # little legs into the body
        c.soft(capsule(cx - 0.46 * R, foot_y - 0.10 * R, cx - 0.40 * R, cy + 0.62 * R, 0.20 * R), BODY, HI, LO, depth=0.12, gloss=0.05)
        c.soft(capsule(cx + 0.52 * R, ry - 0.08 * R, cx + 0.42 * R, cy + 0.62 * R, 0.20 * R), BODY, HI, LO, depth=0.12, gloss=0.05)
    if flag and limbs:
        raised = pose == 'cheer'
        lowered = pose == 'rest'
        hx, hy = cx + 0.80 * R, cy + (0.06 * R if not raised else -0.22 * R)
        if lowered:
            hy = cy + 0.30 * R
        top = (hx + (0.05 * R if not lowered else 0.32 * R), hy - (1.02 * R if not lowered else 0.80 * R))
        bot = (hx - (0.02 * R if not lowered else 0.08 * R), hy + 0.40 * R)
        pole = capsule(bot[0], bot[1], top[0], top[1], 0.075 * R)
        # cloth to the right of the pole top, gently waved
        px, py = top
        dirx, diry = (top[0] - bot[0]), (top[1] - bot[1]); L = math.hypot(dirx, diry); dirx, diry = dirx / L, diry / L
        nx, ny = -diry, dirx
        if nx < 0: nx, ny = -nx, -ny
        pts = []
        for t in np.linspace(0, 1, 30):
            wave = 0.06 * R * math.sin(t * math.pi * 1.6)
            pts.append((px + nx * t * 0.58 * R - dirx * (0.03 * R), py + ny * t * 0.58 * R - diry * 0.03 * R + wave))
        for t in np.linspace(1, 0, 30):
            wave = 0.06 * R * math.sin(t * math.pi * 1.6)
            pts.append((px + nx * t * 0.54 * R - dirx * 0.40 * R + 0.02 * R, py + ny * t * 0.54 * R - diry * 0.40 * R + wave))
        cloth = Polygon(pts).buffer(0.03 * R, resolution=16)
        c.soft(cloth, CORAL, CORAL_HI, CORAL_LO, depth=0.08, gloss=0.1)
        c.soft(pole, POLE, POLE_HI, POLE_LO, depth=0.3, gloss=0.05)
    c.shadow(body, opacity=0.18, blur=0.006)
    c.soft(body, BODY, HI, LO, depth=0.075, gloss=0.3)
    face(c, cx - 0.02 * R, cy + 0.02 * R, R, 'rest' if pose == 'rest' else 'idle')
    if limbs:
        # left mitten on the hip, in front of the body edge
        c.shadow(ellipse(cx - 0.66 * R, cy + 0.36 * R, 0.17 * R, 0.16 * R), opacity=0.16, blur=0.008)
        c.soft(ellipse(cx - 0.70 * R, cy + 0.31 * R, 0.165 * R, 0.155 * R), BODY, HI, LO, depth=0.12, gloss=0.15)
    if flag and limbs:
        c.shadow(ellipse(hx - 0.02 * R, hy + 0.13 * R, 0.17 * R, 0.16 * R), opacity=0.16, blur=0.008)
        c.soft(ellipse(hx, hy + 0.08 * R, 0.165 * R, 0.16 * R), BODY, HI, LO, depth=0.12, gloss=0.15)
    if pose == 'cheer':
        sparkles(c, cx, cy, R)


def icon(size=1024, watch=False):
    c = Canvas(size, ss=2)
    yy, xx = np.mgrid[0:c.n, 0:c.n] / c.n
    t = np.clip((xx * 0.45 + yy * 0.55), 0, 1)[..., None]
    top, mid, bot = hexc('#E3AE48'), hexc('#C8922A'), hexc('#A8720F')
    bg = np.where(t < 0.5, top + (mid - top) * (t / 0.5), mid + (bot - mid) * ((t - 0.5) / 0.5))
    c.rgb = bg; c.a = np.ones((c.n, c.n))
    if watch:   # round mask: everything inside the circle
        sparkles(c, 470, 470, 240, color=hexc('#FFE08A'))
        buddy(c, 470, 470, 240, pose='idle', step=True)
    else:
        sparkles(c, 462, 462, 298, color=hexc('#FFE08A'))
        buddy(c, 462, 462, 298, pose='idle', step=True)
    return c.image().convert('RGB')


def mac_icon(base):
    S = 1024; inner = 824; off = (S - inner) // 2
    canvas = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    m = Image.new('L', (inner * 4, inner * 4), 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, inner * 4 - 1, inner * 4 - 1], radius=int(0.225 * inner * 4), fill=255)
    m = m.resize((inner, inner), Image.LANCZOS)
    sh = Image.new('L', (S, S), 0); sh.paste(m, (off, off + 12))
    sh = sh.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.32))
    canvas.paste(Image.new('RGBA', (S, S), (0, 0, 0, 255)), (0, 0), sh)
    art = base.resize((inner, inner), Image.LANCZOS).convert('RGBA'); art.putalpha(m)
    canvas.alpha_composite(art, (off, off))
    return canvas


if __name__ == '__main__':
    ic = icon(1024); ic.save(f'{OUT}/icon-1024.png')
    icon(1024, watch=True).save(f'{OUT}/watch-1024.png')
    mac = mac_icon(ic); mac.save(f'{OUT}/mac-1024.png')
    for pose in ('idle', 'cheer', 'rest'):
        c = Canvas(600, ss=2)
        buddy(c, 440, 520, 300, pose=pose)
        c.image().save(f'{OUT}/buddy-{pose}.png')
    c = Canvas(256, ss=3)
    buddy(c, 500, 520, 420, limbs=False, flag=False, step=False, ground=False)
    c.image().save(f'{OUT}/avatar.png')
    print('ok')

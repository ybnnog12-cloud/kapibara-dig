"""Bakes every terrain and ground texture of Kapibara Dig as PNG files.

Run with any Python 3 that has numpy (Blender's bundled one works):
    ~/.local/opt/blender/blender-5.3.1-linux-x64/5.3/python/bin/python3.13 tools/textures/bake_textures.py assets/textures

Outputs
    terrain_albedo.png  columns = tile id (Content.T order), rows = 4 variants, 64x64 each.
                        RGB = colour (sRGB), A = 1 - glow (lava, embers).
    terrain_normal.png  same layout. RGB = tangent-space normal (OpenGL, green up), A = roughness.
    lawn_albedo.png / lawn_normal.png  512x512 seamless lawn covering 2 m for the garden ground.

Every texture is seamless (periodic noise and wrapped Voronoi), hand-tuned per material,
seamless (no block edges): the terrain is a smooth surface textured triplanar in world space.
"""
import os
import sys
import zlib
import struct
import numpy as np

N = 256
PX = N / 128.0   # recipes were tuned in 128 px tiles: pixel sizes scale with this
VARIANTS = 4
# Content.T enum order
AIR, MUD, CLAY, ROOTS, GRAVEL, SANDSTONE, LIMESTONE, WETROCK, BASALT, CRUST, POCKET, BORDER, PLUG, PACKED, GRASS, PEBBLE, DEEP = range(17)
TILE_COUNT = 17


# ---------------------------------------------------------------- png

def write_png(path, rgba):
    """rgba: uint8 array (h, w, 4)."""
    h, w, _ = rgba.shape
    raw = b"".join(b"\x00" + rgba[y].tobytes() for y in range(h))
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


# ---------------------------------------------------------------- noise

def hexcol(s):
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4)])


def smooth(t):
    return t * t * (3.0 - 2.0 * t)


def sstep(a, b, x):
    return smooth(np.clip((x - a) / (b - a), 0.0, 1.0))


def vnoise(n, cells, rng):
    g = rng.random((cells, cells))
    t = np.arange(n) / n * cells
    i0 = np.floor(t).astype(int) % cells
    f = smooth(t - np.floor(t))
    i1 = (i0 + 1) % cells
    a = g[np.ix_(i0, i0)]
    b = g[np.ix_(i0, i1)]
    c = g[np.ix_(i1, i0)]
    d = g[np.ix_(i1, i1)]
    fx = f[None, :]
    fy = f[:, None]
    return (a * (1 - fx) + b * fx) * (1 - fy) + (c * (1 - fx) + d * fx) * fy


def fbm(n, cells, octaves, rng, gain=0.5):
    out = np.zeros((n, n))
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        out += amp * vnoise(n, cells * (2 ** o), rng)
        tot += amp
        amp *= gain
    return out / tot


def voronoi(n, count, rng, jitter=1.0, grid=False):
    """Wrapped Voronoi. Returns f1, f2 (pixel distances) and the nearest cell id."""
    if grid:
        k = int(round(np.sqrt(count)))
        gx, gy = np.meshgrid(np.arange(k), np.arange(k))
        pts = (np.stack([gx.ravel(), gy.ravel()], 1) + 0.5 + (rng.random((k * k, 2)) - 0.5) * jitter) * (n / k)
        # stagger every other row for a hexagonal look
        pts[:, 0] += (gy.ravel() % 2) * (n / k) * 0.5
        pts %= n
    else:
        pts = rng.random((count, 2)) * n
    ys, xs = np.mgrid[0:n, 0:n]
    dx = np.abs(xs[..., None] - pts[None, None, :, 0])
    dy = np.abs(ys[..., None] - pts[None, None, :, 1])
    dx = np.minimum(dx, n - dx)
    dy = np.minimum(dy, n - dy)
    d = np.sqrt(dx * dx + dy * dy)
    order = np.argsort(d, axis=2)
    f1 = np.take_along_axis(d, order[..., :1], 2)[..., 0]
    f2 = np.take_along_axis(d, order[..., 1:2], 2)[..., 0]
    return f1, f2, order[..., 0]


def ramp(v, stops):
    """Colour ramp: stops = [(pos, '#rrggbb'), ...]."""
    v = np.clip(v, 0, 1)
    out = np.zeros(v.shape + (3,))
    for (p0, c0), (p1, c1) in zip(stops[:-1], stops[1:]):
        m = (v >= p0) & (v <= p1)
        t = ((v - p0) / max(p1 - p0, 1e-6))[..., None]
        out[m] = (hexcol(c0) * (1 - t) + hexcol(c1) * t)[m]
    out[v < stops[0][0]] = hexcol(stops[0][1])
    out[v > stops[-1][0]] = hexcol(stops[-1][1])
    return out


def mix(a, b, t):
    t = np.asarray(t)
    if t.ndim == 2:
        t = t[..., None]
    return a * (1 - t) + b * t


def norm01(a):
    lo, hi = a.min(), a.max()
    return (a - lo) / max(hi - lo, 1e-6)


def disk(n, cx, cy, rx, ry, rot=0.0):
    """Soft elliptical dome (0..1) centred at cx, cy (wrapped)."""
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    dx = (xs - cx + n / 2) % n - n / 2
    dy = (ys - cy + n / 2) % n - n / 2
    c, s = np.cos(rot), np.sin(rot)
    u = (dx * c + dy * s) / rx
    w = (-dx * s + dy * c) / ry
    r = np.sqrt(u * u + w * w)
    return np.sqrt(np.clip(1 - r * r, 0, 1))


class Tile:
    def __init__(self, n=N):
        self.n = n
        self.col = np.zeros((n, n, 3))
        self.h = np.zeros((n, n))
        self.rough = np.ones((n, n)) * 0.9
        self.glow = np.zeros((n, n))
        self.bump = 3.0


# ---------------------------------------------------------------- materials

def soil(t, rng, dark, mid, light, clods=18):
    n = t.n
    base = fbm(n, 4, 4, rng)
    f1, f2, _ = voronoi(n, clods, rng)
    edge = sstep(0.0, 5.0 * PX, f2 - f1)
    t.h = base * 0.85 + edge * 0.15
    t.col = ramp(base * 0.92 + edge * 0.08 + (fbm(n, 16, 2, rng) - 0.5) * 0.25, [(0.0, dark), (0.55, mid), (1.0, light)])
    t.col *= (0.96 + 0.04 * edge)[..., None]


def pebbles(t, rng, count, rmin, rmax, colors):
    n = t.n
    for _ in range(count):
        cx, cy = rng.random(2) * n
        r = rng.uniform(rmin, rmax) * PX
        d = disk(n, cx, cy, r, r * rng.uniform(0.6, 0.95), rng.random() * np.pi)
        m = d > 0
        c = hexcol(colors[rng.integers(len(colors))]) * rng.uniform(0.85, 1.1)
        shade = (0.75 + 0.35 * d)[..., None]
        t.col = np.where(m[..., None], c * shade, t.col)
        t.h = np.maximum(t.h, 0.55 + d * 0.45)
        t.rough = np.where(m, 0.6, t.rough)


def mud(t, rng, v):
    soil(t, rng, "#3f2a18", "#6b4a2e", "#8f6a45")
    pebbles(t, rng, 3 + v, 1.5, 3.2, ["#8d877d", "#a49b8c", "#6e675d"])
    # a few pale root hairs
    root_lines(t, rng, 1, "#a07e57", 0.8)
    t.bump = 3.5


def root_lines(t, rng, count, color, width):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    for _ in range(count):
        y0 = rng.random() * n
        k = rng.integers(1, 3)
        amp = rng.uniform(2, 6) * PX
        ph = rng.random() * np.pi * 2
        yc = y0 + amp * np.sin(xs / n * np.pi * 2 * k + ph) + 2.0 * PX * np.sin(xs / n * np.pi * 2 * 3 + ph * 2)
        d = np.abs((ys - yc + n / 2) % n - n / 2)
        wv = width * PX * (0.8 + 0.4 * np.sin(xs / n * np.pi * 2 * 2 + ph))
        tube = np.sqrt(np.clip(1 - (d / wv) ** 2, 0, 1))
        m = tube > 0
        c = hexcol(color)
        t.col = np.where(m[..., None], c * (0.65 + 0.45 * tube)[..., None], t.col)
        t.h = np.maximum(t.h, 0.5 + 0.5 * tube)
        t.rough = np.where(m, 0.7, t.rough)


def clay(t, rng, v):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    warp = fbm(n, 4, 3, rng)
    bands = 0.5 + 0.5 * np.sin((ys / n) * np.pi * 2 * 4 + warp * 5.0)
    base = fbm(n, 6, 4, rng)
    t.col = ramp(bands * 0.45 + base * 0.55, [(0.0, "#7f3a24"), (0.5, "#a9583a"), (1.0, "#c97a55")])
    f1, f2, _ = voronoi(n, 9, rng)
    crack = (1 - sstep(0.0, 1.3 * PX, f2 - f1)) * sstep(0.45, 0.7, fbm(n, 4, 2, rng))
    t.col *= (1 - 0.3 * crack)[..., None]
    t.h = base * 0.6 + bands * 0.2 - crack * 0.2 + 0.3
    t.rough = 0.75 - bands * 0.1
    t.bump = 3.0


def roots(t, rng, v):
    soil(t, rng, "#2e1f14", "#4f3624", "#6c4b33", clods=14)
    root_lines(t, rng, 3 + v % 2, "#b08655", 2.6)
    root_lines(t, rng, 2, "#8a6640", 1.4)
    t.bump = 4.5


def gravel(t, rng, v):
    n = t.n
    f1, f2, cid = voronoi(n, 150, rng)
    r = (f1 + f2) * 0.5
    dome = np.sqrt(np.clip(1 - (f1 / np.maximum(r * 0.9, 1e-3)) ** 2, 0, 1))
    gap = sstep(0.0, 1.6 * PX, f2 - f1)
    palette = np.array([hexcol(c) for c in ["#8e8a82", "#a7a197", "#6f6b64", "#7d6e5e", "#9a8f80", "#5c5955"]])
    pick = (cid * 7 + v) % len(palette)
    tint = palette[pick] * (0.9 + 0.2 * rng.random(150))[cid][..., None]
    shade = (0.78 + 0.25 * dome)[..., None]
    grit = (fbm(n, 16, 2, rng) - 0.5) * 0.12
    soil = ramp(fbm(n, 8, 3, rng), [(0.0, "#5a4a3b"), (1.0, "#76624d")])
    stone = tint * shade + grit[..., None]
    keep = sstep(0.35, 0.65, fbm(n, 5, 2, rng))            # patches of bare soil between pebbles
    t.col = mix(soil, stone, (gap * sstep(0.15, 0.45, dome) * (0.35 + 0.65 * keep))[..., None])
    t.h = dome * gap * 0.6 * (0.4 + 0.6 * keep)
    t.rough = 0.6 + 0.3 * (1 - gap)
    t.bump = 1.6


def sandstone(t, rng, v):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    warp = fbm(n, 2, 3, rng)
    layer = (ys / n * 5 + warp * 1.5) % 1.0
    step = sstep(0.0, 0.12, layer) * (1 - sstep(0.88, 1.0, layer))
    speck = fbm(n, 32, 2, rng)
    t.col = ramp(layer * 0.5 + speck * 0.5, [(0.0, "#a47a45"), (0.5, "#c69a5e"), (1.0, "#dcb67b")])
    t.col *= (0.9 + 0.1 * step)[..., None]
    t.col += ((speck > 0.72) * 0.06)[..., None]
    t.h = step * 0.3 + speck * 0.5 + layer * 0.1
    t.rough = 0.95
    t.bump = 3.5


def spiral(t, cx, cy, size, color):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    dx = (xs - cx + n / 2) % n - n / 2
    dy = (ys - cy + n / 2) % n - n / 2
    r = np.sqrt(dx * dx + dy * dy)
    a = np.arctan2(dy, dx)
    inside = r < size
    arm = np.abs(((r / size * 3.2 - a / (2 * np.pi)) % 1.0) - 0.5)
    ridge = sstep(0.32, 0.5, arm) * inside
    shell = disk(n, cx, cy, size, size) * inside
    c = hexcol(color)
    t.col = np.where(inside[..., None], mix(t.col, c * (0.7 + 0.4 * ridge)[..., None], 0.85), t.col)
    t.h = np.where(inside, 0.55 + shell * 0.25 + ridge * 0.2, t.h)


def limestone(t, rng, v):
    n = t.n
    base = fbm(n, 4, 5, rng)
    pores = fbm(n, 24, 2, rng)
    t.col = ramp(base, [(0.0, "#a49c88"), (0.5, "#c2bba7"), (1.0, "#dcd6c4")])
    t.col *= (1 - 0.25 * sstep(0.68, 0.8, pores))[..., None]
    t.h = base * 0.7 - sstep(0.68, 0.8, pores) * 0.3 + 0.3
    if v == 1:
        spiral(t, n * 0.5, n * 0.5, n * 0.3, "#8c8066")
    elif v == 3:
        spiral(t, n * 0.3, n * 0.65, n * 0.16, "#968a70")
        spiral(t, n * 0.72, n * 0.28, n * 0.11, "#968a70")
    t.rough = 0.85
    t.bump = 3.0


def wetrock(t, rng, v):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    f1, f2, cid = voronoi(n, 7, rng)
    crack = 1 - sstep(0.0, 1.6 * PX, f2 - f1)
    base = fbm(n, 4, 4, rng)
    t.col = ramp(base, [(0.0, "#2a3743"), (0.5, "#3e5061"), (1.0, "#577085")])
    streak = sstep(0.55, 0.9, fbm(n, 8, 2, rng) * 0.4 + (0.5 + 0.5 * np.sin(xs / n * np.pi * 2 * 6 + base * 4)) * 0.6)
    t.col = mix(t.col, hexcol("#7fa6c4"), streak * 0.35)
    t.col *= (1 - 0.35 * crack)[..., None]
    t.h = base * 0.7 + 0.3 - crack * 0.4
    t.rough = 0.25 + 0.3 * (1 - streak)
    t.bump = 3.5


def basalt(t, rng, v, deep=False):
    n = t.n
    f1, f2, cid = voronoi(n, 9, rng, jitter=0.35, grid=True)
    crack = 1 - sstep(0.0, 1.8 * PX, f2 - f1)
    base = fbm(n, 8, 3, rng)
    face = 0.85 + 0.3 * rng.random(100)[cid % 100]
    lo, hi = ("#1a1416", "#3a3034") if deep else ("#252123", "#4a4245")
    t.col = ramp(base, [(0.0, lo), (1.0, hi)]) * face[..., None]
    t.col *= (1 - 0.7 * crack)[..., None]
    t.h = (1 - crack) * (0.7 + 0.3 * base)
    ember = crack * sstep(0.62, 0.75, fbm(n, 4, 2, rng))
    if v % 2 == 0 or deep:
        t.col = mix(t.col, hexcol("#ff7a2a"), ember)
        t.glow = ember * (0.9 if deep else 0.7)
    t.rough = 0.7
    t.bump = 4.0


def crust(t, rng, v):
    n = t.n
    base = fbm(n, 4, 5, rng)
    vein = 1 - sstep(0.0, 0.05, np.abs(fbm(n, 3, 4, rng) - 0.5))
    vein2 = 1 - sstep(0.0, 0.035, np.abs(fbm(n, 5, 3, rng) - 0.5))
    hot = np.clip(vein + vein2 * 0.7, 0, 1)
    t.col = ramp(base, [(0.0, "#3a1a10"), (1.0, "#6a3018")])
    t.col = mix(t.col, ramp(hot, [(0.0, "#ff6a1a"), (1.0, "#ffd36a")]), hot)
    t.glow = hot
    t.h = base * 0.8 - hot * 0.3 + 0.2
    t.rough = 0.8
    t.bump = 3.0


def pocket(t, rng, v):
    n = t.n
    base = fbm(n, 5, 4, rng)
    t.col = ramp(base, [(0.0, "#454a59"), (0.5, "#5b6274"), (1.0, "#7a8396")])
    damp = sstep(0.5, 0.7, fbm(n, 4, 3, rng))
    t.col = mix(t.col, hexcol("#3d5c80"), damp * 0.5)
    t.h = base
    t.rough = 0.6 - damp * 0.4
    for _ in range(7):
        cx, cy = rng.random(2) * n
        d = disk(n, cx, cy, 1.8 * PX, 2.4 * PX)
        t.col = mix(t.col, hexcol("#bfe0ff"), d * 0.8)
        t.h = np.maximum(t.h, 0.5 + d * 0.5)
        t.rough = np.where(d > 0, 0.1, t.rough)
    t.bump = 3.0


def border(t, rng, v):
    n = t.n
    f1, f2, cid = voronoi(n, 10, rng)
    crack = 1 - sstep(0.0, 1.5 * PX, f2 - f1)
    base = fbm(n, 4, 4, rng)
    t.col = ramp(base, [(0.0, "#141011"), (1.0, "#2e2724")]) * (1 - 0.5 * crack)[..., None]
    t.h = base * (1 - crack)
    t.rough = 0.9
    t.bump = 3.0


def plug(t, rng, v):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    base = fbm(n, 6, 3, rng)
    t.col = ramp(base, [(0.0, "#94583a"), (1.0, "#c98a62")])
    r = np.sqrt((xs - n / 2 + 0.5) ** 2 + (ys - n / 2 + 0.5) ** 2)
    ring = np.exp(-((r - n * 0.36) / (2.0 * PX)) ** 2)
    t.col *= (1 - 0.35 * ring)[..., None]
    t.h = base * 0.4 + 0.5 - ring * 0.3
    for _ in range(3):
        cx, cy = n / 2 + (rng.random(2) - 0.5) * n * 0.35
        d = disk(n, cx, cy, 5 * PX, 4 * PX)
        t.h -= d * 0.25
        t.col *= (1 - 0.15 * d)[..., None]
    t.rough = 0.8
    t.bump = 3.5


def lawn(t, rng, v, blades=900, flowers=True):
    n = t.n
    s = n / 64.0
    base = fbm(n, 4, 4, rng)
    t.col = ramp(base, [(0.0, "#2f5a22"), (0.5, "#3f7230"), (1.0, "#4f8a3a")])
    t.h = base * 0.3
    pal = [hexcol(c) for c in ["#4f8a3a", "#5c9a44", "#6aa84e", "#7cba5a", "#8cc865", "#3e7a2e"]]
    count = int(blades * s * s)
    # clumps of lighter and darker lawn so it does not read as uniform noise
    clump = fbm(n, 6, 3, rng)
    t.col *= (0.85 + 0.3 * clump)[..., None]
    for _ in range(count):
        x0, y0 = rng.random(2) * n
        length = rng.uniform(2, 4.5) * s
        ang = rng.uniform(0, np.pi * 2)
        c = pal[rng.integers(len(pal))]
        steps = int(length * 1.5) + 1
        for i in range(steps):
            k = i / max(steps - 1, 1)
            x = int(x0 + np.cos(ang) * length * k) % n
            y = int(y0 + np.sin(ang) * length * k) % n
            t.col[y, x] = t.col[y, x] * 0.45 + c * (0.65 + 0.4 * k) * 0.55
            t.h[y, x] = max(t.h[y, x], 0.3 + 0.7 * k)
    if flowers:
        for _ in range(int(rng.integers(0, 3) * s)):
            cx, cy = rng.random(2) * n
            fc = hexcol(["#f6d14a", "#f4f1e6", "#f29ac0"][rng.integers(3)])
            for dx, dy in ((0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)):
                t.col[int(cy + dy) % n, int(cx + dx) % n] = fc if (dx or dy) else hexcol("#e8b030")
                t.h[int(cy + dy) % n, int(cx + dx) % n] = 0.9
    t.rough = np.full((n, n), 0.85)
    t.bump = 2.5


def grass_side(t, rng, v):
    n = t.n
    mud(t, rng, v)
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    edge = (10 + fbm(n, 6, 2, rng)[0] * 10) * PX   # fringe depth per column (periodic in x)
    blade = (np.sin(xs[0] * 1.7 / PX + rng.random() * 6) * 0.5 + 0.5) * 5 * PX
    depth = (edge + blade)[None, :]
    g = ys < depth
    lawn_t = Tile(n)
    lawn(lawn_t, rng, v, blades=500, flowers=False)
    k = (ys / np.maximum(depth, 1))
    t.col = np.where(g[..., None], lawn_t.col * (1.05 - 0.35 * k)[..., None], t.col)
    shadow = sstep(0.0, 4.0 * PX, ys - depth) * 0.35 + 0.65
    t.col = np.where(g[..., None], t.col, t.col * shadow[..., None])
    t.h = np.where(g, 0.75 + lawn_t.h * 0.25, t.h * 0.8)
    t.rough = np.where(g, 0.85, t.rough)


def pebble(t, rng, v):
    soil(t, rng, "#3f2a18", "#6b4a2e", "#8f6a45")
    n = t.n
    cx, cy = n * (0.45 + 0.1 * (v % 2)), n * (0.5 + 0.08 * (v // 2))
    d = disk(n, cx, cy, n * 0.34, n * 0.26, 0.3 * v)
    m = d > 0
    stone = ramp(fbm(n, 6, 3, rng), [(0.0, "#6e675d"), (0.5, "#8d877d"), (1.0, "#aaa398")])
    t.col = np.where(m[..., None], stone * (0.6 + 0.5 * d)[..., None], t.col * (1 - 0.3 * disk(n, cx + 3, cy + 4, n * 0.36, n * 0.28, 0.3 * v))[..., None])
    t.h = np.where(m, 0.45 + d * 0.55, t.h * 0.5)
    t.rough = np.where(m, 0.55, t.rough)
    pebbles(t, rng, 2, 1.5, 2.5, ["#8d877d", "#6e675d"])
    t.bump = 4.0


RECIPES = {MUD: mud, CLAY: clay, ROOTS: roots, GRAVEL: gravel, SANDSTONE: sandstone, LIMESTONE: limestone,
           WETROCK: wetrock, BASALT: basalt, CRUST: crust, POCKET: pocket, BORDER: border, PLUG: plug,
           PACKED: lawn, GRASS: grass_side, PEBBLE: pebble, DEEP: lambda t, r, v: basalt(t, r, v, True)}


# ---------------------------------------------------------------- finishing

def bevel(t, width=3.5, depth=0.25, dark=0.2):
    n = t.n
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    e = np.minimum(np.minimum(xs, ys), np.minimum(n - 1 - xs, n - 1 - ys))
    b = sstep(0.0, width, e)
    t.h = t.h * (1 - depth) + b * depth * 1.0 - (1 - b) * depth
    t.col = t.col * (1 - dark * (1 - b))[..., None]


def normals(h, strength):
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5
    nx = -dx * strength
    ny = dy * strength          # OpenGL convention: green points up the image
    nz = np.ones_like(h)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    return np.stack([nx / ln, ny / ln, nz / ln], -1)


def to_rgba(rgb, a):
    out = np.concatenate([np.clip(rgb, 0, 1), np.clip(a, 0, 1)[..., None]], -1)
    return (out * 255 + 0.5).astype(np.uint8)


def bake_tile(tid, v, n=N, edge=False):
    t = Tile(n)
    rng = np.random.default_rng(tid * 1009 + v * 131 + 7)
    RECIPES[tid](t, rng, v)
    grit = fbm(n, 48, 2, rng) - 0.5
    crumbs = sstep(0.78, 0.9, fbm(n, 64, 1, rng))
    t.col = t.col * (1.0 + grit * 0.16)[..., None] * (1.0 - crumbs * 0.12)[..., None]
    t.h = t.h + grit * 0.08 + crumbs * 0.05
    if np.isscalar(t.rough) or np.ndim(t.rough) == 0:
        t.rough = np.full((n, n), float(t.rough))
    if edge:
        bevel(t)
    albedo = to_rgba(t.col, 1 - t.glow)
    nm = normals(t.h, t.bump * n / 64.0 * 1.1)
    normal = to_rgba(nm * 0.5 + 0.5, t.rough)
    return albedo, normal


def main(out_dir):
    os.makedirs(out_dir, exist_ok=True)
    alb = np.zeros((VARIANTS * N, TILE_COUNT * N, 4), np.uint8)
    nrm = np.zeros_like(alb)
    nrm[..., :] = (128, 128, 255, 230)
    for tid in range(1, TILE_COUNT):
        for v in range(VARIANTS):
            a, nm = bake_tile(tid, v)
            alb[v * N:(v + 1) * N, tid * N:(tid + 1) * N] = a
            nrm[v * N:(v + 1) * N, tid * N:(tid + 1) * N] = nm
    write_png(os.path.join(out_dir, "terrain_albedo.png"), alb)
    write_png(os.path.join(out_dir, "terrain_normal.png"), nrm)
    # garden lawn: seamless, 512 px for 2 m, no block bevel
    t = Tile(512)
    rng = np.random.default_rng(4242)
    lawn(t, rng, 0, blades=1100)
    write_png(os.path.join(out_dir, "lawn_albedo.png"), to_rgba(t.col, np.ones((512, 512))))
    write_png(os.path.join(out_dir, "lawn_normal.png"), to_rgba(normals(t.h, 1.5) * 0.5 + 0.5, t.rough))
    print("TEXTURES DONE", alb.shape)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/textures")

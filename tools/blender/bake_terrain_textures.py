"""Terrain textures v3, baked in Blender.

    blender -b --factory-startup -P tools/blender/bake_terrain_textures.py -- assets/textures 512

Every material is built from Blender's procedural fields (4D fBm, ridged multifractal, Voronoi F1 /
cell colour / distance-to-edge) evaluated on a torus, so all tiles repeat without seams. From the
fields each material gets a real height map; normals, cavity shading and roughness come from it.
Output keeps the game's atlas layout: one column per tile, one row per variant.
  terrain_albedo.png  RGB albedo, A = 1 - glow
  terrain_normal.png  RG normal (tangent space), B = 1, A = roughness
  lawn_albedo.png / lawn_normal.png  (garden lawn, 2 m per tile)
"""
import os
import sys
import zlib
import struct
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from bake_fields import FieldBaker  # noqa: E402

argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
OUT = argv[0] if argv else "assets/textures"
N = int(argv[1]) if len(argv) > 1 else 512
ONLY = [int(x) for x in argv[2].split(",")] if len(argv) > 2 else None
TILE_COUNT = 17
VARIANTS = 4

(AIR, MUD, CLAY, ROOTS, GRAVEL, SANDSTONE, LIMESTONE, WETROCK, BASALT, CRUST, POCKET,
 BORDER, PLUG, PACKED, GRASS, PEBBLE, DEEP) = range(17)

COMMON = {
    "n2": ("fbm", 2, {}), "n5": ("fbm", 5, {}), "n12": ("fbm", 12, {"detail": 6}),
    "n30": ("fbm", 30, {"detail": 3}), "d6": ("fbm", 6, {"dist": 1.4}), "r3": ("ridge", 3, {"detail": 6}),
    "r7": ("ridge", 7, {"detail": 5}), "v5": ("vor", 5, {}), "c5": ("cell", 5, {}),
    "e5": ("edge", 5, {}), "v12": ("vor", 12, {}), "c12": ("cell", 12, {}),
    "e12": ("edge", 12, {}), "v28": ("vor", 28, {}), "c28": ("cell", 28, {}), "e28": ("edge", 28, {}),
}
EXTRA = {
    BASALT: {"hx": ("edge", 4, {"rand": 0.25}), "hc": ("cell", 4, {"rand": 0.25}), "hv": ("vor", 4, {"rand": 0.25})},
    CRUST: {"ce": ("edge", 3, {"rand": 0.8}), "cc": ("cell", 3, {"rand": 0.8}), "cr": ("ridge", 9, {"detail": 4})},
}


def hexc(s):
    s = s.lstrip("#")
    return np.array([int(s[i:i + 2], 16) / 255.0 for i in (0, 2, 4)], np.float32)


def ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def ramp(x, stops):
    """stops: [(pos, '#hex'), ...] -> (n, n, 3)"""
    pos = np.array([p for p, _ in stops], np.float32)
    cols = np.stack([hexc(c) for _, c in stops])
    out = np.empty(x.shape + (3,), np.float32)
    for ch in range(3):
        out[..., ch] = np.interp(x, pos, cols[:, ch])
    return out


def mix(a, b, t):
    t = t[..., None] if np.ndim(t) == 2 and np.ndim(a) == 3 else t
    return a + (b - a) * t


def blur(a, r):
    """Periodic box blur (3 passes ~ gaussian)."""
    for _ in range(3):
        acc = np.zeros_like(a)
        for d in range(-r, r + 1):
            acc += np.roll(a, d, 0)
        a = acc / (2 * r + 1)
        acc = np.zeros_like(a)
        for d in range(-r, r + 1):
            acc += np.roll(a, d, 1)
        a = acc / (2 * r + 1)
    return a


def norm(a):
    lo, hi = np.percentile(a, 1), np.percentile(a, 99)
    return np.clip((a - lo) / max(hi - lo, 1e-6), 0.0, 1.0)


def stones(v, c, cover, keep=0.0):
    """Rounded pebbles from Voronoi F1 (radius = the F1 quantile `cover`): dome height, mask."""
    inside = (c >= keep).astype(np.float32)
    d = np.clip(v / np.percentile(v, cover * 100.0), 0.0, 1.0)
    dome = np.sqrt(np.clip(1.0 - d * d, 0.0, 1.0)) * inside
    mask = ss(1.0, 0.86, d) * inside
    return dome, mask


def bands(f, freq, warp, amount):
    n = f["n5"].shape[0]
    y = (np.arange(n, dtype=np.float32) / n)[:, None]
    return 0.5 + 0.5 * np.sin(np.pi * 2 * (y * freq + warp * amount))


class M:
    def __init__(self, n):
        self.col = np.zeros((n, n, 3), np.float32)
        self.h = np.zeros((n, n), np.float32)
        self.rough = np.full((n, n), 0.85, np.float32)
        self.glow = np.zeros((n, n), np.float32)
        self.bump = 1.0
        self.cavity = 0.45


def soil(f, dark, mid, light):
    t = np.clip(f["n5"] * 0.55 + f["n12"] * 0.3 + f["n30"] * 0.15, 0, 1)
    return ramp(t, [(0.0, dark), (0.5, mid), (1.0, light)])


def mat_mud(f, m):
    m.col = soil(f, "3e2817", "6b4a2e", "8f6a47")
    clod = 1.0 - ss(0.0, 0.05, f["e12"])
    pore = ss(0.22, 0.05, f["v28"] / np.percentile(f["v28"], 50)) * (f["c28"] < 0.35)
    m.h = f["n5"] * 0.35 + f["n12"] * 0.3 + f["n30"] * 0.18 - clod * 0.05 - pore * 0.25
    m.col *= (1.0 - clod * 0.08 - pore * 0.35)[..., None]
    dome, mask = stones(f["v28"], f["c28"], 0.3, keep=0.86)
    pc = ramp(f["c12"], [(0.0, "7a6a58"), (0.5, "9a8b74"), (1.0, "5e544a")])
    m.col = mix(m.col, pc, mask * 0.95)
    m.h += dome * 0.35
    wet = ss(0.55, 0.3, f["n2"])
    m.col *= (1.0 - wet * 0.18)[..., None]
    m.rough = 0.92 - wet * 0.45 - mask * 0.15
    m.bump = 1.3


def mat_clay(f, m):
    b = bands(f, 7, f["d6"], 1.1)
    t = np.clip(b * 0.45 + f["n12"] * 0.35 + f["n30"] * 0.2, 0, 1)
    m.col = ramp(t, [(0.0, "7e3b24"), (0.45, "a5583a"), (0.75, "bd6e4c"), (1.0, "cf8a62")])
    crack = 1.0 - ss(0.0, 0.045, f["e5"])
    fine = (1.0 - ss(0.0, 0.02, f["e12"])) * ss(0.4, 0.7, f["n5"])
    m.h = b * 0.18 + f["n5"] * 0.35 + f["n30"] * 0.08 - crack * 0.5 - fine * 0.15
    m.col *= (1.0 - crack * 0.55 - fine * 0.2)[..., None]
    m.rough = 0.62 + f["n12"] * 0.2 + crack * 0.2
    m.bump = 1.2


def mat_roots(f, m):
    m.col = soil(f, "2d1d12", "5a3f2b", "75553a")
    # sinuous fibres: thin iso-lines of two warped noise fields (thick roots and fine rootlets)
    thick = ss(0.035, 0.0, np.abs(f["d6"] - 0.5)) * ss(0.3, 0.6, f["n2"])
    fine = ss(0.018, 0.0, np.abs(f["n12"] - 0.5)) * ss(0.45, 0.7, f["n5"]) * 0.8
    root = np.clip(thick + fine, 0, 1)
    rc = ramp(f["n12"], [(0.0, "6b4b2f"), (0.6, "9c7650"), (1.0, "c19b6e")])
    m.col = mix(m.col, rc, root)
    m.h = f["n5"] * 0.3 + f["n30"] * 0.1 + root * 0.55
    m.rough = 0.9 - root * 0.2
    m.bump = 1.5


def mat_gravel(f, m):
    sand = ramp(f["n30"], [(0.0, "4a463f"), (1.0, "6e685e")])
    e1 = f["e12"] / np.percentile(f["e12"], 97)
    e2 = f["e28"] / np.percentile(f["e28"], 97)
    m1 = ss(0.03, 0.12, e1)
    d1 = np.sqrt(ss(0.0, 0.55, e1))
    m2 = ss(0.05, 0.15, e2)
    d2 = np.sqrt(ss(0.0, 0.6, e2))
    c1 = ramp(f["c12"], [(0.0, "5f5b55"), (0.3, "8a857b"), (0.55, "a39887"), (0.8, "6f6459"), (1.0, "9d9a93")])
    c2 = ramp(f["c28"], [(0.0, "77726a"), (0.5, "958e82"), (1.0, "5c5750")])
    shade = 0.85 + 0.3 * f["n30"][..., None]
    m.col = mix(mix(sand, c2 * shade, m2), c1 * shade, m1)
    m.h = d2 * 0.35 * (1 - m1) + d1 * 0.75 + f["n30"] * 0.05
    m.rough = 0.8 - m1 * 0.15
    m.bump = 1.6
    m.cavity = 0.7


def mat_sandstone(f, m):
    b = bands(f, 11, f["d6"], 1.4)
    b2 = bands(f, 3, f["n5"], 0.6)
    t = np.clip(b * 0.35 + b2 * 0.25 + f["n12"] * 0.25 + f["n30"] * 0.15, 0, 1)
    m.col = ramp(t, [(0.0, "8c6738"), (0.35, "b58d55"), (0.7, "cfa76c"), (1.0, "e2c58e")])
    hole, hm = stones(f["v5"], f["c5"], 0.18, keep=0.8)
    m.h = b * 0.3 + f["n12"] * 0.25 + f["n30"] * 0.18 - hole * 0.45
    m.col *= (1.0 - hm * 0.35)[..., None]
    m.rough = 0.9
    m.bump = 1.3


def mat_limestone(f, m):
    t = np.clip(f["n5"] * 0.5 + f["n12"] * 0.3 + f["n30"] * 0.2, 0, 1)
    m.col = ramp(t, [(0.0, "8f897a"), (0.4, "b9b2a0"), (1.0, "dcd6c4")])
    crack = 1.0 - ss(0.0, 0.035, f["e5"])
    pit, pm = stones(f["v28"], f["c28"], 0.25, keep=0.75)
    m.h = f["n5"] * 0.3 + f["c5"] * 0.25 + f["n30"] * 0.1 - crack * 0.4 - pit * 0.25
    m.col *= (1.0 - crack * 0.5 - pm * 0.3)[..., None]
    stain = ss(0.6, 0.85, f["d6"])
    m.col = mix(m.col, m.col * hexc("c9a777") * 1.05, stain * 0.5)
    m.rough = 0.8
    m.bump = 1.1


def mat_wetrock(f, m):
    facet = f["c5"] * 0.6 + f["n12"] * 0.3 + f["n30"] * 0.1
    crack = 1.0 - ss(0.0, 0.05, f["e5"])
    m.col = ramp(np.clip(facet, 0, 1), [(0.0, "26313b"), (0.5, "3d4d5c"), (1.0, "5d7283")])
    m.col *= (1.0 - crack * 0.6)[..., None]
    vein = ss(0.93, 0.99, norm(f["r7"]))
    m.col = mix(m.col, hexc("9fb4c0"), vein * 0.6)
    m.h = facet * 0.6 - crack * 0.5 + f["n30"] * 0.06
    wet = ss(0.35, 0.7, f["n2"])
    m.rough = 0.45 - wet * 0.28 + crack * 0.2
    m.bump = 1.4
    m.cavity = 0.6


def mat_basalt(f, m):
    col_h = f["hc"] * 0.4 + f["n12"] * 0.15
    seam = 1.0 - ss(0.0, 0.06, f["hx"])
    m.col = ramp(np.clip(col_h + f["n30"] * 0.3, 0, 1), [(0.0, "1a1718"), (0.5, "2a2628"), (1.0, "433c3d")])
    m.col *= (1.0 - seam * 0.7)[..., None]
    sparkle = ss(0.9, 0.97, f["n30"] * 0.5 + f["c28"] * 0.5)
    m.col = mix(m.col, hexc("6b6a74"), sparkle * 0.5)
    m.h = col_h + (1.0 - f["hv"]) * 0.25 - seam * 0.6 + f["n30"] * 0.05
    m.rough = 0.7 - sparkle * 0.45
    m.bump = 1.5
    m.cavity = 0.6


def mat_crust(f, m):
    crack = 1.0 - ss(0.0, 0.07, f["ce"])
    hot = 1.0 - ss(0.0, 0.03, f["ce"])
    plate = f["cc"] * 0.35 + f["n12"] * 0.35 + f["n30"] * 0.3
    m.col = ramp(np.clip(plate, 0, 1), [(0.0, "1d1110"), (0.6, "3b2119"), (1.0, "5a3322")])
    glowc = ramp(f["n12"], [(0.0, "ff5a12"), (0.6, "ff8a24"), (1.0, "ffd060")])
    rim = ss(0.07, 0.0, f["ce"]) * (1 - hot)
    m.col = mix(m.col, hexc("8a2c10"), rim * 0.6)
    m.col = mix(m.col, glowc, hot)
    m.glow = np.clip(hot * (0.55 + 0.45 * f["n5"]) + ss(0.93, 1.0, norm(f["cr"])) * 0.35, 0, 1)
    m.h = plate * 0.4 + f["cr"] * 0.05 - crack * 0.7
    m.rough = 0.75
    m.bump = 1.6


def mat_pocket(f, m):
    rip = bands(f, 14, f["d6"], 2.0)
    t = np.clip(f["n5"] * 0.5 + rip * 0.2 + f["n30"] * 0.3, 0, 1)
    m.col = ramp(t, [(0.0, "3c404c"), (0.5, "5b5f6e"), (1.0, "7d8596")])
    m.h = f["n5"] * 0.3 + rip * 0.12 + f["n30"] * 0.06
    m.rough = 0.3 + f["n12"] * 0.25
    m.bump = 0.9


def mat_border(f, m):
    facet = f["c5"] * 0.5 + f["n12"] * 0.3 + f["n30"] * 0.2
    crack = 1.0 - ss(0.0, 0.05, f["e5"])
    m.col = ramp(np.clip(facet, 0, 1), [(0.0, "0f0c0b"), (0.6, "1c1715"), (1.0, "2d2622")])
    m.col *= (1.0 - crack * 0.5)[..., None]
    m.h = facet * 0.6 - crack * 0.5
    m.rough = 0.85
    m.bump = 1.3


def mat_plug(f, m):
    t = np.clip(f["n5"] * 0.5 + f["n12"] * 0.3 + f["n30"] * 0.2, 0, 1)
    m.col = ramp(t, [(0.0, "92573a"), (0.5, "b0704e"), (1.0, "cc8f6c")])
    press = 0.5 + 0.5 * np.cos(np.clip(f["v5"] / 0.32, 0, 1) * np.pi)
    ring = (0.5 + 0.5 * np.sin(f["v5"] * 90.0)) * ss(0.35, 0.1, f["v5"])
    m.h = f["n5"] * 0.25 + f["n30"] * 0.06 - press * 0.35 - ring * 0.05
    m.col *= (1.0 - press * 0.12)[..., None]
    m.rough = 0.55 + f["n12"] * 0.2
    m.bump = 1.1


def mat_packed(f, m):
    b = bands(f, 16, f["d6"], 0.9)
    m.col = soil(f, "3a2717", "5e4129", "765637")
    m.col *= (0.88 + b * 0.16)[..., None]
    dome, mask = stones(f["v28"], f["c28"], 0.3, keep=0.88)
    m.col = mix(m.col, ramp(f["c12"], [(0.0, "6c6256"), (1.0, "8d8270")]), mask)
    m.h = b * 0.15 + f["n12"] * 0.25 + f["n30"] * 0.1 + dome * 0.25
    m.rough = 0.9
    m.bump = 1.0


def mat_grass(f, m):
    m.col = soil(f, "3e2817", "6b4a2e", "8f6a47")
    blade = np.clip(ss(0.55, 0.85, norm(f["r7"])) * 0.6 + ss(0.6, 0.9, f["n30"]) * 0.6, 0, 1)
    cover = ss(0.35, 0.6, f["n5"])
    g = ramp(f["n12"], [(0.0, "2f5a22"), (0.5, "4f8a34"), (1.0, "86b04c")])
    k = np.clip(cover * (0.45 + blade * 0.6), 0, 1)
    m.col = mix(m.col, g * (0.8 + blade[..., None] * 0.35), k)
    m.h = f["n5"] * 0.3 + blade * cover * 0.45 + f["n30"] * 0.08
    m.rough = 0.88
    m.bump = 1.3


def mat_pebble(f, m):
    m.col = soil(f, "3e2817", "6b4a2e", "8f6a47")
    dome, mask = stones(f["v5"], f["c5"], 0.6, keep=0.3)
    pc = ramp(f["c5"], [(0.3, "8a7f70"), (0.5, "b3a58c"), (0.7, "6f7477"), (0.85, "a27f5e"), (1.0, "cfc6b4")])
    pc = pc * (0.85 + 0.3 * f["n30"][..., None])
    m.col = mix(m.col, pc, mask)
    m.h = f["n5"] * 0.25 + f["n30"] * 0.08 + dome * 0.8
    m.rough = 0.9 - mask * 0.45
    m.bump = 1.7
    m.cavity = 0.7


def mat_deep(f, m):
    facet = f["c5"] * 0.5 + f["n12"] * 0.3 + f["n30"] * 0.2
    crack = 1.0 - ss(0.0, 0.04, f["e12"])
    m.col = ramp(np.clip(facet, 0, 1), [(0.0, "220e09"), (0.5, "3a1a10"), (1.0, "5a2a18")])
    m.col = mix(m.col, hexc("ff6a1a"), crack * 0.55)
    m.glow = crack * 0.6 * ss(0.4, 0.8, f["n5"])
    m.h = facet * 0.55 - crack * 0.4
    m.rough = 0.7
    m.bump = 1.3


RECIPES = {MUD: mat_mud, CLAY: mat_clay, ROOTS: mat_roots, GRAVEL: mat_gravel, SANDSTONE: mat_sandstone,
           LIMESTONE: mat_limestone, WETROCK: mat_wetrock, BASALT: mat_basalt, CRUST: mat_crust,
           POCKET: mat_pocket, BORDER: mat_border, PLUG: mat_plug, PACKED: mat_packed, GRASS: mat_grass,
           PEBBLE: mat_pebble, DEEP: mat_deep}


def finish(m, n):
    m.rough = np.broadcast_to(np.asarray(m.rough, np.float32), (n, n))
    m.glow = np.broadcast_to(np.asarray(m.glow, np.float32), (n, n))
    h = m.h - m.h.mean()
    # cavity: crevices darker, ridges a touch lighter (baked micro occlusion)
    cav = h - blur(h, max(2, n // 64))
    cav = np.clip(cav / (np.std(cav) * 3 + 1e-6), -1, 1)
    col = m.col * (1.0 + cav[..., None] * m.cavity * 0.45)
    # tangent-space normal from the periodic height gradient
    s = m.bump * n / 96.0
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * 0.5 * s
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * 0.5 * s
    nrm = np.stack([-gx, gy, np.ones_like(h)], -1)
    nrm /= np.linalg.norm(nrm, axis=-1, keepdims=True)
    alb = np.concatenate([np.clip(col, 0, 1), (1.0 - np.clip(m.glow, 0, 1))[..., None]], -1)
    nm = np.concatenate([nrm * 0.5 + 0.5, np.clip(m.rough, 0.05, 1)[..., None]], -1)
    return (alb * 255 + 0.5).astype(np.uint8), (nm * 255 + 0.5).astype(np.uint8)


def write_png(path, rgba):
    h, w = rgba.shape[:2]
    raw = b"".join(b"\x00" + rgba[y].tobytes() for y in range(h))

    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    with open(path, "wb") as fh:
        fh.write(png)


def read_png(path):
    import bpy
    img = bpy.data.images.load(os.path.abspath(path))
    img.colorspace_settings.name = "Non-Color"
    w, h = img.size
    px = np.empty(w * h * 4, np.float32)
    img.pixels.foreach_get(px)
    return (px.reshape(h, w, 4)[::-1] * 255 + 0.5).astype(np.uint8)


def lawn(fb):
    f = fb.fields({"n3": ("fbm", 3, {}), "n9": ("fbm", 9, {}), "r24": ("ridge", 24, {"detail": 4}),
                   "r50": ("ridge", 50, {"detail": 3}), "v40": ("vor", 40, {}), "c40": ("cell", 40, {})}, 4242)
    m = M(N)
    blades = np.clip(ss(0.5, 0.9, norm(f["r50"])) * 0.7 + ss(0.55, 0.9, norm(f["r24"])) * 0.5, 0, 1)
    t = np.clip(f["n3"] * 0.5 + f["n9"] * 0.3 + blades * 0.25, 0, 1)
    m.col = ramp(t, [(0.0, "2c4f1f"), (0.4, "466f2c"), (0.75, "6f9a3d"), (1.0, "a2c463")])
    dry = ss(0.62, 0.8, f["n3"])
    m.col = mix(m.col, m.col * hexc("e8d49a") * 1.2, dry * 0.35)
    fl = ss(0.25, 0.1, f["v40"]) * (f["c40"] > 0.94)
    flc = np.where((f["c40"] > 0.97)[..., None], hexc("f3e27a"), hexc("f4f1ea"))
    m.col = mix(m.col, flc, fl)
    m.h = blades * 0.6 + f["n9"] * 0.3 + fl * 0.2
    m.rough = 0.9
    m.bump = 1.2
    a, nm = finish(m, N)
    a[..., 3] = 255
    write_png(os.path.join(OUT, "lawn_albedo.png"), a)
    write_png(os.path.join(OUT, "lawn_normal.png"), nm)


def main():
    import time
    os.makedirs(OUT, exist_ok=True)
    fb = FieldBaker(N)
    ap = os.path.join(OUT, "terrain_albedo.png")
    if ONLY and os.path.exists(ap):
        alb = read_png(ap)
        nrm = read_png(os.path.join(OUT, "terrain_normal.png"))
        if alb.shape[0] != VARIANTS * N:
            raise SystemExit("existing atlas has another tile size")
    else:
        alb = np.zeros((VARIANTS * N, TILE_COUNT * N, 4), np.uint8)
        nrm = np.zeros_like(alb)
        nrm[..., :] = (128, 128, 255, 230)
    t0 = time.time()
    for tid in range(1, TILE_COUNT):
        if ONLY and tid not in ONLY:
            continue
        for v in range(VARIANTS):
            specs = dict(COMMON)
            specs.update(EXTRA.get(tid, {}))
            f = fb.fields(specs, tid * 1009 + v * 131 + 7)
            for k in list(f):
                if k[0] in "nr" or k in ("d6",):
                    f[k] = norm(f[k])
            m = M(N)
            RECIPES[tid](f, m)
            a, nm = finish(m, N)
            alb[v * N:(v + 1) * N, tid * N:(tid + 1) * N] = a
            nrm[v * N:(v + 1) * N, tid * N:(tid + 1) * N] = nm
        print("TILE", tid, "done", round(time.time() - t0), "s", flush=True)
    write_png(ap, alb)
    write_png(os.path.join(OUT, "terrain_normal.png"), nrm)
    if not ONLY:
        lawn(fb)
    print("TEXTURES DONE", alb.shape, flush=True)


main()

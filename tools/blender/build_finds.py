"""Builds a small 3D model for every find (plus yuzu, clay plug and rope) and renders soft,
lit icons for the HUD, the bag, the journal and the stall from them (and from the creature models).

Run:  blender -b --factory-startup -P tools/blender/build_finds.py -- assets

Writes assets/finds/<id>.glb and assets/icons/<id>.png (transparent, 128 px).
Find ids, shapes and colours are read from autoload/content.gd so the two never drift apart.
"""
import bpy
import math
import os
import re
import sys
import random

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_models as B  # noqa: E402

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets"
FIND_DIR = os.path.join(OUT, "finds")
ICON_DIR = os.path.join(OUT, "icons")
os.makedirs(FIND_DIR, exist_ok=True)
os.makedirs(ICON_DIR, exist_ok=True)
B.OUT = FIND_DIR

CONTENT = open(os.path.join(HERE, "..", "..", "autoload", "content.gd")).read()
FINDS = re.findall(r'\{"id": &"(\w+)", "layer": \d+, "rarity": (\d), "value": \d+, "shape": "(\w+)", "col": Color\("(\w+)"\)\}', CONTENT)


def lighten(h, k):
    c = [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    c = [min(255, int(v + (255 - v) * k)) for v in c]
    return "#%02x%02x%02x" % tuple(c)


def darken(h, k):
    c = [int(h[i:i + 2], 16) for i in (0, 2, 4)]
    return "#%02x%02x%02x" % tuple(int(v * (1 - k)) for v in c)


def star_prism(name, r_out, r_in, depth, m):
    import bmesh
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    top, bot = [], []
    for i in range(10):
        a = i / 10 * math.tau + math.pi / 2
        r = r_out if i % 2 == 0 else r_in
        top.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, depth / 2)))
        bot.append(bm.verts.new((math.cos(a) * r, math.sin(a) * r, -depth / 2)))
    bm.faces.new(top)
    bm.faces.new(list(reversed(bot)))
    for i in range(10):
        j = (i + 1) % 10
        bm.faces.new([top[i], bot[i], bot[j], top[j]])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    o = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(o)
    o.rotation_euler = (math.radians(70), 0, 0)
    return B._finish(o, name, m, bevel=0.012)


def build_shape(fid, shape, hexc, rarity):
    """Builds the find at the origin, about 0.25 m across."""
    B.reset()
    rng = random.Random(hash(fid) & 0xffff)
    shiny = rarity == 2
    if shape == "stone":
        m = B.mat("f_" + fid, "#" + hexc, 0.6 if fid == "jade_pebble" else 0.8, kind="stone", spec=0.6)
        B.ico(fid, 0.11, (0, 0, 0.07), m, scale=(1.25, 1.0, 0.72), sub=3, lumpy=0.02, seed=rng.randint(0, 99))
    elif shape == "coin":
        m = B.mat("f_" + fid, "#" + hexc, 0.35, metal=0.8, kind="plain", spec=0.8)
        hole = B.mat("f_hole", "#2a1e14", 0.8, kind=None)
        B.cyl(fid, 0.1, 0.025, (0, 0, 0.02), m, rot=(0, 0, 0), verts=32, bevel=0.008)
        B.cyl(fid + "_rim", 0.085, 0.03, (0, 0, 0.02), m, verts=32, bevel=0.006)
        for i in range(4):
            a = i * math.pi / 2 + math.pi / 4
            B.cyl(fid + "_h%d" % i, 0.012, 0.032, (math.cos(a) * 0.025, math.sin(a) * 0.025, 0.021), hole, verts=10)
    elif shape == "shell":
        m = B.mat("f_" + fid, "#" + hexc, 0.45, kind="shell", spec=0.7)
        pts = []
        for i in range(26):
            t = i / 25
            a = t * math.tau * 2.3
            r = 0.012 + 0.08 * t
            pts.append((math.cos(a) * r * (1 - 0.15 * t), math.sin(a) * r, 0.06 + 0.05 * (1 - t)))
        objs = B.tube(fid, list(reversed(pts)), 0.05, m, verts=14, taper=0.15)
        if fid == "ammonite":
            for o in objs:
                o.scale = (1, 1, 0.6)
    elif shape == "shard":
        m = B.mat("f_" + fid, "#" + hexc, 0.3 if fid in ("obsidian", "flint", "beetle_wing") else 0.75,
                  kind="stone" if fid in ("clay_shard",) else "plain", spec=0.8, metal=0.3 if fid == "beetle_wing" else 0.0)
        o = B.ico(fid, 0.12, (0, 0, 0.05), m, scale=(1.4, 0.9, 0.35), sub=1, lumpy=0.03, smooth=False, seed=rng.randint(0, 99))
        o.rotation_euler = (0, 0, math.radians(25))
    elif shape == "bead":
        m = B.mat("f_" + fid, "#" + hexc, 0.15 if shiny or fid == "river_pearl" else 0.4, kind="plain", spec=0.9)
        hole = B.mat("f_hole", "#2a1e14", 0.8, kind=None)
        B.ball(fid, 0.09, (0, 0, 0.09), m, segs=32, rings=18)
        B.cyl(fid + "_hole", 0.022, 0.19, (0, 0, 0.09), hole, rot=(0, 90, 0), verts=12)
        if fid == "frog_charm":
            for sx in (1, -1):
                B.ball(fid + "_eye%d" % sx, 0.025, (0.035 * sx, -0.06, 0.15), m, segs=12, rings=8)
                B.ball(fid + "_pup%d" % sx, 0.012, (0.035 * sx, -0.08, 0.16), B.mat("f_pupil", "#101010", 0.2, kind=None), segs=8, rings=6)
    elif shape == "bone":
        m = B.mat("f_" + fid, "#" + hexc, 0.7, kind="wood" if fid == "root_knot" else "stone", spec=0.4)
        if fid == "fossil_tooth":
            B.cone(fid, 0.06, 0.004, 0.2, (0, 0, 0.1), m, rot=(10, 0, 0), verts=16, sub=1)
            B.ball(fid + "_root", 0.06, (0, 0, 0.02), m, scale=(1, 0.8, 0.6))
        else:
            B.tube(fid, [(-0.1, 0, 0.04), (-0.03, 0.01, 0.05), (0.04, -0.01, 0.05), (0.1, 0, 0.04)], 0.025, m, verts=12)
            for sx in (1, -1):
                for sy in (1, -1):
                    B.ball(fid + "_k%d%d" % (sx, sy), 0.03, (0.11 * sx, 0.022 * sy, 0.04), m, segs=14, rings=8)
    elif shape == "gem":
        m = B.mat("f_" + fid, darken(hexc, 0.1) if fid != "quartz" else "#" + hexc, 0.18, kind=None, spec=0.55)
        main = B.cone(fid, 0.06, 0.0, 0.2, (0, 0, 0.13), m, verts=6, smooth=False)
        B.cone(fid + "_base", 0.06, 0.0, 0.06, (0, 0, 0.0), m, rot=(180, 0, 0), verts=6, smooth=False)
        B.cyl(fid + "_body", 0.06, 0.06, (0, 0, 0.03), m, verts=6, smooth=False)
        for i, (dx, dy, s) in enumerate([(0.07, 0.02, 0.6), (-0.06, 0.04, 0.5)]):
            c = B.cone(fid + "_c%d" % i, 0.06 * s, 0.0, 0.2 * s, (dx, dy, 0.06 * s), m, rot=(0, 25 * (1 if dx > 0 else -1), 0), verts=6, smooth=False)
    elif shape == "star":
        m = B.mat("f_" + fid, "#" + hexc, 0.25, kind="stone", spec=0.9, emit=None)
        star_prism(fid, 0.12, 0.05, 0.04, m)
    elif shape == "bug":
        m = B.mat("f_" + fid, "#" + hexc, 0.6, kind="stone", spec=0.5)
        dark = B.mat("f_" + fid + "_d", darken(hexc, 0.35), 0.6, kind="stone")
        B.ball(fid + "_head", 0.07, (0, 0.08, 0.03), m, scale=(1.4, 0.8, 0.35))
        for i in range(7):
            y = 0.03 - i * 0.022
            w = 0.095 * (1 - i * 0.09)
            B.ball(fid + "_seg%d" % i, w, (0, y, 0.03), m if i % 2 else dark, scale=(1.0, 0.16, 0.3))
        B.ball(fid + "_axis", 0.04, (0, -0.03, 0.045), dark, scale=(0.6, 3.0, 0.5))
    elif shape == "bell":
        m = B.mat("f_" + fid, "#" + hexc, 0.3, metal=0.9, kind="plain", spec=0.9)
        dark = B.mat("f_" + fid + "_d", darken(hexc, 0.5), 0.5, metal=0.9, kind=None)
        B.cone(fid, 0.1, 0.05, 0.14, (0, 0, 0.09), m, verts=32, sub=1)
        B.ball(fid + "_top", 0.05, (0, 0, 0.16), m, scale=(1, 1, 0.7), segs=24, rings=12)
        bpy.ops.mesh.primitive_torus_add(major_radius=0.086, minor_radius=0.011, location=(0, 0, 0.025))
        B._finish(bpy.context.active_object, fid + "_lip", m, smooth=True)
        bpy.ops.mesh.primitive_torus_add(major_radius=0.025, minor_radius=0.007, location=(0, 0, 0.2), rotation=(math.radians(90), 0, 0))
        B._finish(bpy.context.active_object, fid + "_loop", dark, smooth=True)
        B.ball(fid + "_clap", 0.025, (0, 0, 0.0), dark, segs=12, rings=8)
        # a little moss and verdigris: it was underwater a long time
        B.ball(fid + "_moss", 0.04, (0.07, 0.02, 0.06), B.mat("f_verdigris", "#5aa58a", 0.9, kind="stone"), scale=(0.5, 1.0, 1.2))
    elif shape == "yuzu":
        m = B.mat("f_yuzu", "#f0b010", 0.4, kind="plain", spec=0.6)
        B.ico(fid, 0.1, (0, 0, 0.09), m, scale=(1.05, 1.05, 0.92), sub=4, lumpy=0.006, seed=5)
        B.cyl(fid + "_stem", 0.008, 0.03, (0, 0, 0.18), B.mat("f_stem", "#6b4a2a", 0.8, kind=None), verts=8)
        lf = B.ball(fid + "_leaf", 0.05, (0.04, 0, 0.19), B.mat("f_leaf", "#4f8a3c", 0.6, kind="leaf"), scale=(1.0, 0.45, 0.12))
        lf.rotation_euler = (0, math.radians(-20), math.radians(20))
    elif shape == "plug":
        m = B.mat("f_plug", "#b0704e", 0.85, kind="stone")
        B.ico(fid, 0.1, (0, 0, 0.08), m, scale=(1.1, 1.0, 0.85), sub=3, lumpy=0.025, seed=8)
    elif shape == "rope":
        m = B.mat("f_rope", "#c9a36b", 0.9, kind="wood")
        for i in range(4):
            bpy.ops.mesh.primitive_torus_add(major_radius=0.085 - i * 0.004, minor_radius=0.016, location=(0, 0, 0.02 + i * 0.026))
            B._finish(bpy.context.active_object, fid + "_coil%d" % i, m, smooth=True)
    return


def setup_render():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.cycles.use_denoising = True
    sc.cycles.device = "CPU"
    sc.render.resolution_x = 128
    sc.render.resolution_y = 128
    sc.render.film_transparent = True
    sc.render.image_settings.file_format = "PNG"
    sc.render.image_settings.color_mode = "RGBA"
    try:
        sc.view_settings.view_transform = "AgX"
        sc.view_settings.look = "AgX - Medium High Contrast"
    except Exception:
        pass
    world = bpy.data.worlds.new("w")
    sc.world = world
    world.use_nodes = True
    world.node_tree.nodes["Background"].inputs[0].default_value = (0.5, 0.48, 0.45, 1)
    world.node_tree.nodes["Background"].inputs[1].default_value = 0.6


def frame_and_render(path, elev=35.0, az=-35.0, margin=1.15):
    import mathutils
    sc = bpy.context.scene
    setup_render()
    mins = [1e9] * 3
    maxs = [-1e9] * 3
    bpy.context.view_layer.update()
    for o in sc.objects:
        if o.type == "MESH" and o.visible_get() and not o.name.startswith("Icosphere"):
            for c in o.bound_box:
                w = o.matrix_world @ mathutils.Vector(c)
                for i in range(3):
                    mins[i] = min(mins[i], w[i])
                    maxs[i] = max(maxs[i], w[i])
    ctr = mathutils.Vector([(a + b) / 2 for a, b in zip(mins, maxs)])
    size = max(b - a for a, b in zip(mins, maxs))
    cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    cam.data.type = "ORTHO"
    cam.data.ortho_scale = size * margin
    sc.collection.objects.link(cam)
    e = math.radians(elev)
    a = math.radians(az)
    d = size * 4
    cam.location = ctr + mathutils.Vector((math.sin(a) * math.cos(e) * d, -math.cos(a) * math.cos(e) * d, math.sin(e) * d))
    cam.rotation_euler = (ctr - cam.location).to_track_quat("-Z", "Y").to_euler()
    sc.camera = cam
    for nm, loc, energy, size_ in (("key", (-1.0, -1.2, 2.0), 260.0, 1.2), ("rim", (1.5, 1.5, 1.0), 160.0, 0.8), ("fill", (1.5, -1.5, 0.3), 60.0, 2.0)):
        ld = bpy.data.lights.new(nm, "AREA")
        ld.energy = energy * size * size * 4
        ld.size = size_ * size * 2
        lo = bpy.data.objects.new(nm, ld)
        lo.location = ctr + mathutils.Vector(loc) * size * 2.5
        lo.rotation_euler = (ctr - lo.location).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(lo)
    sc.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("icon", path)


def export_find(fid):
    path = os.path.join(FIND_DIR, fid + ".glb")
    groups = {fid: [o for o in bpy.context.scene.objects if o.type == "MESH"]}
    B._merge(groups)
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", export_apply=True, export_yup=True, export_animations=False)


def main():
    only = sys.argv[sys.argv.index("--") + 2:] if "--" in sys.argv else []
    items = [(fid, shape, col, int(r)) for fid, r, shape, col in FINDS]
    items += [("yuzu", "yuzu", "f6c330", 0), ("plug", "plug", "b0704e", 0), ("rope", "rope", "c9a36b", 0)]
    for fid, shape, col, rarity in items:
        if only and fid not in only:
            continue
        build_shape(fid, shape, col, rarity)
        frame_and_render(os.path.join(ICON_DIR, fid + ".png"), 60 if shape in ("bug", "star", "coin") else 35)
        build_shape(fid, shape, col, rarity)
        export_find(fid)
    # creature portraits for dialogue and the perch
    for name, elev, az in (("kingfisher", 15, -50), ("orange_monkey", 10, -40), ("turtle", 25, -45), ("duckling", 15, -45),
                           ("heron", 10, -40), ("mole", 15, -30), ("capybara", 15, -55)):
        if only and name not in only:
            continue
        B.reset()
        bpy.ops.import_scene.gltf(filepath=os.path.join(OUT, "models", name + ".glb"))
        frame_and_render(os.path.join(ICON_DIR, name + ".png"), elev, az, 1.05)
    print("ALL FINDS DONE", len(items))


main()

"""Builds every 3D model of Kapibara Dig in Blender and exports them as .glb.

Run:  blender -b --factory-startup -P tools/blender/build_models.py -- assets/models

Style: soft, toy-like stylised models. Creatures are smooth (subdivision surfaces), wood is
bevelled, rocks and canopies are displaced, and every material carries its own painted image
texture (fur, feathers, wood grain, bark, stone, leaves, cloth) generated here with numpy.
Animated models use a small armature with parts parented to bones; each animation is an NLA
track (exported by name). Axes: Blender +Y = forward (Godot -Z), +Z = up.
"""
import bpy
import math
import os
import sys
import random
import zlib
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "textures"))
from bake_textures import fbm, voronoi, sstep, hexcol  # noqa: E402

OUT = sys.argv[sys.argv.index("--") + 1] if "--" in sys.argv else "assets/models"
os.makedirs(OUT, exist_ok=True)


# ---------------------------------------------------------------- painted textures

def _streaks(n, rng, length=10, axis=0):
    noise = rng.random((n, n))
    acc = np.zeros((n, n))
    for i in range(length):
        acc += np.roll(noise, i, axis=axis)
    acc /= length
    return (acc - acc.min()) / max(acc.max() - acc.min(), 1e-6)


def paint(kind, hexc, n=128, seed=1):
    """Returns an (n, n, 3) sRGB float image for a material kind."""
    rng = np.random.default_rng(seed)
    c = hexcol(hexc)
    ys, xs = np.mgrid[0:n, 0:n].astype(float)
    if kind == "fur":
        s = _streaks(n, rng, max(4, n // 24), 0)
        s2 = _streaks(n, rng, max(3, n // 40), 0)
        b = fbm(n, 6, 3, rng)
        fine = fbm(n, min(n // 2, 128), 1, rng)
        clump = fbm(n, 16, 2, rng)
        k = 0.8 + 0.2 * (s - 0.5) + 0.16 * (s2 - 0.5) + 0.18 * (b - 0.5) + 0.12 * (fine - 0.5) + 0.12 * (clump - 0.5)
        img = c[None, None, :] * k[..., None]
    elif kind == "feather":
        rows = (ys / n * 10 + (xs / n * 10 % 1.0 - 0.5) ** 2 * 1.2) % 1.0
        scallop = sstep(0.0, 0.25, rows) * (1 - sstep(0.85, 1.0, rows))
        s = _streaks(n, rng, 6, 0)
        k = 0.78 + 0.18 * scallop + 0.12 * s
        img = c[None, None, :] * k[..., None]
    elif kind in ("wood", "plank"):
        warp = fbm(n, 3, 3, rng)
        grain = 0.5 + 0.5 * np.sin(xs / n * math.tau * 9 + warp * 7.0)
        rings = sstep(0.75, 0.95, grain)
        k = 0.82 + 0.16 * grain - 0.18 * rings + 0.1 * (fbm(n, 16, 2, rng) - 0.5)
        if kind == "plank":
            seam = (np.abs((xs % (n / 2)) - 0.5) < 1.2)
            k = np.where(seam, 0.55, k)
        img = c[None, None, :] * k[..., None]
    elif kind == "bark":
        warp = fbm(n, 4, 2, rng)
        ridge = 0.5 + 0.5 * np.sin(xs / n * math.tau * 12 + warp * 4.0)
        groove = sstep(0.0, 0.25, ridge)
        k = 0.55 + 0.45 * groove + 0.12 * (fbm(n, 8, 3, rng) - 0.5)
        img = c[None, None, :] * k[..., None]
    elif kind == "stone":
        b = fbm(n, 4, 5, rng)
        f1, f2, _ = voronoi(n, 8, rng)
        crack = 1 - sstep(0.0, 2.0, f2 - f1)
        speck = (fbm(n, 32, 2, rng) > 0.68) * 0.08
        k = 0.72 + 0.45 * (b - 0.3) - 0.25 * crack + speck
        img = c[None, None, :] * k[..., None]
    elif kind == "leaf":
        f1, f2, cid = voronoi(n, 26, rng)
        r = (f1 + f2) * 0.5
        dome = np.clip(1 - f1 / np.maximum(r, 1e-3), 0, 1)
        shade = 0.85 + 0.25 * rng.random(26)[cid]
        k = (0.55 + 0.55 * dome) * shade
        img = c[None, None, :] * k[..., None]
        img += np.array([0.05, 0.08, 0.0]) * (dome > 0.75)[..., None]
    elif kind == "shell":
        f1, f2, cid = voronoi(n, 10, rng, jitter=0.4, grid=True)
        groove = sstep(0.0, 3.0, f2 - f1)
        ring = 0.5 + 0.5 * np.sin(f1 * 0.9)
        k = (0.55 + 0.45 * groove) * (0.9 + 0.15 * ring)
        img = c[None, None, :] * k[..., None]
    elif kind == "cloth":
        weave = 0.5 + 0.25 * (np.sin(xs * math.pi / 1.5) * np.sin(ys * math.pi / 1.5))
        k = 0.9 + 0.12 * weave + 0.08 * (fbm(n, 8, 2, rng) - 0.5)
        img = c[None, None, :] * k[..., None]
    elif kind == "stripes":
        other = hexcol("#f1e6cc")
        band = (np.floor(xs / n * 8) % 2)[..., None]
        k = (0.92 + 0.08 * fbm(n, 8, 2, rng))[..., None]
        img = (c[None, None, :] * band + other[None, None, :] * (1 - band)) * k
    elif kind == "skin":
        b = fbm(n, 8, 3, rng)
        f1, f2, _ = voronoi(n, 60, rng)
        scales = sstep(0.0, 1.5, f2 - f1)
        k = 0.8 + 0.15 * scales + 0.15 * (b - 0.5)
        img = c[None, None, :] * k[..., None]
    else:  # plain: a whisper of variation so nothing looks like flat plastic
        k = 0.95 + 0.1 * (fbm(n, 4, 3, rng) - 0.5)
        img = c[None, None, :] * k[..., None]
    return np.clip(img, 0, 1)


_HEIGHTS = {}


def image_for(name, kind, hexc, n=128):
    img = bpy.data.images.get("tex_" + name)
    if img:
        return img
    rgb = paint(kind, hexc, n, seed=zlib.crc32(name.encode()) % 10000)
    rgb = rgb[::-1]                                                            # Blender rows go bottom-up
    _HEIGHTS[name] = rgb @ np.array([0.3, 0.55, 0.15])
    rgba = np.concatenate([rgb, np.ones((n, n, 1))], -1).astype(np.float32)
    img = bpy.data.images.new("tex_" + name, n, n, alpha=False)
    img.pixels.foreach_set(rgba.ravel())
    img.pack()
    return img


def normal_for(name, n):
    """Tangent-space normal map from the painted texture's brightness (light = raised)."""
    img = bpy.data.images.get("nrm_" + name)
    if img:
        return img
    h = _HEIGHTS[name]
    h = (h + np.roll(h, 1, 0) + np.roll(h, 1, 1) + np.roll(np.roll(h, 1, 0), 1, 1)) * 0.25
    k = n / 128.0 * 2.2
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * k
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * k
    nz = 1.0 / np.sqrt(dx * dx + dy * dy + 1.0)
    nrm = np.stack([-dx * nz, -dy * nz, nz], -1) * 0.5 + 0.5
    rgba = np.concatenate([nrm, np.ones((n, n, 1))], -1).astype(np.float32)
    img = bpy.data.images.new("nrm_" + name, n, n, alpha=False)
    img.colorspace_settings.name = "Non-Color"
    img.pixels.foreach_set(rgba.ravel())
    img.pack()
    return img


NORMAL_STRENGTH = {"fur": 0.7, "feather": 0.5, "wood": 0.6, "plank": 0.6, "bark": 1.0, "stone": 0.9, "leaf": 0.5,
                   "shell": 0.9, "cloth": 0.4, "stripes": 0.25, "skin": 0.7}


# ---------------------------------------------------------------- helpers

def srgb(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255.0 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def mat(name, hexcol_, rough=0.85, emit=None, alpha=None, metal=0.0, kind="plain", tex=512, spec=0.4):
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    try:
        m.use_nodes = True
    except Exception:
        pass
    nt = m.node_tree
    bsdf = None
    outn = None
    for nd in nt.nodes:
        if nd.type == "BSDF_PRINCIPLED":
            bsdf = nd
        if nd.type == "OUTPUT_MATERIAL":
            outn = nd
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
        if outn is None:
            outn = nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(bsdf.outputs[0], outn.inputs[0])
    bsdf.inputs["Base Color"].default_value = (*srgb(hexcol_), 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    try:
        bsdf.inputs["Specular IOR Level"].default_value = spec
    except Exception:
        pass
    if emit is None and alpha is None and kind is not None:
        tn = nt.nodes.new("ShaderNodeTexImage")
        tn.image = image_for(name, kind, hexcol_, tex)
        nt.links.new(tn.outputs["Color"], bsdf.inputs["Base Color"])
        if kind in NORMAL_STRENGTH:
            nn = nt.nodes.new("ShaderNodeTexImage")
            nn.image = normal_for(name, tex)
            nm = nt.nodes.new("ShaderNodeNormalMap")
            nm.inputs["Strength"].default_value = NORMAL_STRENGTH[kind]
            nt.links.new(nn.outputs["Color"], nm.inputs["Color"])
            nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    if emit:
        bsdf.inputs["Emission Color"].default_value = (*srgb(emit), 1.0)
        bsdf.inputs["Emission Strength"].default_value = 3.0
    if alpha is not None:
        bsdf.inputs["Alpha"].default_value = alpha
        for attr, val in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
            try:
                setattr(m, attr, val)
            except Exception:
                pass
    m.diffuse_color = (*srgb(hexcol_), 1.0 if alpha is None else alpha)
    return m


def _select(o):
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.context.view_layer.objects.active = o


def _finish(o, name, m, scale=None, smooth=False, sub=0, bevel=0.0, lumpy=0.0, seed=0, chips=0.0):
    o.name = name
    if scale is not None:
        o.scale = scale
        _select(o)
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if m is not None:
        o.data.materials.clear()
        o.data.materials.append(m)
    if bevel > 0:
        bv = o.modifiers.new("bevel", "BEVEL")
        bv.width = bevel
        bv.segments = 2
        bv.limit_method = "ANGLE"
    if sub > 0:
        sm = o.modifiers.new("sub", "SUBSURF")
        sm.levels = sub
        sm.render_levels = sub
    if lumpy > 0:
        tex = bpy.data.textures.new("lumps%d" % seed, "CLOUDS")
        tex.noise_scale = 0.35
        tex.noise_depth = 2
        dm = o.modifiers.new("lumps", "DISPLACE")
        dm.texture = tex
        dm.strength = lumpy
        dm.mid_level = 0.5
        dm.texture_coords = "LOCAL"
        o.location.z += 0.0
    if chips > 0:
        # a second, finer layer: crisp chipped facets (rocks) or small leaf clumps (canopies)
        ct = bpy.data.textures.new("chips%d" % seed, "VORONOI")
        ct.noise_scale = 0.12
        ct.distance_metric = "DISTANCE"
        cm = o.modifiers.new("chips", "DISPLACE")
        cm.texture = ct
        cm.strength = chips
        cm.mid_level = 0.6
        cm.texture_coords = "LOCAL"
    for poly in o.data.polygons:
        poly.use_smooth = (smooth or sub > 0 or lumpy > 0) and bevel == 0
    return o


def box(name, size, loc, m, rot=(0, 0, 0), bevel=0.0, smooth=False, sub=0):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=[math.radians(a) for a in rot])
    return _finish(bpy.context.active_object, name, m, size, smooth=smooth, sub=sub, bevel=bevel)


def rbox(name, size, loc, m, rot=(0, 0, 0), round_=0.3):
    """Rounded box (pillow shape): bevel + subdivision."""
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=[math.radians(a) for a in rot])
    o = bpy.context.active_object
    o.scale = size
    _select(o)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bv = o.modifiers.new("round", "BEVEL")
    bv.width = min(size) * round_
    bv.segments = 1
    return _finish(o, name, m, None, sub=2)


LOW = [False]


def ball(name, radius, loc, m, scale=(1, 1, 1), segs=24, rings=16, rot=(0, 0, 0), sub=1, smooth=True):
    if LOW[0]:
        segs = min(segs, 10)
        rings = min(rings, 6)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segs, ring_count=rings, radius=radius, location=loc,
                                         rotation=[math.radians(a) for a in rot])
    return _finish(bpy.context.active_object, name, m, scale, smooth=smooth, sub=sub)


def ico(name, radius, loc, m, scale=(1, 1, 1), sub=2, lumpy=0.0, smooth=True, seed=0, chips=0.0):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=sub, radius=radius, location=loc)
    return _finish(bpy.context.active_object, name, m, scale, smooth=smooth, lumpy=lumpy, seed=seed, chips=chips)


def cyl(name, radius, depth, loc, m, rot=(0, 0, 0), verts=12, scale=None, smooth=True, bevel=0.0):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc,
                                        rotation=[math.radians(a) for a in rot])
    o = _finish(bpy.context.active_object, name, m, scale, bevel=bevel)
    if smooth and bevel == 0:
        _select(o)
        try:
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
        except Exception:
            bpy.ops.object.shade_smooth()
    return o


def cone(name, r1, r2, depth, loc, m, rot=(0, 0, 0), verts=12, smooth=True, sub=0):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc,
                                    rotation=[math.radians(a) for a in rot])
    o = _finish(bpy.context.active_object, name, m, sub=sub)
    if smooth and sub == 0:
        _select(o)
        try:
            bpy.ops.object.shade_smooth_by_angle(angle=math.radians(40))
        except Exception:
            bpy.ops.object.shade_smooth()
    return o


def tube(name, points, radius, m, verts=16, taper=1.0):
    """A smooth tube through points (for necks, tails, roots): a chain of cylinders + joint balls."""
    objs = []
    for i in range(len(points) - 1):
        a = np.array(points[i], float)
        b = np.array(points[i + 1], float)
        d = b - a
        ln = float(np.linalg.norm(d))
        r = radius * (1 - (1 - taper) * i / max(len(points) - 1, 1))
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=ln, location=tuple((a + b) / 2))
        o = bpy.context.active_object
        o.rotation_mode = "QUATERNION"
        z = np.array([0, 0, 1.0])
        dn = d / ln
        axis = np.cross(z, dn)
        s = float(np.linalg.norm(axis))
        ang = math.atan2(s, float(np.dot(z, dn)))
        if s > 1e-6:
            axis = axis / s
            o.rotation_quaternion = (math.cos(ang / 2), *(axis * math.sin(ang / 2)))
        objs.append(_finish(o, "%s_seg%d" % (name, i), m, smooth=True))
        objs.append(ball("%s_joint%d" % (name, i), r, tuple(b), m, segs=verts, rings=max(8, verts // 2), sub=0))
    return objs


def eye(name, r, loc, look=(0, 1, 0)):
    """Glossy eye with a little catch-light."""
    e = ball(name, r, loc, mat("eye", "#120c08", 0.08, kind=None, spec=0.9), segs=12, rings=8, sub=0)
    hl = ball(name + "_hl", r * 0.32, (loc[0] + look[0] * r * 0.6 + r * 0.25 * (1 if loc[0] >= 0 else -1) * 0.0,
                                      loc[1] + look[1] * r * 0.8, loc[2] + r * 0.45),
              mat("eye_hl", "#ffffff", 0.2, emit="#ffffff", kind=None), segs=8, rings=5, sub=0)
    return [e, hl]


def rig(name, bones):
    arm = bpy.data.armatures.new(name + "_arm")
    obj = bpy.data.objects.new(name, arm)
    bpy.context.scene.collection.objects.link(obj)
    _select(obj)
    bpy.ops.object.mode_set(mode="EDIT")
    for bname, head, tail, parent in bones:
        eb = arm.edit_bones.new(bname)
        eb.head = head
        eb.tail = tail
        if parent:
            eb.parent = arm.edit_bones[parent]
    bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def attach(objs, armature, bone):
    bpy.context.view_layer.update()
    for o in objs:
        mw = o.matrix_world.copy()
        o.parent = armature
        o.parent_type = "BONE"
        o.parent_bone = bone
        bpy.context.view_layer.update()
        o.matrix_world = mw


def anim(armature, name, keys, length):
    """keys: {bone: [(frame, (rx, ry, rz) degrees, (lx, ly, lz) or None), ...]}"""
    ad = armature.animation_data_create()
    act = bpy.data.actions.new(name)
    ad.action = act
    for bname, frames in keys.items():
        pb = armature.pose.bones[bname]
        pb.rotation_mode = "XYZ"
        for f, rot, loc in frames:
            pb.rotation_euler = [math.radians(a) for a in rot]
            pb.keyframe_insert("rotation_euler", frame=f)
            if loc is not None:
                pb.location = loc
                pb.keyframe_insert("location", frame=f)
    track = ad.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 1, act)
    try:
        if len(act.slots) > 0:
            strip.action_slot = act.slots[0]
    except Exception:
        pass
    strip.frame_end = max(strip.frame_end, length)
    ad.action = None
    for pb in armature.pose.bones:
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)


def _merge(groups):
    """Bakes modifiers and joins the meshes of each group into one object (fewer draw calls)."""
    for prefix, objs in groups.items():
        if len(objs) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.convert(target="MESH")
        bpy.ops.object.join()
        bpy.context.view_layer.objects.active.name = prefix


def export(name, animated=False):
    LOW[0] = False
    if animated:
        groups = {}
        for o in list(bpy.context.scene.objects):
            if o.type == "MESH" and o.parent is not None and o.parent_type == "BONE":
                groups.setdefault("part_" + o.parent_bone, []).append(o)
        _merge(groups)
    else:
        groups = {}
        for o in list(bpy.context.scene.objects):
            if o.type != "MESH":
                continue
            # the bath keeps its stage groups apart (they appear one by one in the game)
            key = o.name.split("_")[0] if name == "bath" else name
            groups.setdefault(key, []).append(o)
        _merge(groups)
    path = os.path.join(OUT, name + ".glb")
    kwargs = dict(filepath=path, export_format="GLB", export_apply=True, export_yup=True)
    if animated:
        kwargs["export_animations"] = True
        kwargs["export_animation_mode"] = "NLA_TRACKS"
    else:
        kwargs["export_animations"] = False
    try:
        bpy.ops.export_scene.gltf(**kwargs)
    except TypeError:
        kwargs.pop("export_animation_mode", None)
        bpy.ops.export_scene.gltf(**kwargs)
    print("exported", path)


# ---------------------------------------------------------------- palette

def M():
    return {
        "fur": mat("fur", "#9a6b3f", 0.95, kind="fur", tex=1024),
        "fur_dark": mat("fur_dark", "#6e4a2a", 0.95, kind="fur", tex=1024),
        "fur_light": mat("fur_light", "#bf9264", 0.95, kind="fur", tex=1024),
        "muzzle": mat("muzzle", "#5a3a22", 0.8, kind="fur"),
        "claw": mat("claw", "#4a3a2e", 0.28, kind="wood", spec=0.8),
        "nose": mat("nose", "#24160e", 0.35, kind=None, spec=0.7),
        "pad": mat("pad", "#3a2a24", 0.6, kind="skin", tex=512),
        "toe": mat("toe_skin", "#4a3226", 0.85, kind="skin", tex=512, spec=0.2),
        "wood": mat("wood", "#8a5a32", 0.8, kind="wood"),
        "wood_light": mat("wood_light", "#b07a45", 0.75, kind="plank"),
        "wood_dark": mat("wood_dark", "#5e3c20", 0.85, kind="wood"),
        "bark": mat("bark", "#5a3d26", 0.95, kind="bark"),
        "cloth_a": mat("cloth_a", "#ecdcb4", 0.9, kind="cloth"),
        "stripes": mat("cloth_stripes", "#d9663a", 0.9, kind="stripes"),
        "yuzu": mat("yuzu", "#f6c330", 0.45, kind="skin"),
        "leaf": mat("leaf", "#4f8a3c", 0.8, kind="leaf", tex=512),
        "leaf_dark": mat("leaf_dark", "#3c6e2f", 0.8, kind="leaf", tex=512),
        "leaf_light": mat("leaf_light", "#6aa548", 0.8, kind="leaf", tex=512),
        "stone": mat("stone", "#8f897f", 0.9, kind="stone"),
        "stone_dark": mat("stone_dark", "#6d675d", 0.9, kind="stone"),
        "moss": mat("moss", "#5f8a3a", 0.95, kind="leaf"),
        "water": mat("water", "#5aa9d6", 0.05, alpha=0.7, kind=None),
        "lantern": mat("lantern", "#ffd27a", 0.5, emit="#ffb84a", kind=None),
        "iron": mat("iron", "#3c3a38", 0.5, metal=0.7, kind=None),
        "gold": mat("gold", "#e8b84a", 0.3, metal=0.85, kind=None),
        "grey": mat("heron_grey", "#97a3b2", 0.85, kind="feather"),
        "grey_dark": mat("heron_grey_dark", "#6f7b8a", 0.85, kind="feather"),
        "white": mat("white", "#e9edf1", 0.85, kind="feather"),
        "beak": mat("beak", "#e6b43c", 0.4, kind=None, spec=0.6),
        "leg": mat("leg", "#6c6050", 0.7, kind="skin"),
        "blue": mat("kf_blue", "#2a8fd6", 0.45, kind="feather"),
        "blue_dark": mat("kf_blue_dark", "#1b5f9c", 0.45, kind="feather"),
        "orange": mat("kf_orange", "#f08a2a", 0.7, kind="feather"),
        "red": mat("red_feet", "#d0482c", 0.6, kind=None),
        "monkey": mat("monkey", "#e07a22", 0.95, kind="fur"),
        "monkey_face": mat("monkey_face", "#f6c48a", 0.7, kind="skin"),
        "shell": mat("shell", "#4f7f38", 0.55, kind="shell"),
        "shell_rim": mat("shell_rim", "#8fb267", 0.6, kind="skin"),
        "skin": mat("turtle_skin", "#9bc26a", 0.7, kind="skin"),
        "duck": mat("duck", "#f8db52", 0.95, kind="fur"),
        "duck_beak": mat("duck_beak", "#f39a2c", 0.5, kind=None),
        "reed": mat("reed", "#5f8f3f", 0.8, kind="plain"),
        "cattail": mat("cattail", "#6e4628", 0.95, kind="fur"),
        "paper": mat("paper", "#ffcf8a", 0.6, emit="#ff9a40", kind=None),
    }


# ---------------------------------------------------------------- creatures

def _aim(d):
    """Euler degrees (pitch, 0, yaw) that turn a +Y-elongated shape to point along d."""
    dx, dy, dz = d
    yaw = math.degrees(math.atan2(-dx, dy))
    pitch = math.degrees(math.atan2(dz, math.hypot(dx, dy)))
    return (pitch, 0, yaw)


def _norm(v):
    v = np.array(v, float)
    return v / float(np.linalg.norm(v))


def build_paws():
    """First-person front paws, laid out like a shooter's view model: the forearms come in from the
    lower corners and angle toward the centre, so the hands - not the arms - fill the view.
    Origin = camera. Bones per side: arm (elbow->wrist), hand (wrist->knuckles) and four
    two-joint fingers f0..f3; all motion is procedural (scripts/paws_rig.gd), the baked clips
    are only a fallback."""
    reset()
    m = M()
    m["toe"] = mat("toe_skin", "#3b2a20", 0.8, kind="skin", tex=512, spec=0.25)
    m["claw"] = mat("claw", "#1f1611", 0.72, kind="skin", spec=0.2)
    m["pad"] = mat("pad", "#2a1d17", 0.65, kind="skin", tex=512)
    layout = {}
    bones = []
    for side, sx in (("R", 1), ("L", -1)):
        E = np.array((0.27 * sx, 0.0, -0.37))
        W = np.array((0.145 * sx, 0.29, -0.262))
        dh = _norm((-0.06 * sx, 1.0, 0.03))
        K = W + dh * 0.095
        side_v = _norm(np.cross(dh, (0, 0, 1)))       # points to the paw's right in view
        fingers = []
        for i in range(4):
            k = i - 1.5
            base = K + side_v * (k * 0.029) * sx * -1 + np.array((0, 0, -0.004 * abs(k)))
            ang = math.radians(k * 9.0 * sx)
            fd = np.array((dh[0] * math.cos(ang) - dh[1] * math.sin(ang), dh[0] * math.sin(ang) + dh[1] * math.cos(ang), dh[2] - 0.12))
            fd = _norm(fd)
            ln = 0.066 * (1.0 - abs(k) * 0.12)
            fingers.append((base, fd, ln))
        layout[side] = (E, W, dh, K, fingers, sx)
        bones.append(("arm_" + side, tuple(E), tuple(W), None))
        bones.append(("hand_" + side, tuple(W), tuple(K), "arm_" + side))
        for i, (base, fd, ln) in enumerate(fingers):
            bones.append(("f%d_%s" % (i, side), tuple(base), tuple(base + fd * ln), "hand_" + side))
    arm = rig("PawsRig", bones)
    for side, (E, W, dh, K, fingers, sx) in layout.items():
        da = _norm(W - E)
        mid = E + (W - E) * 0.45 + np.array((0, 0, 0.012))
        fore = []
        # forearm: thick at the elbow, slimmer at the wrist, with a soft muscle bulge
        fore += tube("fore_" + side, [tuple(E), tuple(mid), tuple(W - da * 0.02)], 0.058, m["fur"], verts=22, taper=0.74)
        fore.append(ball("elbow_" + side, 0.058, tuple(E), m["fur"], scale=(1, 1.25, 1), rot=_aim(da), segs=20, rings=12))
        fore.append(ball("bulge_" + side, 0.053, tuple(mid + np.array((0.004 * sx, 0, 0.006))), m["fur"], scale=(1.05, 1.5, 0.95), rot=_aim(da), segs=20, rings=12))
        attach(fore, arm, "arm_" + side)
        hand = []
        hand.append(ball("cuff_" + side, 0.045, tuple(W), m["fur_light"], scale=(1.12, 0.75, 0.92), rot=_aim(dh), segs=20, rings=12))
        pc = W + dh * 0.05
        hand.append(ball("palm_" + side, 0.05, tuple(pc + np.array((0, 0, 0.002))), m["fur_dark"], scale=(1.32, 1.12, 0.5), rot=_aim(dh), segs=22, rings=14))
        hand.append(ball("heel_" + side, 0.03, tuple(W + dh * 0.025 + np.array((0, 0, -0.022))), m["pad"], scale=(1.3, 1.0, 0.45), rot=_aim(dh), segs=14, rings=8))
        hand.append(ball("pad_" + side, 0.036, tuple(pc + dh * 0.012 + np.array((0, 0, -0.024))), m["pad"], scale=(1.35, 0.85, 0.36), rot=_aim(dh), segs=16, rings=8))
        attach(hand, arm, "hand_" + side)
        for i, (base, fd, ln) in enumerate(fingers):
            f = []
            r = 0.0205 * (1.0 - abs(i - 1.5) * 0.06)
            # furred first knuckle, then bare dark skin, then a broad, blunt, hoof-like nail
            f.append(ball("prox_%s%d" % (side, i), r * 1.15, tuple(base + fd * ln * 0.18), m["fur_dark"], scale=(1, 1.45, 0.86), rot=_aim(fd), segs=16, rings=10))
            f.append(ball("dist_%s%d" % (side, i), r, tuple(base + fd * ln * 0.55 + np.array((0, 0, -0.002))), m["toe"], scale=(1, 1.5, 0.82), rot=_aim(fd), segs=16, rings=10))
            f.append(ball("tpad_%s%d" % (side, i), r * 0.72, tuple(base + fd * ln * 0.58 + np.array((0, 0, -r * 0.62))), m["pad"], scale=(1, 1.3, 0.5), rot=_aim(fd), segs=10, rings=6))
            nd = _norm(fd + np.array((0, 0, -0.35)))
            f.append(ball("nail_%s%d" % (side, i), r * 0.95, tuple(base + fd * ln * 0.9 + np.array((0, 0, 0.001))), m["claw"], scale=(1.12, 1.45, 0.55), rot=_aim(nd), segs=16, rings=10))
            attach(f, arm, "f%d_%s" % (i, side))
    keys = {}
    def both(name, kr, kl):
        keys.setdefault(name, {})
        keys[name]["arm_R"] = kr
        keys[name]["arm_L"] = kl
    both("idle", [(1, (0, 0, 0), (0, 0, 0)), (30, (2, 0, 0), (0, 0, 0.008)), (60, (0, 0, 0), (0, 0, 0))],
         [(1, (0, 0, 0), (0, 0, 0)), (30, (-2, 0, 0), (0, 0, -0.006)), (60, (0, 0, 0), (0, 0, 0))])
    both("walk", [(1, (8, 0, 0), (0, 0, 0.02)), (12, (-8, 0, 0), (0, 0, -0.01)), (24, (8, 0, 0), (0, 0, 0.02))],
         [(1, (-8, 0, 0), (0, 0, -0.01)), (12, (8, 0, 0), (0, 0, 0.02)), (24, (-8, 0, 0), (0, 0, -0.01))])
    both("dig", [(1, (0, 0, 0), (0, 0, 0)), (3, (28, 0, -6), (0, -0.05, 0.06)), (6, (-30, 0, 4), (0, 0.10, -0.04)), (10, (0, 0, 0), (0, 0, 0))],
         [(1, (0, 0, 0), (0, 0, 0)), (4, (24, 0, 6), (0, -0.04, 0.05)), (7, (-28, 0, -4), (0, 0.09, -0.04)), (10, (0, 0, 0), (0, 0, 0))])
    both("swim", [(1, (-20, 0, -10), (0, 0.05, 0)), (10, (25, 0, 15), (0, -0.05, 0)), (20, (-20, 0, -10), (0, 0.05, 0))],
         [(1, (25, 0, -15), (0, -0.05, 0)), (10, (-20, 0, 10), (0, 0.05, 0)), (20, (25, 0, -15), (0, -0.05, 0))])
    lens = {"idle": 60, "walk": 24, "dig": 10, "swim": 20}
    for nm, k in keys.items():
        anim(arm, nm, k, lens[nm])
    export("paws", True)


def build_capybara():
    """Full capybara for the bath, the title and the ending. Animations: idle, soak."""
    reset()
    m = M()
    arm = rig("CapyRig", [
        ("body", (0, -0.25, 0.30), (0, 0.15, 0.32), None),
        ("head", (0, 0.20, 0.42), (0, 0.45, 0.44), "body"),
    ])
    body = [
        ball("body", 0.33, (0, -0.04, 0.36), m["fur"], scale=(0.84, 1.3, 0.8)),
        ball("rump", 0.28, (0, -0.32, 0.37), m["fur"], scale=(0.95, 0.85, 0.95)),
        ball("belly", 0.25, (0, 0.0, 0.25), m["fur_light"], scale=(0.8, 1.25, 0.55)),
        ball("chest", 0.21, (0, 0.24, 0.40), m["fur"], scale=(0.95, 0.9, 1.05)),
        ball("tail", 0.04, (0, -0.56, 0.42), m["fur_dark"], segs=10, rings=6),
    ]
    for lx, ly, front in ((0.17, 0.22, 1), (-0.17, 0.22, 1), (0.18, -0.30, 0), (-0.18, -0.30, 0)):
        body.append(cone("leg", 0.075 if front else 0.09, 0.055, 0.24, (lx, ly, 0.13), m["fur_dark"], verts=12, sub=1))
        body.append(ball("foot", 0.06, (lx, ly + 0.03, 0.025), m["fur_dark"], scale=(1.0, 1.4, 0.45), segs=10, rings=6))
        for t in range(3):
            body.append(ball("toe", 0.018, (lx + (t - 1) * 0.03, ly + 0.11, 0.02), m["pad"], segs=8, rings=5, sub=0))
    head = [
        rbox("head", (0.27, 0.34, 0.25), (0, 0.44, 0.50), m["fur"], rot=(-6, 0, 0), round_=0.35),
        rbox("muzzle", (0.25, 0.17, 0.19), (0, 0.61, 0.465), m["muzzle"], round_=0.4),
        ball("nose", 0.045, (0, 0.695, 0.505), m["nose"], scale=(1.5, 0.45, 0.75), segs=12, rings=8, sub=0),
        ball("cheek_l", 0.07, (0.11, 0.5, 0.45), m["fur"], scale=(0.7, 1.1, 0.8)),
        ball("cheek_r", 0.07, (-0.11, 0.5, 0.45), m["fur"], scale=(0.7, 1.1, 0.8)),
        ball("ear_l", 0.05, (0.105, 0.33, 0.635), m["fur_dark"], scale=(1, 0.45, 0.9), segs=12, rings=8),
        ball("ear_r", 0.05, (-0.105, 0.33, 0.635), m["fur_dark"], scale=(1, 0.45, 0.9), segs=12, rings=8),
        cyl("mouth", 0.004, 0.09, (0, 0.687, 0.43), m["nose"], rot=(0, 90, 0), verts=6),
    ]
    head += eye("eye_l", 0.03, (0.128, 0.5, 0.565), look=(0.4, 0.8, 0))
    head += eye("eye_r", 0.03, (-0.128, 0.5, 0.565), look=(-0.4, 0.8, 0))
    attach(body, arm, "body")
    attach(head, arm, "head")
    anim(arm, "idle", {
        "body": [(1, (0, 0, 0), (0, 0, 0)), (40, (0, 0, 0), (0, 0, 0.012)), (80, (0, 0, 0), (0, 0, 0))],
        "head": [(1, (0, 0, 0), None), (20, (-4, 0, 6), None), (50, (2, 0, -5), None), (80, (0, 0, 0), None)],
    }, 80)
    anim(arm, "soak", {
        "body": [(1, (0, 0, 0), (0, 0, 0)), (50, (2, 0, 0), (0, 0, 0.02)), (100, (0, 0, 0), (0, 0, 0))],
        "head": [(1, (8, 0, 0), None), (50, (12, 0, 3), None), (100, (8, 0, 0), None)],
    }, 100)
    export("capybara", True)


def build_heron():
    reset()
    m = M()
    arm = rig("HeronRig", [
        ("body", (0, 0, 0.75), (0, 0.1, 0.8), None),
        ("neck", (0, 0.12, 0.9), (0, 0.15, 1.2), "body"),
        ("head", (0, 0.15, 1.22), (0, 0.30, 1.25), "neck"),
    ])
    body = [
        ball("body", 0.2, (0, 0, 0.8), m["grey"], scale=(0.8, 1.35, 0.85)),
        ball("chest", 0.15, (0, 0.13, 0.8), m["white"], scale=(0.75, 0.75, 1.05)),
        ball("wing_l", 0.17, (0.12, -0.04, 0.82), m["grey_dark"], scale=(0.3, 1.35, 0.7)),
        ball("wing_r", 0.17, (-0.12, -0.04, 0.82), m["grey_dark"], scale=(0.3, 1.35, 0.7)),
        cone("tail", 0.1, 0.02, 0.26, (0, -0.33, 0.76), m["grey_dark"], rot=(100, 0, 0), verts=10, sub=1),
    ]
    for sx in (0.06, -0.06):
        body += tube("leg", [(sx, 0, 0.66), (sx, 0.02, 0.36), (sx, 0.0, 0.03)], 0.014, m["leg"], verts=8)
        for a in (-25, 0, 25):
            body.append(cyl("toe", 0.009, 0.12, (sx + math.sin(math.radians(a)) * 0.05, 0.05 * math.cos(math.radians(a)), 0.012),
                            m["leg"], rot=(90, 0, -a), verts=6))
    neck = tube("neck", [(0, 0.13, 0.9), (0, 0.19, 1.0), (0, 0.13, 1.1), (0, 0.16, 1.2)], 0.045, m["white"], verts=12, taper=0.7)
    head = [
        ball("head", 0.068, (0, 0.17, 1.25), m["grey"], scale=(0.85, 1.25, 0.9)),
        ball("cap", 0.06, (0, 0.15, 1.285), m["grey_dark"], scale=(0.85, 1.25, 0.45)),
        cone("crest", 0.018, 0.002, 0.18, (0, 0.03, 1.29), m["nose"], rot=(-105, 0, 0), verts=8),
        cone("beak", 0.022, 0.002, 0.24, (0, 0.33, 1.24), m["beak"], rot=(-92, 0, 0), verts=10),
    ]
    head += eye("eye_l", 0.013, (0.05, 0.215, 1.265), look=(0.5, 0.6, 0))
    head += eye("eye_r", 0.013, (-0.05, 0.215, 1.265), look=(-0.5, 0.6, 0))
    attach(body, arm, "body")
    attach(neck, arm, "neck")
    attach(head, arm, "head")
    anim(arm, "idle", {
        "neck": [(1, (0, 0, 0), None), (30, (6, 0, 4), None), (60, (-3, 0, -4), None), (90, (0, 0, 0), None)],
        "head": [(1, (0, 0, 0), None), (40, (0, 0, 12), None), (50, (10, 0, 12), None), (60, (0, 0, 12), None), (90, (0, 0, 0), None)],
    }, 90)
    export("heron", True)


def small_rig(name):
    return rig(name, [
        ("body", (0, 0, 0.0), (0, 0.05, 0.02), None),
        ("head", (0, 0.04, 0.08), (0, 0.10, 0.09), "body"),
    ])


def bob_anims(arm, height=0.02, tilt=10):
    anim(arm, "idle", {
        "body": [(1, (0, 0, 0), (0, 0, 0)), (12, (0, 0, 0), (0, 0, height)), (24, (0, 0, 0), (0, 0, 0)), (48, (0, 0, 0), (0, 0, 0))],
        "head": [(1, (0, 0, 0), None), (24, (0, 0, tilt), None), (36, (0, -tilt, -tilt), None), (48, (0, 0, 0), None)],
    }, 48)


def build_kingfisher():
    reset()
    LOW[0] = True
    m = M()
    arm = small_rig("KingfisherRig")
    body = [
        ball("body", 0.06, (0, 0, 0.06), m["blue"], scale=(0.9, 1.3, 1.0)),
        ball("belly", 0.05, (0, 0.02, 0.045), m["orange"], scale=(0.85, 1.0, 0.8)),
        ball("wing_l", 0.045, (0.045, -0.015, 0.065), m["blue_dark"], scale=(0.35, 1.3, 0.75)),
        ball("wing_r", 0.045, (-0.045, -0.015, 0.065), m["blue_dark"], scale=(0.35, 1.3, 0.75)),
        cone("tail", 0.022, 0.012, 0.08, (0, -0.095, 0.05), m["blue_dark"], rot=(110, 0, 0), verts=8, sub=1),
        ball("foot_l", 0.01, (0.02, 0.02, 0.005), m["red"], scale=(1, 1.6, 0.6), segs=8, rings=5, sub=0),
        ball("foot_r", 0.01, (-0.02, 0.02, 0.005), m["red"], scale=(1, 1.6, 0.6), segs=8, rings=5, sub=0),
    ]
    head = [
        ball("head", 0.046, (0, 0.06, 0.12), m["blue"]),
        ball("throat", 0.025, (0, 0.085, 0.1), m["white"], scale=(1, 0.8, 0.8)),
        ball("cheek_l", 0.018, (0.032, 0.08, 0.112), m["orange"], scale=(0.6, 1.3, 0.8)),
        ball("cheek_r", 0.018, (-0.032, 0.08, 0.112), m["orange"], scale=(0.6, 1.3, 0.8)),
        cone("beak", 0.012, 0.001, 0.095, (0, 0.145, 0.117), m["nose"], rot=(-92, 0, 0), verts=8),
    ]
    head += eye("eye_l", 0.008, (0.034, 0.088, 0.132), look=(0.5, 0.6, 0))
    head += eye("eye_r", 0.008, (-0.034, 0.088, 0.132), look=(-0.5, 0.6, 0))
    attach(body, arm, "body")
    attach(head, arm, "head")
    bob_anims(arm, 0.015, 14)
    export("kingfisher", True)


def build_monkey():
    reset()
    LOW[0] = True
    m = M()
    arm = small_rig("MonkeyRig")
    body = [ball("body", 0.07, (0, 0, 0.07), m["monkey"], scale=(1.0, 0.9, 1.2)),
            ball("tummy", 0.05, (0, 0.03, 0.065), m["monkey_face"], scale=(0.9, 0.6, 1.1))]
    body += tube("tail", [(0, -0.06, 0.04), (0, -0.12, 0.06), (0, -0.14, 0.13), (0, -0.1, 0.17), (0, -0.07, 0.14)], 0.012, m["monkey"], verts=8, taper=0.6)
    for sx in (1, -1):
        body += tube("arm", [(0.06 * sx, 0.0, 0.11), (0.08 * sx, 0.05, 0.06), (0.05 * sx, 0.08, 0.04)], 0.014, m["monkey"], verts=8)
        body.append(ball("hand", 0.017, (0.05 * sx, 0.085, 0.04), m["monkey_face"], segs=8, rings=6))
        body.append(ball("leg", 0.028, (0.045 * sx, 0.04, 0.012), m["monkey"], scale=(0.9, 1.4, 0.6)))
    head = [
        ball("head", 0.06, (0, 0.03, 0.17), m["monkey"]),
        ball("face", 0.044, (0, 0.068, 0.163), m["monkey_face"], scale=(1, 0.6, 0.9)),
        ball("snout", 0.022, (0, 0.092, 0.152), m["monkey_face"], scale=(1.2, 0.8, 0.8)),
        ball("ear_l", 0.02, (0.062, 0.02, 0.18), m["monkey_face"], scale=(0.5, 1, 1)),
        ball("ear_r", 0.02, (-0.062, 0.02, 0.18), m["monkey_face"], scale=(0.5, 1, 1)),
        ball("tuft", 0.025, (0, 0.03, 0.225), m["monkey"], scale=(1, 0.8, 0.6)),
    ]
    head += eye("eye_l", 0.009, (0.018, 0.098, 0.18))
    head += eye("eye_r", 0.009, (-0.018, 0.098, 0.18))
    attach(body, arm, "body")
    attach(head, arm, "head")
    bob_anims(arm, 0.02, 12)
    export("orange_monkey", True)


def build_turtle():
    reset()
    LOW[0] = True
    m = M()
    arm = small_rig("TurtleRig")
    body = [
        ball("shell", 0.1, (0, 0, 0.05), m["shell"], scale=(1.0, 1.25, 0.62), segs=18, rings=10),
        ball("rim", 0.105, (0, 0, 0.04), m["shell_rim"], scale=(1.02, 1.27, 0.22), segs=18, rings=8),
        ball("tailtip", 0.015, (0, -0.13, 0.03), m["skin"], scale=(1, 2, 0.8), segs=8, rings=5),
    ]
    for lx, ly in ((0.085, 0.08), (-0.085, 0.08), (0.085, -0.08), (-0.085, -0.08)):
        body.append(ball("leg", 0.03, (lx, ly, 0.02), m["skin"], scale=(1.2, 1.3, 0.6)))
    head = [
        ball("neck", 0.025, (0, 0.12, 0.045), m["skin"], scale=(1, 1.6, 0.9)),
        ball("head", 0.036, (0, 0.16, 0.055), m["skin"], scale=(0.95, 1.3, 0.9)),
        cyl("smile", 0.002, 0.03, (0, 0.205, 0.048), m["nose"], rot=(0, 90, 0), verts=6),
    ]
    head += eye("eye_l", 0.008, (0.025, 0.18, 0.07), look=(0.5, 0.6, 0))
    head += eye("eye_r", 0.008, (-0.025, 0.18, 0.07), look=(-0.5, 0.6, 0))
    attach(body, arm, "body")
    attach(head, arm, "head")
    anim(arm, "idle", {
        "body": [(1, (0, 0, 0), (0, 0, 0)), (48, (0, 0, 0), (0, 0, 0))],
        "head": [(1, (0, 0, 0), (0, 0, 0)), (16, (0, 0, 0), (0, -0.03, 0)), (32, (0, 0, 15), (0, 0, 0)), (48, (0, 0, 0), (0, 0, 0))],
    }, 48)
    export("turtle", True)


def build_duckling():
    reset()
    LOW[0] = True
    m = M()
    arm = small_rig("DuckRig")
    body = [
        ball("body", 0.06, (0, 0, 0.06), m["duck"], scale=(0.95, 1.2, 0.9)),
        ball("wing_l", 0.03, (0.058, -0.01, 0.07), m["duck"], scale=(0.4, 1.2, 0.8)),
        ball("wing_r", 0.03, (-0.058, -0.01, 0.07), m["duck"], scale=(0.4, 1.2, 0.8)),
        cone("tail", 0.02, 0.004, 0.04, (0, -0.075, 0.08), m["duck"], rot=(120, 0, 0), verts=8, sub=1),
        ball("foot_l", 0.014, (0.025, 0.02, 0.005), m["duck_beak"], scale=(1.2, 1.6, 0.4), segs=8, rings=5, sub=0),
        ball("foot_r", 0.014, (-0.025, 0.02, 0.005), m["duck_beak"], scale=(1.2, 1.6, 0.4), segs=8, rings=5, sub=0),
    ]
    head = [
        ball("head", 0.046, (0, 0.05, 0.13), m["duck"]),
        rbox("beak", (0.04, 0.045, 0.014), (0, 0.098, 0.122), m["duck_beak"], round_=0.45),
        ball("tuft", 0.012, (0, 0.04, 0.178), m["duck"], scale=(0.6, 1.4, 1.2)),
    ]
    head += eye("eye_l", 0.008, (0.03, 0.08, 0.145), look=(0.5, 0.6, 0))
    head += eye("eye_r", 0.008, (-0.03, 0.08, 0.145), look=(-0.5, 0.6, 0))
    attach(body, arm, "body")
    attach(head, arm, "head")
    bob_anims(arm, 0.025, 10)
    export("duckling", True)


# ---------------------------------------------------------------- props

def build_stall():
    reset()
    m = M()
    for sx in (-1.1, 1.1):
        for sy in (-0.5, 0.5):
            cyl("post", 0.065, 2.25, (sx, sy, 1.12), m["bark"], verts=10)
    box("counter_top", (2.45, 0.82, 0.08), (0, 0.3, 0.95), m["wood_light"], bevel=0.02)
    for i in range(7):
        box("counter_plank%d" % i, (0.33, 0.06, 0.86), (-1.0 + i * 0.333, 0.68, 0.46), m["wood"], bevel=0.012)
    box("counter_back", (2.3, 0.66, 0.86), (0, 0.3, 0.45), m["wood_dark"])
    # striped canvas awning (one sheet with thickness) and a scalloped valance
    bpy.ops.mesh.primitive_plane_add(size=1, location=(0, 0.1, 2.3), rotation=(math.radians(-12), 0, 0))
    canvas = bpy.context.active_object
    canvas.scale = (2.5, 1.6, 1)
    _select(canvas)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    sol = canvas.modifiers.new("thick", "SOLIDIFY")
    sol.thickness = 0.03
    _finish(canvas, "awning", m["stripes"])
    for i in range(8):
        x = -1.2 + i * 0.3 + 0.15
        col = mat("cloth_b", "#d9663a", 0.9, kind="cloth") if i % 2 else m["cloth_a"]
        ball("scallop%d" % i, 0.15, (x, 0.865, 2.15), col, scale=(1.0, 0.1, 0.5), segs=16, rings=8, sub=0)
    box("ridge", (2.5, 0.1, 0.1), (0, -0.62, 2.45), m["wood_dark"], bevel=0.02)
    # crate of yuzu, loose fruit and a hanging sign
    box("crate", (0.48, 0.34, 0.16), (-0.72, 0.33, 1.07), m["wood"], bevel=0.015)
    random.seed(9)
    for i in range(7):
        x = -0.88 + (i % 4) * 0.1 + random.uniform(-0.02, 0.02)
        y = 0.26 + (i // 4) * 0.13
        ball("yuzu%d" % i, 0.062, (x, y, 1.17), m["yuzu"], segs=12, rings=8, sub=0)
        ball("yleaf%d" % i, 0.02, (x + 0.02, y, 1.235), m["leaf"], scale=(1.4, 0.6, 0.3), segs=6, rings=4, sub=0)
    for i, (x, y) in enumerate(((0.62, 0.35), (0.78, 0.28), (0.7, 0.45))):
        ball("yuzu_loose%d" % i, 0.065, (x, y, 1.055), m["yuzu"], segs=12, rings=8, sub=0)
    box("sign", (0.95, 0.05, 0.32), (0, 0.74, 1.76), m["wood_light"], bevel=0.015)
    ball("sign_yuzu", 0.1, (0, 0.78, 1.76), m["yuzu"], segs=12, rings=8)
    ball("sign_leaf", 0.04, (0.07, 0.79, 1.85), m["leaf"], scale=(1.5, 0.4, 0.6), segs=8, rings=5)
    export("stall")


def build_perch():
    reset()
    m = M()
    cyl("post", 0.075, 1.95, (0, 0, 0.97), m["bark"], verts=10)
    cyl("bar_top", 0.042, 1.35, (0, 0, 1.75), m["wood"], rot=(0, 90, 0), verts=10)
    cyl("bar_low", 0.042, 0.95, (0, 0, 1.15), m["wood"], rot=(0, 90, 0), verts=10)
    ico("base", 0.42, (0, 0, 0.02), m["stone"], scale=(1.0, 1.0, 0.3), sub=2, lumpy=0.06, seed=3)
    ico("leaves", 0.24, (0.6, 0, 1.86), m["leaf"], sub=2, lumpy=0.07, seed=4)
    ico("leaves2", 0.16, (-0.62, 0.05, 1.8), m["leaf_light"], sub=2, lumpy=0.05, seed=5)
    export("perch")


def build_bath():
    reset()
    m = M()
    # Stage1: a ring of rounded river stones, two sizes
    n = 18
    random.seed(2)
    for i in range(n):
        a = i / n * math.tau
        r = 2.2 + random.uniform(-0.05, 0.08)
        ico("Stage1_stone%d" % i, 0.33 + random.uniform(-0.04, 0.05), (math.cos(a) * r, math.sin(a) * r, 0.08),
            m["stone"] if i % 3 else m["stone_dark"], scale=(1.25, 1.0, 0.6), sub=2, lumpy=0.08, seed=10 + i)
        if i % 3 == 0:
            ico("Stage1_moss%d" % i, 0.16, (math.cos(a) * r, math.sin(a) * r, 0.27), m["moss"], scale=(1.2, 1, 0.3), sub=1, lumpy=0.03, seed=40 + i)
    # Stage2: a plank deck and a paper lantern on a post
    for i in range(6):
        box("Stage2_board%d" % i, (0.26, 1.65, 0.07), (2.9 + i * 0.28, 0, 0.05), m["wood_light"], bevel=0.015)
    box("Stage2_beam_a", (1.75, 0.1, 0.08), (3.6, 0.65, -0.01), m["wood_dark"])
    box("Stage2_beam_b", (1.75, 0.1, 0.08), (3.6, -0.65, -0.01), m["wood_dark"])
    cyl("Stage2_lpost", 0.05, 1.6, (3.6, 1.1, 0.8), m["bark"], verts=8)
    box("Stage2_larm", (0.06, 0.4, 0.06), (3.6, 1.0, 1.58), m["wood_dark"])
    ball("Stage2_lantern", 0.13, (3.6, 0.85, 1.36), m["paper"], scale=(1, 1, 1.25), segs=12, rings=8)
    cyl("Stage2_lcap", 0.06, 0.05, (3.6, 0.85, 1.53), m["wood_dark"], verts=10)
    # Stage3: the warm water
    cyl("Stage3_water", 2.05, 0.1, (0, 0, 0.22), m["water"], verts=40)
    export("bath")


def _branch(name, start, d, length, radius, m, depth, rng, tips):
    """Recursive branch: a gently curving tapered tube that forks; returns nothing, fills tips."""
    pts = [np.array(start, float)]
    dirv = _norm(d)
    seg = length / 4.0
    for k in range(4):
        dirv = _norm(dirv + rng.normal(0, 0.12, 3) + np.array((0, 0, 0.06)))
        pts.append(pts[-1] + dirv * seg)
    tube(name, [tuple(p) for p in pts], radius, m, verts=14 if depth == 0 else 10, taper=0.55)
    if depth >= 2:
        tips.append((pts[-1], radius))
        return
    forks = 3 if depth == 0 else 2
    for i in range(forks):
        at = pts[2 + (i % 3) if depth == 0 else 3]
        ang = rng.uniform(0, math.tau)
        nd = _norm(dirv * 0.9 + np.array((math.cos(ang), math.sin(ang), 0.0)) * 0.75 + np.array((0, 0, 0.35)))
        _branch("%s_%d" % (name, i), at, nd, length * rng.uniform(0.55, 0.7), radius * 0.6, m, depth + 1, rng, tips)
    tips.append((pts[-1], radius))


def build_tree():
    """Garden tree: a flared, curving trunk that forks into branches, each ending in a layered
    canopy of displaced leaf clumps (three greens, lighter on top)."""
    reset()
    m = M()
    rng = np.random.default_rng(12)
    trunk = [(0, 0, 0), (0.05, 0.02, 0.6), (0.02, -0.03, 1.2), (-0.04, 0.0, 1.75)]
    tube("trunk", trunk, 0.2, m["bark"], verts=18, taper=0.7)
    for i in range(5):
        a = i / 5 * math.tau + rng.uniform(-0.3, 0.3)
        d = np.array((math.cos(a), math.sin(a), 0))
        tube("root%d" % i, [(d[0] * 0.08, d[1] * 0.08, 0.32), tuple(d * 0.32 + np.array((0, 0, 0.08))), tuple(d * 0.6 + np.array((0, 0, -0.04)))],
             0.09, m["bark"], verts=10, taper=0.35)
    tips = []
    for i in range(4):
        a = i / 4 * math.tau + rng.uniform(-0.4, 0.4)
        d = (math.cos(a) * 0.6, math.sin(a) * 0.6, 1.0)
        _branch("br%d" % i, trunk[-1], d, rng.uniform(1.0, 1.3), 0.11, m["bark"], 0, rng, tips)
    _branch("top", trunk[-1], (0.05, 0.0, 1.0), 1.25, 0.12, m["bark"], 0, rng, tips)
    mats = (m["leaf_dark"], m["leaf"], m["leaf_light"])
    zs = [float(p[2]) for p, _ in tips]
    zlo, zhi = min(zs), max(zs)
    for i, (p, rad) in enumerate(tips):
        k = (float(p[2]) - zlo) / max(zhi - zlo, 1e-3)
        r = 0.42 + rng.uniform(-0.06, 0.1) - k * 0.08
        ico("leaves%d" % i, r, tuple(p + np.array((0, 0, r * 0.35))), mats[min(2, int(k * 2.99))],
            scale=(1.15, 1.15, 0.85), sub=3, lumpy=r * 0.28, seed=60 + i, chips=r * 0.12)
    export("tree")


def build_reeds():
    reset()
    m = M()
    random.seed(4)
    for i in range(11):
        x = random.uniform(-0.5, 0.5)
        y = random.uniform(-0.5, 0.5)
        h = random.uniform(0.8, 1.45)
        cone("reed%d" % i, 0.018, 0.003, h, (x, y, h / 2), m["reed"], rot=(random.uniform(-7, 7), random.uniform(-7, 7), 0), verts=5)
        if i % 2 == 0:
            cyl("cat%d" % i, 0.03, 0.2, (x, y, h - 0.12), m["cattail"], verts=10)
    export("reeds")


def build_sign():
    reset()
    m = M()
    cyl("post", 0.05, 1.25, (0, 0, 0.62), m["bark"], verts=8)
    box("board", (0.75, 0.06, 0.32), (0, 0, 1.12), m["wood_light"], bevel=0.02)
    box("arrow", (0.36, 0.07, 0.06), (-0.04, 0, 1.12), m["wood_dark"], bevel=0.008)
    box("arrow_tip", (0.11, 0.07, 0.11), (0.14, 0, 1.12), m["wood_dark"], rot=(0, 45, 0), bevel=0.008)
    for x in (-0.31, 0.31):
        cyl("nail", 0.012, 0.02, (x, 0.035, 1.12), m["iron"], rot=(90, 0, 0), verts=6)
    export("sign")


def build_fence():
    reset()
    m = M()
    for x in (-1.0, 1.0):
        box("post", (0.11, 0.11, 0.95), (x, 0, 0.47), m["wood"], bevel=0.015)
        cone("post_cap", 0.08, 0.0, 0.1, (x, 0, 1.0), m["wood"], verts=4, smooth=False)
    box("rail_a", (2.1, 0.05, 0.11), (0, 0.06, 0.76), m["wood_light"], bevel=0.012)
    box("rail_b", (2.1, 0.05, 0.11), (0, 0.06, 0.4), m["wood_light"], bevel=0.012)
    export("fence")


def build_rock():
    reset()
    m = M()
    ico("rock", 0.5, (0, 0, 0.18), m["stone"], scale=(1.3, 1.0, 0.7), sub=5, lumpy=0.16, seed=80, chips=0.07)
    ico("rock2", 0.3, (0.62, 0.22, 0.08), m["stone_dark"], scale=(1.1, 1.0, 0.7), sub=4, lumpy=0.1, seed=81, chips=0.05)
    ico("rock3", 0.16, (-0.55, -0.3, 0.04), m["stone_dark"], scale=(1.2, 1.0, 0.6), sub=4, lumpy=0.05, seed=83, chips=0.03)
    ico("moss", 0.28, (-0.08, 0.05, 0.46), m["moss"], scale=(1.4, 1.1, 0.3), sub=4, lumpy=0.05, seed=82, chips=0.03)
    export("rock")


def build_chest():
    """Burrow chest: plank box with iron bands and a hinged lid. Animations: closed, open."""
    reset()
    m = M()
    arm = rig("ChestRig", [
        ("base", (0, 0, 0), (0, 0, 0.2), None),
        ("lid", (0, -0.22, 0.36), (0, 0.22, 0.36), "base"),
    ])
    base = [box("body", (0.7, 0.46, 0.36), (0, 0, 0.18), m["wood_light"], bevel=0.02)]
    base += [box("band%d" % i, (0.06, 0.48, 0.38), (x, 0, 0.18), m["iron"], bevel=0.006) for i, x in enumerate((-0.25, 0.25))]
    base.append(box("lock", (0.11, 0.04, 0.12), (0, 0.245, 0.3), m["gold"], bevel=0.01))
    base.append(cyl("keyhole", 0.012, 0.02, (0, 0.27, 0.3), m["nose"], rot=(90, 0, 0), verts=8))
    base.append(ico("glow", 0.12, (0, 0, 0.3), mat("chest_glow", "#ffe7a0", 0.5, emit="#ffd060", kind=None), sub=2))
    for i in range(5):
        base.append(ball("coin%d" % i, 0.035, (-0.15 + i * 0.075, 0.02 * (i % 2), 0.37), m["gold"], scale=(1, 1, 0.25), segs=12, rings=6, sub=0))
    lid = [cyl("lid", 0.23, 0.7, (0, 0, 0.36), m["wood_light"], rot=(0, 90, 0), verts=16, scale=(1, 1, 0.6))]
    lid += [cyl("lidband%d" % i, 0.238, 0.06, (x, 0, 0.36), m["iron"], rot=(0, 90, 0), verts=16, scale=(1, 1, 0.6)) for i, x in enumerate((-0.25, 0.25))]
    attach(base, arm, "base")
    attach(lid, arm, "lid")
    anim(arm, "closed", {"lid": [(1, (0, 0, 0), None), (2, (0, 0, 0), None)]}, 2)
    anim(arm, "open", {"lid": [(1, (0, 0, 0), None), (6, (-20, 0, 0), None), (14, (-105, 0, 0), None), (18, (-95, 0, 0), None)]}, 18)
    export("chest", True)


def build_lantern():
    reset()
    m = M()
    cyl("post", 0.045, 1.7, (0, 0, 0.85), m["bark"], verts=8)
    box("arm", (0.5, 0.05, 0.05), (0.22, 0, 1.66), m["wood_dark"], bevel=0.01)
    cyl("string", 0.006, 0.18, (0.42, 0, 1.55), m["nose"], verts=4)
    ball("paper", 0.16, (0.42, 0, 1.33), m["paper"], scale=(1, 1, 1.25), segs=14, rings=10)
    for z in (1.24, 1.33, 1.42):
        cyl("rib", 0.163 if z == 1.33 else 0.15, 0.008, (0.42, 0, z), m["wood_dark"], verts=14)
    cyl("cap_top", 0.07, 0.05, (0.42, 0, 1.53), m["wood_dark"], verts=10)
    cyl("cap_bottom", 0.07, 0.05, (0.42, 0, 1.13), m["wood_dark"], verts=10)
    export("lantern")


def build_stepping_stones():
    reset()
    m = M()
    for i in range(7):
        a = i * 0.5
        ico("stone%d" % i, 0.28, (i * 0.75, math.sin(a) * 0.4, 0.02), m["stone"] if i % 2 else m["stone_dark"],
            scale=(1.2, 1.0, 0.25), sub=2, lumpy=0.05, seed=90 + i)
    export("stepping_stones")


def build_flower_bed():
    reset()
    m = M()
    petals = [mat("petal_pink", "#f29ac0", 0.7), mat("petal_white", "#f4f1e6", 0.7), mat("petal_yellow", "#f6d14a", 0.7),
              mat("petal_violet", "#a98ae0", 0.7)]
    centre = mat("flower_centre", "#e8a020", 0.6)
    box("border", (1.6, 0.8, 0.14), (0, 0, 0.07), m["wood_dark"], bevel=0.015)
    box("soil", (1.5, 0.7, 0.1), (0, 0, 0.1), mat("soil", "#4a3020", 0.95, kind="stone"))
    random.seed(3)
    for i in range(14):
        x = random.uniform(-0.65, 0.65)
        y = random.uniform(-0.28, 0.28)
        h = random.uniform(0.18, 0.34)
        cyl("stem%d" % i, 0.01, h, (x, y, 0.12 + h / 2), m["reed"], verts=5)
        ball("leaf%d" % i, 0.035, (x + 0.03, y, 0.12 + h * 0.4), m["leaf"], scale=(1.4, 0.5, 0.25), segs=6, rings=4, sub=0)
        z = 0.14 + h
        for p in range(5):
            a = p / 5 * math.tau
            ball("petal%d_%d" % (i, p), 0.03, (x + math.cos(a) * 0.035, y + math.sin(a) * 0.035, z), petals[i % 4],
                 scale=(1.2, 0.8, 0.35), segs=8, rings=5, sub=0)
        ball("centre%d" % i, 0.018, (x, y, z + 0.008), centre, segs=8, rings=5, sub=0)
    export("flower_bed")


def build_parasol():
    reset()
    m = M()
    cyl("pole", 0.035, 2.3, (0, 0, 1.15), m["wood"], verts=8)
    cone("canopy", 1.3, 0.05, 0.45, (0, 0, 2.2), m["stripes"], verts=16)
    cone("canopy_under", 1.28, 0.05, 0.43, (0, 0, 2.19), m["cloth_a"], rot=(0, 0, 11.25), verts=16)
    for i in range(8):
        a = i / 8 * math.tau
        ball("tassel%d" % i, 0.03, (math.cos(a) * 1.28, math.sin(a) * 1.28, 1.93), m["cattail"], segs=8, rings=5, sub=0)
    ico("knob", 0.06, (0, 0, 2.45), m["wood_dark"], sub=2)
    export("parasol")


def build_bench():
    reset()
    m = M()
    for i in range(4):
        box("slat%d" % i, (1.5, 0.09, 0.05), (0, -0.15 + i * 0.1, 0.45), m["wood_light"], bevel=0.012)
    for x in (-0.65, 0.65):
        box("leg_f", (0.08, 0.08, 0.45), (x, 0.15, 0.22), m["wood_dark"], bevel=0.01)
        box("leg_b", (0.08, 0.08, 0.85), (x, -0.18, 0.42), m["wood_dark"], bevel=0.01)
        box("arm", (0.07, 0.42, 0.05), (x, 0.0, 0.62), m["wood"], bevel=0.01)
    for i in range(2):
        box("back%d" % i, (1.5, 0.05, 0.1), (0, -0.2, 0.65 + i * 0.16), m["wood_light"], bevel=0.012)
    export("bench")


def build_chimes():
    reset()
    m = M()
    metal = mat("chime_metal", "#c9d6dc", 0.2, metal=0.85, kind=None)
    cyl("post", 0.04, 2.0, (0, 0, 1.0), m["bark"], verts=8)
    box("arm", (0.6, 0.05, 0.05), (0.27, 0, 1.95), m["wood_dark"], bevel=0.01)
    cyl("disk", 0.12, 0.03, (0.52, 0, 1.82), m["wood_light"], verts=14)
    for i in range(5):
        a = i / 5 * math.tau
        L = 0.22 + i * 0.04
        cyl("tube%d" % i, 0.012, L, (0.52 + math.cos(a) * 0.08, math.sin(a) * 0.08, 1.75 - L / 2), metal, verts=8)
    ball("striker", 0.03, (0.52, 0, 1.6), m["wood"], segs=10, rings=6, sub=0)
    export("chimes")


def build_cloud():
    reset()
    m = mat("cloud", "#ffffff", 1.0, kind=None, spec=0.0)
    for i, (x, y, z, r) in enumerate(((0, 0, 0, 2.2), (2.2, 0.3, -0.3, 1.7), (-2.0, -0.2, -0.4, 1.6), (0.8, 0.9, 0.6, 1.5),
                                      (-0.6, -0.8, 0.4, 1.4), (1.2, -0.7, -0.1, 1.3), (-1.1, 0.8, -0.2, 1.2))):
        ico("puff%d" % i, r, (x, y, z), m, scale=(1, 1, 0.6), sub=2, lumpy=0.25, seed=100 + i)
    export("cloud")


def build_mole():
    """Bruno the mole: velvet fur, pink snout and spade hands, round scratched glasses. Animation: idle."""
    reset()
    m = M()
    velvet = mat("mole_fur", "#6e5f68", 0.9, kind="fur", tex=256)
    velvet_l = mat("mole_belly", "#8d7f86", 0.9, kind="fur")
    pink = mat("mole_pink", "#e9a0a6", 0.55, kind="skin")
    glass = mat("mole_glass", "#cfe6f0", 0.05, alpha=0.35, kind=None)
    rim = mat("mole_rim", "#b88a3a", 0.35, metal=0.8, kind=None)
    arm = rig("MoleRig", [
        ("body", (0, -0.1, 0.18), (0, 0.1, 0.2), None),
        ("head", (0, 0.14, 0.24), (0, 0.32, 0.26), "body"),
    ])
    body = [
        ball("body", 0.2, (0, -0.02, 0.19), velvet, scale=(0.95, 1.25, 0.9)),
        ball("belly", 0.15, (0, 0.04, 0.14), velvet_l, scale=(0.85, 1.0, 0.75)),
        cone("tail", 0.02, 0.006, 0.09, (0, -0.27, 0.16), pink, rot=(110, 0, 0), verts=8),
    ]
    for sx in (1, -1):
        # big spade hands, palms turned out
        body.append(ball("arm", 0.06, (0.17 * sx, 0.1, 0.11), velvet, scale=(0.9, 1.1, 0.8)))
        body.append(ball("hand", 0.07, (0.22 * sx, 0.16, 0.07), pink, scale=(1.0, 0.55, 1.1), rot=(0, 25 * sx, 0)))
        for i in range(5):
            body.append(cone("claw", 0.012, 0.002, 0.05, (0.22 * sx + (i - 2) * 0.022, 0.19, 0.0), m["claw"], rot=(-150, 0, 0), verts=6))
        body.append(ball("foot", 0.045, (0.1 * sx, -0.12, 0.03), pink, scale=(1.0, 1.4, 0.45)))
    head = [
        ball("head", 0.13, (0, 0.2, 0.26), velvet, scale=(0.95, 1.1, 0.9)),
        cone("snout", 0.065, 0.03, 0.14, (0, 0.34, 0.24), velvet, rot=(-95, 0, 0), verts=14, sub=1),
        ball("nose", 0.035, (0, 0.415, 0.235), pink, scale=(1.3, 0.8, 1.0)),
        ball("whisker_pad", 0.04, (0, 0.38, 0.22), velvet_l, scale=(1.4, 0.8, 0.6)),
    ]
    for sx in (1, -1):
        head += eye("eye%d" % sx, 0.012, (0.05 * sx, 0.3, 0.29), look=(0.3 * sx, 0.8, 0))
        bpy.ops.mesh.primitive_torus_add(major_radius=0.034, minor_radius=0.006, location=(0.05 * sx, 0.315, 0.29),
                                         rotation=(math.radians(90), 0, 0))
        head.append(_finish(bpy.context.active_object, "rim%d" % sx, rim, smooth=True))
        head.append(cyl("lens%d" % sx, 0.03, 0.004, (0.05 * sx, 0.316, 0.29), glass, rot=(90, 0, 0), verts=16))
    head.append(cyl("bridge", 0.004, 0.035, (0, 0.318, 0.295), rim, rot=(0, 90, 0), verts=6))
    attach(body, arm, "body")
    attach(head, arm, "head")
    anim(arm, "idle", {
        "body": [(1, (0, 0, 0), (0, 0, 0)), (30, (0, 0, 0), (0, 0, 0.01)), (60, (0, 0, 0), (0, 0, 0))],
        "head": [(1, (0, 0, 0), None), (15, (6, 0, 0), None), (22, (0, 0, 10), None), (40, (-4, 0, -8), None), (60, (0, 0, 0), None)],
    }, 60)
    export("mole", True)


def build_hills():
    """Distant rolling hills and tree lines around the garden (seen through the fog)."""
    reset()
    m = M()
    hill_a = mat("hill_a", "#6fae4c", 1.0, kind="leaf", tex=256)
    hill_b = mat("hill_b", "#5c9a40", 1.0, kind="leaf", tex=256)
    random.seed(21)
    n = 26
    for i in range(n):
        a = i / n * math.tau + random.uniform(-0.05, 0.05)
        r = random.uniform(95, 125)
        rad = random.uniform(22, 38)
        ico("hill%d" % i, rad, (math.cos(a) * r, math.sin(a) * r, -rad * 0.62), hill_a if i % 2 else hill_b,
            scale=(1.6, 1.2, 0.55), sub=3, lumpy=rad * 0.12, seed=200 + i)
    # a ring of dark tree clumps in front of the hills
    for i in range(40):
        a = i / 40 * math.tau + random.uniform(-0.04, 0.04)
        r = random.uniform(70, 85)
        rad = random.uniform(3.5, 6.0)
        ico("grove%d" % i, rad, (math.cos(a) * r, math.sin(a) * r, rad * 0.55), m["leaf_dark"], scale=(1.3, 1.3, 1.0), sub=3,
            lumpy=rad * 0.25, seed=300 + i, chips=rad * 0.08)
    export("hills")


if __name__ == "__main__":
    only = [a for a in sys.argv[sys.argv.index("--") + 2:]] if "--" in sys.argv else []
    builders = (build_paws, build_capybara, build_heron, build_kingfisher, build_monkey, build_turtle,
                build_duckling, build_stall, build_perch, build_bath, build_tree, build_reeds, build_sign,
                build_fence, build_rock, build_chest, build_lantern, build_stepping_stones, build_flower_bed,
                build_parasol, build_bench, build_chimes, build_cloud, build_hills, build_mole)
    for fn in builders:
        if not only or fn.__name__[6:] in only:
            fn()
    print("ALL MODELS DONE")

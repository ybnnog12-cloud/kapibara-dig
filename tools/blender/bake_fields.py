"""Blender field baker: evaluates Blender's procedural textures (4D noise / voronoi) on a torus
so every field tiles seamlessly, bakes them with Cycles and returns numpy arrays.

Used by bake_terrain_textures.py (run inside Blender):
    blender -b --factory-startup -P tools/blender/bake_terrain_textures.py -- OUT_DIR SIZE
"""
import math
import bpy
import numpy as np

TAU = math.tau


class FieldBaker:
    def __init__(self, size):
        self.size = size
        bpy.ops.wm.read_factory_settings(use_empty=True)
        sc = bpy.context.scene
        sc.render.engine = "CYCLES"
        sc.cycles.device = "CPU"
        sc.cycles.samples = 1
        sc.cycles.use_denoising = False
        sc.render.bake.margin = 0
        bpy.ops.mesh.primitive_plane_add(size=2)
        self.obj = bpy.context.active_object
        self.mat = bpy.data.materials.new("fields")
        self.mat.use_nodes = True
        self.obj.data.materials.append(self.mat)
        self.img = bpy.data.images.new("bake", size, size, float_buffer=True, alpha=False)
        self.img.colorspace_settings.name = "Non-Color"
        sc.view_settings.view_transform = "Standard"
        nt = self.mat.node_tree
        nt.nodes.clear()
        self.nt = nt
        # torus coordinates of the UV square: (cos u, sin u, cos v) and W = sin v, radius 1/tau
        uv = nt.nodes.new("ShaderNodeTexCoord")
        sep = nt.nodes.new("ShaderNodeSeparateXYZ")
        nt.links.new(uv.outputs["UV"], sep.inputs[0])

        def trig(src, fn):
            m1 = nt.nodes.new("ShaderNodeMath")
            m1.operation = "MULTIPLY"
            m1.inputs[1].default_value = TAU
            nt.links.new(src, m1.inputs[0])
            m2 = nt.nodes.new("ShaderNodeMath")
            m2.operation = fn
            nt.links.new(m1.outputs[0], m2.inputs[0])
            m3 = nt.nodes.new("ShaderNodeMath")
            m3.operation = "MULTIPLY"
            m3.inputs[1].default_value = 1.0 / TAU
            nt.links.new(m2.outputs[0], m3.inputs[0])
            return m3

        cu = trig(sep.outputs[0], "COSINE")
        su = trig(sep.outputs[0], "SINE")
        cv = trig(sep.outputs[1], "COSINE")
        sv = trig(sep.outputs[1], "SINE")
        comb = nt.nodes.new("ShaderNodeCombineXYZ")
        nt.links.new(cu.outputs[0], comb.inputs[0])
        nt.links.new(su.outputs[0], comb.inputs[1])
        nt.links.new(cv.outputs[0], comb.inputs[2])
        self.off = nt.nodes.new("ShaderNodeVectorMath")
        self.off.operation = "ADD"
        nt.links.new(comb.outputs[0], self.off.inputs[0])
        self.woff = nt.nodes.new("ShaderNodeMath")
        self.woff.operation = "ADD"
        nt.links.new(sv.outputs[0], self.woff.inputs[0])
        self.rgb = nt.nodes.new("ShaderNodeCombineColor")
        em = nt.nodes.new("ShaderNodeEmission")
        nt.links.new(self.rgb.outputs[0], em.inputs[0])
        out = nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(em.outputs[0], out.inputs[0])
        tex = nt.nodes.new("ShaderNodeTexImage")
        tex.image = self.img
        nt.nodes.active = tex
        self._gen = []

    def _field(self, spec):
        """spec: (kind, scale, extra dict). Returns the output socket."""
        kind, scale, ex = spec
        nt = self.nt
        if kind in ("fbm", "ridge"):
            n = nt.nodes.new("ShaderNodeTexNoise")
            n.noise_dimensions = "4D"
            n.noise_type = "FBM" if kind == "fbm" else "RIDGED_MULTIFRACTAL"
            n.normalize = True
            n.inputs["Scale"].default_value = scale
            n.inputs["Detail"].default_value = ex.get("detail", 7.0)
            n.inputs["Roughness"].default_value = ex.get("rough", 0.55)
            n.inputs["Lacunarity"].default_value = 2.0
            n.inputs["Distortion"].default_value = ex.get("dist", 0.0)
            if kind == "ridge":
                n.inputs["Offset"].default_value = 1.0
                n.inputs["Gain"].default_value = 2.0
            sock = n.outputs["Fac"]
        else:
            n = nt.nodes.new("ShaderNodeTexVoronoi")
            n.voronoi_dimensions = "4D"
            n.feature = {"vor": "F1", "cell": "F1", "edge": "DISTANCE_TO_EDGE", "f2": "F2"}[kind]
            n.inputs["Scale"].default_value = scale
            n.inputs["Randomness"].default_value = ex.get("rand", 1.0)
            if "Detail" in n.inputs:
                n.inputs["Detail"].default_value = ex.get("detail", 0.0)
            if kind == "cell":
                sep = nt.nodes.new("ShaderNodeSeparateColor")
                nt.links.new(n.outputs["Color"], sep.inputs[0])
                self._gen.append(sep)
                sock = sep.outputs[0]
            else:
                sock = n.outputs["Distance"]
        nt.links.new(self.off.outputs[0], n.inputs["Vector"])
        nt.links.new(self.woff.outputs[0], n.inputs["W"])
        self._gen.append(n)
        return sock

    def bake(self, specs, seed):
        """Bakes up to 3 fields; returns list of (size, size) float arrays."""
        nt = self.nt
        for g in self._gen:
            nt.nodes.remove(g)
        self._gen = []
        rng = np.random.default_rng(seed)
        o = rng.uniform(-400, 400, 4)
        self.off.inputs[1].default_value = (o[0], o[1], o[2])
        self.woff.inputs[1].default_value = o[3]
        for i in range(3):
            if i < len(specs):
                nt.links.new(self._field(specs[i]), self.rgb.inputs[i])
            else:
                for l in list(self.rgb.inputs[i].links):
                    nt.links.remove(l)
                self.rgb.inputs[i].default_value = 0.0
        bpy.ops.object.bake(type="EMIT", margin=0)
        px = np.empty(self.size * self.size * 4, np.float32)
        self.img.pixels.foreach_get(px)
        px = px.reshape(self.size, self.size, 4)[::-1]   # Blender images are bottom-up
        return [px[..., i].copy() for i in range(len(specs))]

    def fields(self, specs, seed):
        out = {}
        names = list(specs.keys())
        for k in range(0, len(names), 3):
            group = names[k:k + 3]
            res = self.bake([specs[n] for n in group], seed + k * 7919)
            for n, a in zip(group, res):
                out[n] = a
        return out

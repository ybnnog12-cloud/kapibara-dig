class_name Fur
extends RefCounted
## Adds shell fur to every surface of a model whose material name starts with "fur".
## One extra draw per (mesh, fur material): all shells live in one ArrayMesh (UV2.x = shell 0..1).

const SHADER := preload("res://shaders/fur_shell.gdshader")


static func add(root: Node, shells: int = 8, length: float = 0.012, density: float = 140.0, comb: Vector3 = Vector3.ZERO) -> int:
	var made := 0
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		if mi.get_meta("fur_shell", false) or mi.mesh == null:
			continue
		var mesh := mi.mesh
		for si in mesh.get_surface_count():
			var mat := mesh.surface_get_material(si)
			if mat == null or not mat.resource_name.begins_with("fur"):
				continue
			var arrays := mesh.surface_get_arrays(si)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			if uvs.is_empty() or idx.is_empty():
				continue
			var nv := PackedVector3Array()
			var nn := PackedVector3Array()
			var nu := PackedVector2Array()
			var nu2 := PackedVector2Array()
			var ni := PackedInt32Array()
			var n := verts.size()
			for k in shells:
				var sh := float(k + 1) / float(shells)
				nv.append_array(verts)
				nn.append_array(norms)
				nu.append_array(uvs)
				var s2 := PackedVector2Array()
				s2.resize(n)
				s2.fill(Vector2(sh, 0.0))
				nu2.append_array(s2)
				var off := k * n
				for i in idx:
					ni.append(i + off)
			var out := []
			out.resize(Mesh.ARRAY_MAX)
			out[Mesh.ARRAY_VERTEX] = nv
			out[Mesh.ARRAY_NORMAL] = nn
			out[Mesh.ARRAY_TEX_UV] = nu
			out[Mesh.ARRAY_TEX_UV2] = nu2
			out[Mesh.ARRAY_INDEX] = ni
			var am := ArrayMesh.new()
			am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
			var sm := ShaderMaterial.new()
			sm.shader = SHADER
			if mat is BaseMaterial3D:
				sm.set_shader_parameter("albedo_tex", (mat as BaseMaterial3D).albedo_texture)
				sm.set_shader_parameter("tint", (mat as BaseMaterial3D).albedo_color)
			sm.set_shader_parameter("fur_length", length)
			sm.set_shader_parameter("density", density)
			sm.set_shader_parameter("comb", comb)
			am.surface_set_material(0, sm)
			var f := MeshInstance3D.new()
			f.mesh = am
			f.set_meta("fur_shell", true)
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			f.transform = mi.transform
			mi.get_parent().add_child(f)
			made += 1
	return made

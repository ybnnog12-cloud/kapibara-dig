extends Node
## Times the terrain mesher: godot --headless --path . -- --meshbench

func _ready() -> void:
	var g := VoxelGrid.new(1)
	g.generate()
	for r in range(0, 30):
		for dz in 3:
			for dx in 3:
				var x := 6 + dx + int(sin(r * 0.3) * 3.0)
				g.cells[g.idx_of(x, r, 6 + dz)] = 0
	var w: Node3D = load("res://scripts/world3d.gd").new()
	w.grid = g
	w.terrain_mat = ShaderMaterial.new()
	w.water_mat = ShaderMaterial.new()
	for key: Vector3i in [Vector3i(0, 0, 0), Vector3i(1, 0, 0), Vector3i(0, 1, 0), Vector3i(1, 1, 1), Vector3i(0, 5, 0)]:
		var t0 := Time.get_ticks_usec()
		w._build_chunk(key)
		var mi: MeshInstance3D = w.chunks.get(key)
		var tris := 0
		if mi:
			tris = mi.mesh.surface_get_array_len(0) / 3
		printerr("BENCH chunk %s %.1f ms  tris %d" % [key, (Time.get_ticks_usec() - t0) / 1000.0, tris])
	w.free()
	get_tree().quit()

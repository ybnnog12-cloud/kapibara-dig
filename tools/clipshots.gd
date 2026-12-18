extends Node
## Clipping check: godot --path . -- --clip=/folder
## Kapi walks into walls, corners and steps of a dug tunnel and looks around; every view is saved.
## Anything that shows the sky or the inside of the ground is a bug.

var main: Node
var out_dir := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveManager.save_dir = "user://clip_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(n + ".png"))
	var pl: Node3D = main.world.player
	print("CLIP %s pos=%s eye=%s hit=%s" % [n, pl.position, pl.camera.global_position, _mesh_hit(pl.camera.global_position, -pl.camera.global_basis.z)])


## Nearest terrain triangle along a ray (any winding), or -1.
func _mesh_hit(o: Vector3, d: Vector3) -> String:
	var best := 1e9
	var info := ""
	for key: Vector3i in main.world.chunks.keys():
		var mi: MeshInstance3D = main.world.chunks[key]
		var vs: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var ns: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL]
		for t in range(0, vs.size(), 3):
			var h: Variant = Geometry3D.ray_intersects_triangle(o, d, vs[t], vs[t + 1], vs[t + 2])
			if h != null and (h as Vector3).distance_to(o) < best:
				best = (h as Vector3).distance_to(o)
				var fn := (vs[t + 1] - vs[t]).cross(vs[t + 2] - vs[t]).normalized()
				info = "%.2fm chunk %s vnormal.d=%.2f facenormal.d=%.2f" % [best, key, ns[t].dot(-d), fn.dot(-d)]
	if info == "":
		var near := 0
		var closest := 1e9
		for key: Vector3i in main.world.chunks.keys():
			var vs: PackedVector3Array = (main.world.chunks[key] as MeshInstance3D).mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for v in vs:
				closest = minf(closest, v.distance_to(o))
				if v.distance_to(o) < 1.5:
					near += 1
		var g: VoxelGrid = main.world.grid
		var c := VoxelGrid.cell_at(o)
		info = "NONE near=%d closest=%.2f cell=%s solid=%s around:%s%s%s%s" % [near, closest, c, g.is_solid(c.x, c.y, c.z),
			g.is_solid(c.x + 1, c.y, c.z), g.is_solid(c.x, c.y + 1, c.z), g.is_solid(c.x, c.y, c.z - 1), g.is_solid(c.x, c.y, c.z + 1)]
	return info


func _carve(w: Node3D, x0: int, x1: int, r0: int, r1: int, z0: int, z1: int) -> void:
	var g: VoxelGrid = w.grid
	for r in range(r0, r1 + 1):
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				g.cells[g.idx_of(x, r, z)] = 0


func _walk(pl: Node3D, yaw: float, pitch: float, secs: float) -> void:
	pl.rotation.y = yaw
	pl.pitch = pitch
	pl.camera.rotation.x = pitch
	Input.action_press(&"move_forward")
	var t := 0.0
	while t < secs:
		await _wait(0.1)
		t += 0.1
		if pl._overlaps(pl.position):
			print("CLIP STUCK pos=%s" % pl.position)
	Input.action_release(&"move_forward")
	await _wait(0.4)


func _run() -> void:
	await _wait(1.0)
	main.start_slot(1, true)
	main.close_overlay()
	await _wait(2.0)
	var w: Node3D = main.world
	var pl: Node3D = w.player
	# a shaft down to 12 m, a 1-wide tunnel going east with a step up, and a small room
	_carve(w, 8, 8, 0, 12, 8, 8)
	_carve(w, 8, 12, 12, 12, 8, 8)
	_carve(w, 13, 14, 11, 12, 8, 8)
	_carve(w, 8, 10, 11, 12, 8, 10)
	w.remesh_all()
	pl.position = Vector3(8.5, -12.6, 8.5)
	pl.vel = Vector3.ZERO
	main.close_all_overlays()
	get_tree().paused = false
	main.hud.visible = false
	await _wait(1.5)
	for key: Vector3i in w.chunks.keys():
		if key.y != 1:
			continue
		var mi: MeshInstance3D = w.chunks[key]
		var vs: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var hist := {}
		for v in vs:
			if v.y < -10.5 and v.y > -13.5 and v.z > 7.0 and v.z < 10.0:
				hist[int(floor(v.x))] = hist.get(int(floor(v.x)), 0) + 1
		print("CLIP MESH ", key, " verts=", vs.size(), " zone by x: ", hist, " vis=", mi.visible, " pos=", mi.position)
	print("CLIP chunks=", w.chunks.size(), " dirty=", w.dirty.size())
	var i := 0
	# into the tunnel's end wall (east), looking ahead, down and up
	for p: float in [0.0, -0.7, -1.4, 0.7]:
		await _walk(pl, -PI / 2.0, p, 2.5)
		await shot("c%02d_eastwall_p%d" % [i, int(p * 10)])
		i += 1
	# into the side walls of the tunnel
	for yaw: float in [0.0, PI, PI / 4.0, -PI / 4.0]:
		await _walk(pl, yaw, -0.3, 1.5)
		await shot("c%02d_side_y%d" % [i, int(yaw * 10)])
		i += 1
	# back into the room's corners
	pl.position = Vector3(9.5, -12.6, 9.5)
	await _wait(0.6)
	for yaw: float in [PI * 0.75, -PI * 0.75, PI * 0.25]:
		await _walk(pl, yaw, -0.9, 2.0)
		await shot("c%02d_corner_y%d" % [i, int(yaw * 10)])
		i += 1
	# stand still and look straight down and straight up
	for p: float in [-1.53, 1.53]:
		pl.pitch = p
		pl.camera.rotation.x = p
		await _wait(0.5)
		await shot("c%02d_look_p%d" % [i, int(p * 10)])
		i += 1
	print("CLIP DONE")
	get_tree().quit()

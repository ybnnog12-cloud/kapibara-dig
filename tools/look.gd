extends Node
## Quick visual check: godot --path . -- --look=/folder
## Takes a few screenshots at the surface and at several depths (throwaway save).

var main: Node
var out_dir := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveManager.save_dir = "user://look_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(n + ".png"))
	print("look ", n, " fps ", Engine.get_frames_per_second())


func _place(w: Node3D, pos: Vector3, target: Vector3, pitch: float) -> void:
	var pl: Node3D = w.player
	pl.position = pos
	pl.vel = Vector3.ZERO
	var d := target - pos
	pl.rotation.y = atan2(-d.x, -d.z)
	pl.pitch = pitch
	pl.camera.rotation.x = pitch


func _room(w: Node3D, r0: int, r1: int) -> void:
	var g: VoxelGrid = w.grid
	for r in range(r0, r1):
		for z in range(3, 13):
			for x in range(3, 13):
				g.cells[g.idx_of(x, r, z)] = 0
				g.water[g.idx_of(x, r, z)] = 0


## Irregular cave: cells inside a noisy ellipsoid (what a player's digging looks like after a while).
func _cave(w: Node3D, c: Vector3, rad: Vector3) -> void:
	var g: VoxelGrid = w.grid
	var nz := FastNoiseLite.new()
	nz.frequency = 0.25
	for r in range(int(c.y - rad.y - 2), int(c.y + rad.y + 2)):
		for z in range(1, 15):
			for x in range(1, 15):
				var d := Vector3((x + 0.5 - c.x) / rad.x, (r + 0.5 - c.y) / rad.y, (z + 0.5 - c.z) / rad.z)
				if d.length() + nz.get_noise_3d(x, r, z) * 0.45 < 1.0 and r >= 0 and r < g.depth:
					g.cells[g.idx_of(x, r, z)] = 0
					g.water[g.idx_of(x, r, z)] = 0


## A dug shaft: 2x2 steps spiralling down like a player would dig.
func _shaft(w: Node3D, r0: int, r1: int) -> void:
	var g: VoxelGrid = w.grid
	for r in range(r0, r1):
		var a := r * 0.35
		var cx := 8 + int(round(cos(a) * 3.0))
		var cz := 8 + int(round(sin(a) * 3.0))
		for dz in 2:
			for dx in 2:
				for dr in 2:
					var rr := r + dr
					if rr < g.depth:
						g.cells[g.idx_of(cx + dx, rr, cz + dz)] = 0


func _run() -> void:
	await _wait(1.0)
	main.start_slot(1, true)
	await _wait(3.0)
	var w: Node3D = main.world
	main.hud.visible = false
	_place(w, Vector3(8.0, 0.4, -4.0), Vector3(8, 0, 8), -0.25)
	await _wait(1.0)
	await shot("a_surface")
	_place(w, Vector3(1.0, 0.4, -1.0), Vector3(-5, 0.8, 5), -0.05)
	await _wait(0.6)
	await shot("b_garden")
	# model gallery on the lawn west of the plot
	var hub3: Node3D = w.hub
	var gallery := Node3D.new()
	w.add_child(gallery)
	var rows := [["capybara", "heron", "kingfisher", "orange_monkey", "turtle", "duckling"],
		["chest", "lantern", "bench", "parasol", "chimes", "flower_bed", "rock", "sign"]]
	var scales := {"kingfisher": 4.0, "orange_monkey": 4.0, "turtle": 4.0, "duckling": 4.0}
	for ri in rows.size():
		var names: Array = rows[ri]
		for i in names.size():
			var n: Node3D = hub3.model(names[i])
			n.position = Vector3(-9.0 + i * 1.6, 0.0, -9.0 - ri * 3.2)
			n.rotation.y = 0.5
			n.scale = Vector3.ONE * float(scales.get(names[i], 1.0))
			gallery.add_child(n)
	_place(w, Vector3(-5.0, 0.9, -5.2), Vector3(-5.0, 0.4, -9.5), -0.18)
	await _wait(1.2)
	await shot("m_gallery1")
	_place(w, Vector3(-3.5, 1.4, -7.0), Vector3(-3.5, 0.5, -13.0), -0.15)
	await _wait(0.8)
	await shot("m_gallery2")
	_place(w, Vector3(-3.0, 0.5, 2.0), Vector3(-5.0, 1.0, 6.0), 0.05)
	await _wait(0.8)
	await shot("m_stall")
	gallery.queue_free()
	_shaft(w, 0, 34)
	_cave(w, Vector3(8, 36, 8), Vector3(5.5, 3.0, 5.0))
	w.remesh_all()
	_place(w, Vector3(9.3, 0.4, 6.2), Vector3(11.8, -1.5, 8.8), -0.6)
	await _wait(1.5)
	await shot("t_hole")
	var sa := 14 * 0.35
	var sp := Vector3(9.0 + round(cos(sa) * 3.0), -14.7, 9.0 + round(sin(sa) * 3.0))
	var sa2 := 17 * 0.35
	var tp := Vector3(9.0 + round(cos(sa2) * 3.0), -18.0, 9.0 + round(sin(sa2) * 3.0))
	_place(w, sp, tp, -0.5)
	await _wait(1.2)
	await shot("t_shaft")
	_place(w, Vector3(5.0, -38.2, 7.0), Vector3(12, -38, 9), -0.15)
	await _wait(1.2)
	await shot("t_cave")
	var depths := {"c_mud": 12, "d_clay": 45, "e_roots": 95, "f_gravel": 150, "g_fossil": 215, "h_wet": 285, "i_basalt": 360}
	for k: String in depths:
		var d: int = depths[k]
		_cave(w, Vector3(8, d - 1, 8), Vector3(6.0, 2.6, 5.5))
		_place(w, Vector3(5.0, -d + 0.2, 6.0), Vector3(12, -d, 10), -0.2)
		w.remesh_all()
		await _wait(1.4)
		await shot(k)
	get_tree().quit()

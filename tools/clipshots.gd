extends Node
## Clipping check: godot --path . -- --clip=/folder
## Builds the same dug layout every run (whatever the world seed): a 1x1 shaft, 1x1 and 1x2 dead
## ends, a room, stairs, a pit and a hall with a pillar and steps. Kapi walks into walls, corners and
## steps and looks around; every stop is probed with rays from the eye in 98 directions:
##   SEE-THROUGH  a ray crosses solid ground without meeting a drawn triangle (sky or garden visible)
##   NEAR         a triangle closer than the camera's near plane corners (it would be cut open)
##   float        gap between the body's feet and the drawn floor under it
## and a screenshot is saved. The summary line at the end must read "see_through=0 near=0".

var main: Node
var out_dir := ""
var _dirs: Array[Vector3] = []
var _see := 0
var _near := 0
var _probes := 0
var _floats: Array[float] = []
var _i := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveManager.save_dir = "user://clip_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	# 98 directions: the 26 cube directions plus a finer ring set
	for x in range(-2, 3):
		for y in range(-2, 3):
			for z in range(-2, 3):
				var v := Vector3(x, y, z)
				if maxi(maxi(absi(x), absi(y)), absi(z)) == 2:
					_dirs.append(v.normalized())
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


## Screenshot plus the ray probe of the current eye position.
func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join("c%02d_%s.png" % [_i, n]))
	_i += 1
	_probe(n)


func _probe(n: String) -> void:
	var w: Node3D = main.world
	var pl: Node3D = w.player
	var eye: Vector3 = pl.camera.global_position
	var tris := _tris_near(eye, 7.0)
	var see := 0
	var near := 0
	var min_d := 99.0
	for d in _dirs:
		var hit := _ray(tris, eye, d)
		min_d = minf(min_d, hit)
		if hit < 0.075:
			near += 1
		# march to the hit: solid ground before it means the view passes through the ground
		var t := 0.03
		while t < minf(hit, 7.0):
			var q := eye + d * t
			if q.y > 0.3:
				break
			# (the drawn ground sits up to ~0.17 m inside the field because of the bumps)
			if pl.solid_density(q) > 0.75:
				see += 1
				break
			t += 0.04
	var below: float = _ray(tris, pl.position, Vector3.DOWN) - pl.HALF.y
	if pl.on_floor:
		_floats.append(below)
	_probes += 1
	_see += int(see > 0)
	_near += int(near > 0)
	print("CLIP %-22s pos=%s eye=%.2f,%.2f,%.2f closest=%.2f see_through=%d near=%d float=%.3f floor=%s eye_solid=%.2f" % [n, pl.position,
		eye.x, eye.y, eye.z, min_d, see, near, below, pl.on_floor, pl.solid_density(eye)])


## Terrain triangles with a corner within r of o, as a flat vertex list.
func _tris_near(o: Vector3, r: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	for key: Vector3i in main.world.chunks.keys():
		var mi: MeshInstance3D = main.world.chunks[key]
		if not mi.get_aabb().grow(r).has_point(o):
			continue
		var vs: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for t in range(0, vs.size(), 3):
			if vs[t].distance_squared_to(o) < r * r or vs[t + 1].distance_squared_to(o) < r * r or vs[t + 2].distance_squared_to(o) < r * r:
				out.append(vs[t])
				out.append(vs[t + 1])
				out.append(vs[t + 2])
	return out


## Distance to the nearest triangle along a ray (either side), or 99.
func _ray(tris: PackedVector3Array, o: Vector3, d: Vector3) -> float:
	var best := 99.0
	for t in range(0, tris.size(), 3):
		var h: Variant = Geometry3D.ray_intersects_triangle(o, d, tris[t], tris[t + 1], tris[t + 2])
		if h != null:
			best = minf(best, (h as Vector3).distance_to(o))
	return best


func _carve(g: VoxelGrid, x0: int, x1: int, r0: int, r1: int, z0: int, z1: int, t: int = 0) -> void:
	for r in range(r0, r1 + 1):
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				g.cells[g.idx_of(x, r, z)] = t


func _walk(pl: Node3D, yaw: float, pitch: float, secs: float, trace: bool = false) -> void:
	pl.rotation.y = yaw
	pl.pitch = pitch
	pl.camera.rotation.x = pitch
	Input.action_press(&"move_forward")
	var t := 0.0
	var ys := ""
	while t < secs:
		await _wait(0.1)
		t += 0.1
		ys += "%.2f " % pl.position.y
		if pl._overlaps(pl.position):
			print("CLIP STUCK pos=%s" % pl.position)
	Input.action_release(&"move_forward")
	await _wait(0.4)
	if trace:
		print("CLIP TRACE y: ", ys)


func _look(pl: Node3D, yaw: float, pitch: float) -> void:
	pl.rotation.y = yaw
	pl.pitch = pitch
	pl.camera.rotation.x = pitch
	await _wait(0.25)


func _place(pl: Node3D, p: Vector3) -> void:
	pl.position = p
	pl.vel = Vector3.ZERO
	await _wait(0.6)


func _run() -> void:
	await _wait(1.0)
	main.start_slot(1, true)
	main.close_overlay()
	await _wait(2.0)
	var w: Node3D = main.world
	var pl: Node3D = w.player
	var g: VoxelGrid = w.grid
	# the same ground every run: fill the top 50 rows with mud, then dig the layout
	for r in range(1, 50):
		_carve(g, 0, g.p - 1, r, r, 0, g.p - 1, Content.T.MUD)
	g.water.fill(0)
	g.damage.clear()
	g.unstable.clear()
	_carve(g, 8, 8, 0, 12, 8, 8)            # 1x1 shaft from the lawn
	_carve(g, 8, 12, 12, 12, 8, 8)          # 1x1 tunnel east...
	_carve(g, 13, 14, 11, 12, 8, 8)         # ...ending in a 1x2 dead end
	_carve(g, 8, 8, 12, 12, 4, 7)           # 1x1 dead end north
	_carve(g, 8, 10, 11, 12, 8, 10)         # small room
	for k in 5:                             # stairs down to the west
		_carve(g, 7 - k, 7 - k, 11 + k, 12 + k, 9, 10)
	_carve(g, 14, 14, 14, 20, 2, 2)         # a closed 1x1 pit
	_carve(g, 2, 13, 22, 25, 2, 13)         # hall
	_carve(g, 7, 8, 22, 25, 7, 8, Content.T.CLAY)      # pillar
	for k in 4:                             # steps up to the east wall
		_carve(g, 10 + k, 10 + k, 25 - k, 25, 2, 13, Content.T.CLAY)
	w.remesh_all()
	main.close_all_overlays()
	get_tree().paused = false
	main.hud.visible = false
	await _place(pl, Vector3(9.5, -12.6, 8.5))
	print("CLIP chunks=%d" % w.chunks.size())
	# 1x2 dead end: walk in, look ahead, down, up and to the sides
	await _walk(pl, -PI / 2.0, 0.0, 3.0)
	await shot("deadend_ahead")
	await _look(pl, -PI / 2.0, -1.2)
	await shot("deadend_down")
	await _look(pl, -PI / 2.0, 0.9)
	await shot("deadend_up")
	await _look(pl, 0.0, 0.0)
	await shot("deadend_side")
	# into its side walls and back corners
	for yaw: float in [PI / 4.0, -PI / 4.0, -3.0 * PI / 4.0]:
		await _walk(pl, yaw, -0.3, 1.2)
		await shot("deadend_y%d" % int(yaw * 10))
	# 1x1 dead end north
	await _place(pl, Vector3(8.5, -12.6, 7.5))
	await _walk(pl, 0.0, 0.0, 2.5)
	await shot("north_ahead")
	await _look(pl, 0.0, -1.3)
	await shot("north_down")
	await _look(pl, PI / 2.0, 0.3)
	await shot("north_wall")
	# room corners
	await _place(pl, Vector3(9.5, -12.6, 9.5))
	for yaw: float in [PI * 0.75, -PI * 0.75, PI * 0.25]:
		await _walk(pl, yaw, -0.9, 2.0)
		await shot("room_y%d" % int(yaw * 10))
	# straight down and straight up
	for p: float in [-1.53, 1.53]:
		await _look(pl, 0.3, p)
		await shot("room_p%d" % int(p * 10))
	# stairs: down to the west, then back up (step-up)
	await _place(pl, Vector3(8.5, -12.6, 9.5))
	await _walk(pl, PI / 2.0, -0.4, 3.5, true)
	await shot("stairs_bottom")
	await _walk(pl, -PI / 2.0, 0.0, 1.5, true)
	await shot("stairs_mid")
	await _walk(pl, -PI / 2.0, 0.0, 2.5, true)
	await shot("stairs_top")
	# closed pit: walls all around, look up into its end
	await _place(pl, Vector3(14.5, -20.6, 2.5))
	for yaw: float in [0.0, PI / 2.0, PI, -PI / 2.0]:
		await _walk(pl, yaw, 0.0, 0.8)
	await _look(pl, 0.0, 1.5)
	await shot("pit_up")
	await _look(pl, PI / 2.0, -0.2)
	await shot("pit_wall")
	# hall: walk into the pillar's corner and up the steps
	await _place(pl, Vector3(5.5, -25.6, 5.5))
	await _walk(pl, -PI * 0.75, -0.2, 2.0)
	await shot("hall_pillar")
	await _look(pl, -PI * 0.75, 0.8)
	await shot("hall_ceiling")
	await _place(pl, Vector3(9.0, -25.6, 4.5))
	await _walk(pl, -PI / 2.0, -0.3, 3.0, true)
	await shot("hall_steps_top")
	await _look(pl, PI / 2.0, -0.5)
	await shot("hall_steps_down")
	await _walk(pl, PI / 2.0, -0.3, 0.6, true)
	await shot("hall_on_step")
	var fsum := 0.0
	var fmax := 0.0
	for f in _floats:
		fsum += f
		fmax = maxf(fmax, f)
	print("CLIP SUMMARY probes=%d see_through=%d near=%d float_avg=%.3f float_max=%.3f" % [_probes, _see, _near,
		fsum / maxf(_floats.size(), 1.0), fmax])
	get_tree().quit()

extends Node3D
## The 3D play scene: meshes the VoxelGrid in chunks, owns the first-person capybara,
## runs water and cave-ins, lights the dig by depth and turns digging into game events.

signal prompt_changed(text: String)
signal interact(kind: String)

const T := preload("res://autoload/content.gd").T
const PlayerScript := preload("res://scripts/player3d.gd")
const HubScript := preload("res://scripts/hub3d.gd")
const CH := 8                      # chunk size (cells)
const BUILD_RANGE := 40            # rows above/below the player kept meshed
const SPAWN := Vector3(8.0, 0.36, -3.0)

var grid: VoxelGrid
var player: Node3D
var hub: Node3D
var env: Environment
var sun: DirectionalLight3D
var sky_mat: ProceduralSkyMaterial
const DAY_LENGTH := 600.0          # seconds of play per day/dusk cycle
var chunks: Dictionary = {}        # Vector3i -> MeshInstance3D (terrain)
var water_chunks: Dictionary = {}  # Vector3i -> MeshInstance3D
var dirty: Dictionary = {}         # Vector3i -> true
var terrain_mat: ShaderMaterial
var water_mat: ShaderMaterial
var chests: Array[Node3D] = []     # one per grid chamber
var glints: Array[Sprite3D] = []
var _glint_t := 0.0
var dust: CPUParticles3D
var screen_fx: ColorRect
var sharpen: ColorRect
var juice: Juice
var remotes: Dictionary = {}       # peer id -> RemotePlayer
var _flash := 0.0
var _fps_t := 0.0
var _fps_frames := 0

var _water_t := 0.0
var _fall_t := 0.0
var _underground := false
var _last_layer := -2
var _toast_cool: Dictionary = {}
var _prompt := ""
var _interact_kind := ""
var _spring_done := false
var _depth_smooth := 0.0


func setup(p_grid: VoxelGrid) -> void:
	grid = p_grid
	_build_env()
	_build_materials()
	hub = Node3D.new()
	hub.set_script(HubScript)
	add_child(hub)
	player = Node3D.new()
	player.set_script(PlayerScript)
	player.world = self
	add_child(player)
	player.camera.make_current()
	juice = Juice.new()
	juice.grid = grid
	juice.camera = player.camera
	add_child(juice)
	var start: Vector3 = GameState.player_pos
	if start == Vector3.ZERO or player_start_blocked(start):
		player.position = SPAWN
		player.rotation.y = PI
	else:
		player.position = start
		player.rotation.y = GameState.player_yaw
	_underground = player.depth() >= 2
	_build_markers()
	_build_chests()
	_build_atmosphere()
	Events.quality_changed.connect(apply_quality)
	apply_quality()
	_rebuild_near(true)
	Events.spring_reached.connect(func() -> void: _spring_done = true)
	Net.world = self
	Net.flush_queue()


func _exit_tree() -> void:
	if Net.world == self:
		Net.world = null


# ---------------- scene setup ----------------

func _build_env() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sky_mat = sm
	sm.sky_top_color = Color("4f8fd6")
	sm.sky_horizon_color = Color("bcd8ee")
	sm.ground_horizon_color = Color("bcd8ee")
	sm.ground_bottom_color = Color("4a4232")
	sm.sun_angle_max = 20.0
	sm.sky_curve = 0.12
	sm.ground_curve = 0.04
	sm.sky_energy_multiplier = 1.05
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.85)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	env.fog_enabled = true
	env.fog_light_color = Color(0.72, 0.8, 0.9)
	env.fog_density = 0.0026
	env.glow_enabled = false
	env.glow_intensity = 0.6
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	env.fog_sky_affect = 0.0
	we.environment = env
	add_child(we)
	sun = DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-55.0), deg_to_rad(35.0), 0.0)
	sun.light_energy = 0.9
	sun.light_color = Color(1.0, 0.95, 0.85)
	sun.shadow_enabled = true
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 40.0
	sun.shadow_blur = 1.5
	add_child(sun)


func _build_materials() -> void:
	terrain_mat = ShaderMaterial.new()
	terrain_mat.shader = preload("res://shaders/terrain.gdshader")
	var arrays := Art.terrain_arrays()
	terrain_mat.set_shader_parameter("albedo_tex", arrays[0])
	terrain_mat.set_shader_parameter("normal_tex", arrays[1])
	terrain_mat.set_shader_parameter("tint", Color(0.92, 0.9, 0.88))
	water_mat = ShaderMaterial.new()
	water_mat.shader = preload("res://shaders/water.gdshader")


func _build_markers() -> void:
	pass   # the dig target and cracks are painted by the terrain shader


func spawn_point() -> Vector3:
	return SPAWN


func player_start_blocked(p: Vector3) -> bool:
	var c := VoxelGrid.cell_at(p)
	return grid.is_solid(c.x, c.y, c.z) or c.y >= grid.depth


## Solid test used by the player: the plot grid, solid ground outside it, and the garden fence.
func solid_at(x: int, r: int, z: int) -> bool:
	if r < 0:
		# invisible garden walls above ground
		return x < Content.GARDEN_MIN or x >= Content.GARDEN_MAX or z < Content.GARDEN_MIN or z >= Content.GARDEN_MAX
	return grid.is_solid(x, r, z)


# ---------------- meshing ----------------

const FACES := [
	# normal, 4 corners (unit cube, y up), shade
	[Vector3i(1, 0, 0), [Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(1, 1, 0), Vector3(1, 1, 1)], 0.8],
	[Vector3i(-1, 0, 0), [Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 1), Vector3(0, 1, 0)], 0.8],
	[Vector3i(0, 1, 0), [Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(0, 1, 0)], 1.0],
	[Vector3i(0, -1, 0), [Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1)], 0.55],
	[Vector3i(0, 0, 1), [Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 1, 1), Vector3(0, 1, 1)], 0.7],
	[Vector3i(0, 0, -1), [Vector3(1, 0, 0), Vector3(0, 0, 0), Vector3(0, 1, 0), Vector3(1, 1, 0)], 0.7],
]


func _chunk_of(x: int, r: int, z: int) -> Vector3i:
	return Vector3i(floori(float(x) / CH), floori(float(r) / CH), floori(float(z) / CH))


func mark_dirty_cell(x: int, r: int, z: int) -> void:
	# smoothing reaches 3 cells, so neighbouring chunks within that radius change too
	for dy: int in [-3, 0, 3]:
		for dz: int in [-3, 0, 3]:
			for dx: int in [-3, 0, 3]:
				var c := _chunk_of(x + dx, r + dy, z + dz)
				if c.x >= 0 and c.z >= 0 and c.x * CH < grid.p and c.z * CH < grid.p and c.y >= 0 and c.y * CH < grid.depth:
					dirty[c] = true


func refresh_indices(changed: PackedInt32Array) -> void:
	for idx in changed:
		var c := grid.coords(idx)
		mark_dirty_cell(c.x, c.y, c.z)


func _variant(x: int, r: int, z: int) -> int:
	return int(absi(x * 73856093 ^ r * 19349663 ^ z * 83492791)) % Art.VARIANTS


# Smooth organic terrain: a surface net over the voxel grid. Each dual cube (between 8 cell centres)
# that straddles solid/air gets one vertex; every solid/air face becomes a quad joining the 4 cubes
# around it. Vertices are then relaxed toward neighbours facing the same way (so thin walls never
# collapse), pushed by noise underground, and shaded with a soft occlusion term. Floors stay flat
# at the cell boundary, so what you see matches what the player collides with.
const PAD := 4
const SB := CH + 2 * PAD
const CUBE_EDGES: Array[Vector2i] = [Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7),
	Vector2i(0, 2), Vector2i(1, 3), Vector2i(4, 6), Vector2i(5, 7),
	Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7)]
var _sb := PackedByteArray()
var _tb := PackedByteArray()        # tile type of every block cell (solid ones)
var _f_l := PackedInt32Array()      # final vertex material layer
var _raw_p := PackedVector3Array()
var _raw_n := PackedVector3Array()
var _raw_s := PackedByteArray()      # 0 unknown, 1 no vertex, 2 vertex
var _s1_p := PackedVector3Array()
var _s1_n := PackedVector3Array()
var _s1_s := PackedByteArray()
var _f_p := PackedVector3Array()
var _f_n := PackedVector3Array()
var _f_a := PackedFloat32Array()
var _f_s := PackedByteArray()
var _noise: FastNoiseLite
var _nbr: Array[int] = []


var _cube_local: Array[Vector3] = []


func _mesher_init() -> void:
	# average of edge midpoints for every corner pattern
	_cube_local.clear()
	for m in 256:
		var acc := Vector3.ZERO
		var cnt := 0
		for e in CUBE_EDGES:
			if ((m >> e.x) & 1) != ((m >> e.y) & 1):
				var a := Vector3(e.x & 1, (e.x >> 1) & 1, (e.x >> 2) & 1)
				var b := Vector3(e.y & 1, (e.y >> 1) & 1, (e.y >> 2) & 1)
				acc += (a + b) * 0.5
				cnt += 1
		_cube_local.append(acc / float(maxi(cnt, 1)) if cnt > 0 else Vector3(0.5, 0.5, 0.5))
	var n := SB * SB * SB
	_sb.resize(n)
	_raw_p.resize(n)
	_raw_n.resize(n)
	_raw_s.resize(n)
	_s1_p.resize(n)
	_s1_n.resize(n)
	_s1_s.resize(n)
	_f_p.resize(n)
	_f_n.resize(n)
	_f_a.resize(n)
	_f_s.resize(n)
	_tb.resize(n)
	_f_l.resize(n)
	_noise = FastNoiseLite.new()
	_noise.seed = 7
	_noise.frequency = 0.55
	_noise.fractal_octaves = 2
	_nbr = [1, -1, SB, -SB, SB * SB, -SB * SB]


func _build_chunk(key: Vector3i) -> void:
	if _sb.is_empty():
		_mesher_init()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var faces := 0
	var p := grid.p
	var depth := grid.depth
	var ox := key.x * CH - PAD
	var oy := key.y * CH - PAD
	var oz := key.z * CH - PAD
	_ox_cache = Vector3(ox, oy, oz)
	var cells := grid.cells
	var solid_count := 0
	for ly in SB:
		var r := oy + ly
		for lz in SB:
			var z := oz + lz
			var row := (ly * SB + lz) * SB
			for lx in SB:
				var x := ox + lx
				var sv := 0
				var tv := 0
				if r >= 0:
					if r >= depth:
						sv = 1
						tv = T.DEEP
					elif x < 0 or x >= p or z < 0 or z >= p:
						sv = 1
						# the plot walls continue the strata of the plot
						tv = grid.base[(r * p + clampi(z, 0, p - 1)) * p + clampi(x, 0, p - 1)]
						if tv == T.AIR or tv == T.POCKET or tv == T.PLUG:
							tv = T.DEEP if r >= Content.CRUST_DEPTH else T.BORDER
					else:
						tv = cells[(r * p + z) * p + x]
						if tv != T.AIR:
							sv = 1
				_sb[row + lx] = sv
				_tb[row + lx] = tv
				solid_count += sv
	if solid_count > 0 and solid_count < SB * SB * SB:
		_raw_s.fill(0)
		_s1_s.fill(0)
		_f_s.fill(0)
		var x0 := PAD - 1 if key.x == 0 else PAD
		var z0 := PAD - 1 if key.z == 0 else PAD
		var y0 := PAD - 1 if key.y == 0 else PAD
		for ly in range(y0, PAD + CH):
			var r := oy + ly
			if r >= depth:
				break
			for lz in range(z0, PAD + CH):
				var z := oz + lz
				if z >= p:
					break
				for lx in range(x0, PAD + CH):
					var x := ox + lx
					if x >= p:
						break
					var inside := x >= 0 and z >= 0 and r >= 0
					var li := (ly * SB + lz) * SB + lx
					var sc := _sb[li]
					# +x, +r (down), +z neighbours
					for axis in 3:
						var step := 1 if axis == 0 else (SB * SB if axis == 1 else SB)
						var sn := _sb[li + step]
						if sc == sn:
							continue
						var nx := x + int(axis == 0)
						var nr := r + int(axis == 1)
						var nz := z + int(axis == 2)
						if not inside and not grid.in_plot(nx, nr, nz):
							continue
						faces += _net_quad(st, Vector3i(lx, ly, lz), axis, sc == 1, Vector3i(x, r, z), Vector3i(nx, nr, nz))
	_set_mesh(chunks, key, st, faces, terrain_mat, true)
	# water stays as flat sheets
	var wst := SurfaceTool.new()
	wst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wfaces := 0
	for r in range(key.y * CH, mini(key.y * CH + CH, depth)):
		for z in range(key.z * CH, mini(key.z * CH + CH, p)):
			for x in range(key.x * CH, mini(key.x * CH + CH, p)):
				if grid.water[(r * p + z) * p + x] != 0:
					wfaces += _water_cell(wst, x, r, z)
	_set_mesh(water_chunks, key, wst, wfaces, water_mat, false)


## Material of a surface vertex: the most common solid tile among the 8 cells of its dual cube.
func _vertex_layer(li: int, nw: Vector3) -> int:
	var best := T.DEEP
	var best_n := 0
	for i in 8:
		var ci := li + (i & 1) + ((i >> 2) & 1) * SB + ((i >> 1) & 1) * SB * SB
		if _sb[ci] == 0:
			continue
		var t := _tb[ci]
		var cnt := 0
		for j in 8:
			var cj := li + (j & 1) + ((j >> 2) & 1) * SB + ((j >> 1) & 1) * SB * SB
			if _sb[cj] == 1 and _tb[cj] == t:
				cnt += 1
		if cnt > best_n or (cnt == best_n and t < best):
			best = t
			best_n = cnt
	if best == T.GRASS:
		if nw.y > 0.45:
			best = T.PACKED
		elif nw.y < -0.3:
			best = T.MUD
	return Art.terrain_layer(best, 0)


func _net_quad(st: SurfaceTool, lc: Vector3i, axis: int, c_solid: bool, gc: Vector3i, gn: Vector3i) -> int:
	# the 4 dual cubes sharing this face
	var ks: Array[Vector3i] = []
	for a: int in [-1, 0]:
		for b: int in [-1, 0]:
			var k := lc
			if axis == 0:
				k += Vector3i(0, a, b)
			elif axis == 1:
				k += Vector3i(a, 0, b)
			else:
				k += Vector3i(a, b, 0)
			ks.append(k)
	# order around the face: (a,b) = (-1,-1), (-1,0), (0,0), (0,-1)
	var ring: Array[Vector3i] = [ks[0], ks[1], ks[3], ks[2]]
	var pos: Array[Vector3] = []
	var nrm: Array[Vector3] = []
	var ao: Array[float] = []
	var lay: Array[int] = []
	for k in ring:
		var li := (k.y * SB + k.z) * SB + k.x
		if not _vertex(li):
			return 0
		if _f_s[li] == 0:
			_final(li)
		pos.append(_f_p[li])
		nrm.append(_f_n[li])
		ao.append(_f_a[li])
		lay.append(_f_l[li])
	# outward direction (toward air) in world space; grid r grows downward
	var out := Vector3(float(axis == 0), -float(axis == 1), float(axis == 2))
	if c_solid:
		pass
	else:
		out = -out
	var tris := QUAD_A if pos[0].distance_squared_to(pos[2]) < pos[1].distance_squared_to(pos[3]) else QUAD_B
	for t in 2:
		var i0 := tris[t * 3]
		var i1 := tris[t * 3 + 1]
		var i2 := tris[t * 3 + 2]
		var cr := (pos[i1] - pos[i0]).cross(pos[i2] - pos[i0])
		var order := PackedInt32Array([i0, i1, i2]) if cr.dot(out) < 0.0 else PackedInt32Array([i0, i2, i1])
		# two materials per triangle: the majority (A) and one other (B), blended per vertex
		var l0 := lay[i0]
		var l1 := lay[i1]
		var l2 := lay[i2]
		var la := l0 if (l0 == l1 or l0 == l2) else (l1 if l1 == l2 else l0)
		var lb := la
		for l: int in [l0, l1, l2]:
			if l != la:
				lb = l
				break
		var mats := Vector2(la, lb)
		for i in order:
			st.set_color(Color(ao[i], ao[i], ao[i]))
			st.set_normal(nrm[i])
			st.set_uv(Vector2(1.0 if (lay[i] == lb and lb != la) else 0.0, 0.0))
			st.set_uv2(mats)
			st.add_vertex(pos[i])
	return 1


## Raw surface-net vertex of the dual cube at local index li (cells li .. li+1 on each axis).
func _vertex(li: int) -> bool:
	var stt := _raw_s[li]
	if stt != 0:
		return stt == 2
	var lx := li % SB
	var lz := (li / SB) % SB
	var ly := li / (SB * SB)
	if lx < 0 or lx > SB - 2 or lz > SB - 2 or ly > SB - 2:
		_raw_s[li] = 1
		return false
	var mask := 0
	var gx := 0
	var gy := 0
	var gz := 0
	for i in 8:
		if _sb[li + (i & 1) + ((i >> 2) & 1) * SB + ((i >> 1) & 1) * SB * SB] == 1:
			mask |= 1 << i
			gx += (i & 1) * 2 - 1
			gy += ((i >> 1) & 1) * 2 - 1
			gz += ((i >> 2) & 1) * 2 - 1
	if mask == 0 or mask == 255:
		_raw_s[li] = 1
		return false
	var local: Vector3 = _cube_local[mask]
	var grad := Vector3(gx, gy, gz)
	# grid space (x, r, z) of cell centres: cell l has centre l + 0.5
	var g := Vector3(lx, ly, lz) + Vector3(0.5, 0.5, 0.5) + local
	_raw_p[li] = g
	# outward normal in grid space points away from the solid cells
	_raw_n[li] = (-grad).normalized() if grad.length_squared() > 0.0001 else Vector3(0, -1, 0)
	_raw_s[li] = 2
	return true


func _smooth1(li: int) -> void:
	if _s1_s[li] != 0:
		return
	var n0 := _raw_n[li]
	var acc := _raw_p[li]
	var nacc := n0
	var w := 1.0
	for d in _nbr:
		if d == 0:
			continue
		var lj := li + d
		if lj < 0 or lj >= _raw_s.size():
			continue
		if _vertex(lj) and _raw_n[lj].dot(n0) > -0.3:
			acc += _raw_p[lj]
			nacc += _raw_n[lj]
			w += 1.0
	var sp := acc / w
	var base := _raw_p[li]
	_s1_p[li] = base.lerp(sp, 0.8)
	_s1_n[li] = nacc.normalized()
	_s1_s[li] = 2


## Final vertex (world position, world normal, occlusion), stored in _f_*.
func _final(li: int) -> void:
	_smooth1(li)
	var n0 := _s1_n[li]
	var acc := _s1_p[li]
	var nacc := n0
	var w := 1.0
	for d in _nbr:
		if d == 0:
			continue
		var lj := li + d
		if lj < 0 or lj >= _raw_s.size():
			continue
		if _vertex(lj):
			_smooth1(lj)
			if _s1_n[lj].dot(n0) > -0.3:
				acc += _s1_p[lj]
				nacc += _s1_n[lj]
				w += 1.0
	var g := _s1_p[li].lerp(acc / w, 0.7)
	# stay inside the dual cube so collisions and visuals never drift apart
	var lx := li % SB
	var lz := (li / SB) % SB
	var ly := li / (SB * SB)
	var lo := Vector3(lx, ly, lz) + Vector3(0.5, 0.5, 0.5)
	g = g.clamp(lo, lo + Vector3.ONE)
	var gn := nacc.normalized()
	# the drawn wall never stands in front of the collision surface (solidness 0.5):
	# smoothing pulls vertices into the open, so push them back until they sit on it
	# (Newton steps along the field's own gradient, kept inside this dual cube: no spikes, no holes)
	for it in 4:
		var dd := _dens_local(g)
		if dd >= 0.5:
			break
		var e := 0.05
		var grad := Vector3(
			_dens_local(g + Vector3(e, 0, 0)) - _dens_local(g - Vector3(e, 0, 0)),
			_dens_local(g + Vector3(0, e, 0)) - _dens_local(g - Vector3(0, e, 0)),
			_dens_local(g + Vector3(0, 0, e)) - _dens_local(g - Vector3(0, 0, e))) / (2.0 * e)
		var gl := grad.length()
		if gl < 0.05:
			break
		g += grad / gl * minf((0.5 - dd) / gl + 0.01, 0.3)
		g = g.clamp(lo, lo + Vector3.ONE)
	var wp := Vector3(g.x + (_ox_cache.x), -(g.y + _ox_cache.y), g.z + _ox_cache.z)
	var nw := Vector3(gn.x, -gn.y, gn.z)
	# organic bumps underground (the lawn stays flat to meet the garden)
	var k := clampf((-wp.y - 0.6) / 1.4, 0.0, 1.0)
	if k > 0.0:
		wp -= nw * (absf(_noise.get_noise_3dv(wp)) * 0.17 * k)
	# soft occlusion from the solid fraction around the cube (stride-3 corners of a 4x4x4 block)
	var f := 0
	var tot := 0
	for dy: int in [-1, 2]:
		for dz: int in [-1, 2]:
			for dx: int in [-1, 2]:
				var lj: int = li + (dy * SB + dz) * SB + dx
				if lj >= 0 and lj < _sb.size():
					f += _sb[lj]
					tot += 1
	_f_p[li] = wp
	_f_n[li] = nw
	_f_l[li] = _vertex_layer(li, nw)
	_f_a[li] = clampf(1.3 - 0.8 * float(f) / float(maxi(tot, 1)), 0.5, 1.0)
	_f_s[li] = 1


var _ox_cache := Vector3.ZERO


## Trilinear solidness of the chunk's local cell buffer at a grid-space point (cell l centred at l + 0.5).
func _dens_local(g: Vector3) -> float:
	var gx := g.x - 0.5
	var gy := g.y - 0.5
	var gz := g.z - 0.5
	var x0 := clampi(int(floor(gx)), 0, SB - 2)
	var y0 := clampi(int(floor(gy)), 0, SB - 2)
	var z0 := clampi(int(floor(gz)), 0, SB - 2)
	var fx := clampf(gx - x0, 0.0, 1.0)
	var fy := clampf(gy - y0, 0.0, 1.0)
	var fz := clampf(gz - z0, 0.0, 1.0)
	var i0 := (y0 * SB + z0) * SB + x0
	var a := lerpf(lerpf(_sb[i0], _sb[i0 + 1], fx), lerpf(_sb[i0 + SB * SB], _sb[i0 + SB * SB + 1], fx), fy)
	var b := lerpf(lerpf(_sb[i0 + SB], _sb[i0 + SB + 1], fx), lerpf(_sb[i0 + SB * SB + SB], _sb[i0 + SB * SB + SB + 1], fx), fy)
	return lerpf(a, b, fz)
var QUAD_A := PackedInt32Array([0, 1, 2, 0, 2, 3])
var QUAD_B := PackedInt32Array([0, 1, 3, 1, 2, 3])


func _water_cell(st: SurfaceTool, x: int, r: int, z: int) -> int:
	# only the open surface of a pool: a flat sheet, pushed under the rounded walls around it
	if grid.is_water(x, r - 1, z) or grid.is_solid(x, r - 1, z):
		return 0
	var y := -float(r) - 0.14
	var x0 := float(x) - (0.45 if grid.is_solid(x - 1, r, z) else 0.0)
	var x1 := float(x) + 1.0 + (0.45 if grid.is_solid(x + 1, r, z) else 0.0)
	var z0 := float(z) - (0.45 if grid.is_solid(x, r, z - 1) else 0.0)
	var z1 := float(z) + 1.0 + (0.45 if grid.is_solid(x, r, z + 1) else 0.0)
	var c := [Vector3(x0, y, z1), Vector3(x1, y, z1), Vector3(x1, y, z0), Vector3(x0, y, z0)]
	for i: int in [0, 2, 1, 0, 3, 2]:
		st.set_normal(Vector3.UP)
		st.add_vertex(c[i])
	return 1


func _set_mesh(store: Dictionary, key: Vector3i, st: SurfaceTool, faces: int, m: Material, shadows: bool) -> void:
	var mi: MeshInstance3D = store.get(key)
	if faces == 0:
		if mi:
			mi.queue_free()
			store.erase(key)
		return
	if mi == null:
		mi = MeshInstance3D.new()
		if not shadows:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		store[key] = mi
	var mesh := st.commit()
	mesh.surface_set_material(0, m)
	mi.mesh = mesh


func _rebuild_near(all_now: bool) -> void:
	var pr := VoxelGrid.cell_at(player.position).y
	var lo := maxi(0, floori(float(pr - BUILD_RANGE) / CH))
	var hi := mini((grid.depth - 1) / CH, floori(float(pr + BUILD_RANGE) / CH))
	for cy in range(lo, hi + 1):
		for cz in range(grid.p / CH):
			for cx in range(grid.p / CH):
				var k := Vector3i(cx, cy, cz)
				if not chunks.has(k) and not dirty.has(k) and not _built.has(k):
					dirty[k] = true
	# drop far chunks
	for k: Vector3i in chunks.keys():
		if k.y < lo - 1 or k.y > hi + 1:
			(chunks[k] as Node).queue_free()
			chunks.erase(k)
			_built.erase(k)
			if water_chunks.has(k):
				(water_chunks[k] as Node).queue_free()
				water_chunks.erase(k)
	var budget := 1000 if all_now else 12
	# meshing time per frame: a share of the frame the player asked for (high FPS caps get less)
	var cap := Settings.fps_limit if Settings.fps_limit > 0 else 240
	var t_end := Time.get_ticks_usec() + clampi(int(400000.0 / cap), 1500, 7000)
	# nearest first
	var keys := dirty.keys()
	var pc := _chunk_of(int(player.position.x), pr, int(player.position.z))
	keys.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return (a - pc).length_squared() < (b - pc).length_squared())
	for k: Vector3i in keys:
		if budget <= 0:
			break
		if k.y < lo - 1 or k.y > hi + 1:
			dirty.erase(k)
			continue
		if not all_now and budget < 12 and Time.get_ticks_usec() > t_end:
			break
		_build_chunk(k)
		_built[k] = true
		dirty.erase(k)
		budget -= 1


var _built: Dictionary = {}


## Throws away every chunk mesh and rebuilds what is near the player (after big edits).
func remesh_all() -> void:
	for k: Vector3i in chunks.keys():
		(chunks[k] as Node).queue_free()
	for k: Vector3i in water_chunks.keys():
		(water_chunks[k] as Node).queue_free()
	chunks.clear()
	water_chunks.clear()
	_built.clear()
	dirty.clear()
	_rebuild_near(true)


# ---------------- loop ----------------

func _process(delta: float) -> void:
	if grid == null or player == null:
		return
	var pc := VoxelGrid.cell_at(player.position)
	_water_t += delta
	if _water_t >= 0.12:
		_water_t = 0.0
		var ch := grid.step_water(pc.y - 30, pc.y + 30)
		if not ch.is_empty():
			refresh_indices(ch)
	_fall_t += delta
	if _fall_t >= 0.07:
		var res := grid.step_falling(_fall_t, pc.y - 20, pc.y + 20, player.occupied_cells())
		_fall_t = 0.0
		var ch2: PackedInt32Array = res["changed"]
		if not ch2.is_empty():
			refresh_indices(ch2)
		if res["hit"]:
			_cave_in_hit()
	_rebuild_near(false)
	var below_ground: bool = player.position.y < -0.4
	var d: int = player.depth()
	GameState.update_depth(d)
	Events.depth_changed.emit(d)
	var layer := Content.layer_for_depth(d) if below_ground and d >= 1 else -1
	if layer != _last_layer:
		_last_layer = layer
		Events.layer_entered.emit(layer)
		Audio.play_music(layer)
		GameState.on_layer_lore(layer)
	if d != _lore_depth:
		_lore_depth = d
		GameState.on_depth_lore(d)
	if d >= 2:
		_underground = true
	elif _underground and not below_ground and player.on_floor:
		_underground = false
		_on_surfaced()
	_update_light(delta)
	_update_markers()
	_update_glints(delta)
	var below: bool = player.position.y < -2.0
	dust.emitting = below
	dust.global_position = player.position
	_flash = maxf(_flash - delta * 2.0, 0.0)
	var dusk_now: float = dusk_amount()
	if hub and hub.visible:
		hub.set_player_pos(player.position)
		hub.set_dusk(dusk_now)
	var smat := screen_fx.material as ShaderMaterial
	var surf_k: float = 1.0 - clampf(-player.position.y / 12.0, 0.0, 1.0)
	smat.set_shader_parameter("underwater", 1.0 if player.head_in_water() else 0.0)
	smat.set_shader_parameter("vignette", lerpf(0.22, 0.58, clampf(-player.position.y / 20.0, 0.0, 1.0)))
	smat.set_shader_parameter("warmth", (0.03 + dusk_now * 0.07) * surf_k)
	smat.set_shader_parameter("flash", _flash)
	_update_prompt()
	_auto_quality(delta)
	GameState.player_pos = player.position
	GameState.player_yaw = player.rotation.y
	if _spring_done:
		_spring_done = false
		interact.emit("spring")


# Per-layer air: [fog colour, ambient colour, lantern colour, saturation, contrast]
const ATMOS := [
	[Color(0.05, 0.035, 0.022), Color(0.22, 0.16, 0.11), Color(1.0, 0.84, 0.58), 1.06, 1.05],   # mud: warm earth
	[Color(0.07, 0.03, 0.02), Color(0.26, 0.13, 0.09), Color(1.0, 0.78, 0.55), 1.12, 1.06],    # clay: terracotta
	[Color(0.035, 0.04, 0.022), Color(0.17, 0.17, 0.1), Color(1.0, 0.88, 0.6), 1.02, 1.08],    # roots: mossy amber
	[Color(0.07, 0.055, 0.03), Color(0.25, 0.2, 0.13), Color(1.0, 0.9, 0.66), 1.0, 1.05],      # gravel/sandstone: dust
	[Color(0.05, 0.052, 0.05), Color(0.2, 0.2, 0.19), Color(0.95, 0.95, 0.9), 0.9, 1.1],       # limestone: pale bone
	[Color(0.02, 0.05, 0.075), Color(0.13, 0.21, 0.28), Color(0.78, 0.9, 1.0), 1.05, 1.08],    # river: deep teal
	[Color(0.06, 0.018, 0.01), Color(0.22, 0.09, 0.06), Color(1.0, 0.66, 0.45), 1.15, 1.12],   # basalt: embers
]
var _atmo_fog := Color(0.05, 0.035, 0.022)
var _atmo_amb := Color(0.22, 0.16, 0.11)
var _atmo_lamp := Color(1.0, 0.84, 0.58)
var _atmo_sat := 1.0
var _lore_depth := -1
var _atmo_con := 1.0


func _update_light(delta: float) -> void:
	var depth_now := maxf(-player.position.y, 0.0)
	_depth_smooth = lerpf(_depth_smooth, depth_now, minf(delta * 3.0, 1.0))
	var k := clampf((_depth_smooth - 2.0) / 22.0, 0.0, 1.0)
	# a gentle day -> golden dusk -> day cycle on the surface
	var dusk := dusk_amount()
	var surface := Color(0.75, 0.78, 0.85).lerp(Color(0.85, 0.62, 0.5), dusk)
	if GameState.finished:
		surface = surface.lerp(Color(0.85, 0.8, 0.75), 0.5)
	sky_mat.sky_top_color = Color("4f8fd6").lerp(Color("3b3f7a"), dusk)
	sky_mat.sky_horizon_color = Color("bcd8ee").lerp(Color("f0a070"), dusk)
	sky_mat.ground_horizon_color = sky_mat.sky_horizon_color
	sun.light_color = Color(1.0, 0.95, 0.85).lerp(Color(1.0, 0.6, 0.35), dusk)
	# every layer has its own air: fog, ambient, lantern tone and colour grading, blended as you descend
	var li := Content.layer_for_depth(int(maxf(_depth_smooth, 0.0)))
	var at: Array = ATMOS[clampi(li, 0, ATMOS.size() - 1)]
	var bk := minf(delta * 1.2, 1.0)
	_atmo_fog = _atmo_fog.lerp(at[0], bk)
	_atmo_amb = _atmo_amb.lerp(at[1], bk)
	_atmo_lamp = _atmo_lamp.lerp(at[2], bk)
	_atmo_sat = lerpf(_atmo_sat, float(at[3]), bk)
	_atmo_con = lerpf(_atmo_con, float(at[4]), bk)
	env.ambient_light_color = surface.lerp(_atmo_amb, k)
	env.ambient_light_energy = lerpf(0.55, 0.62, k)
	sun.light_energy = lerpf(0.9, 0.0, clampf((_depth_smooth - 1.0) / 10.0, 0.0, 1.0))
	env.fog_light_color = Color(0.72, 0.8, 0.9).lerp(Color(0.9, 0.6, 0.45), dusk).lerp(_atmo_fog, k)
	player.light.light_color = Color(1.0, 0.86, 0.6).lerp(_atmo_lamp, k)
	env.adjustment_enabled = true
	env.adjustment_saturation = lerpf(1.08 - dusk * 0.05, _atmo_sat, k)
	env.adjustment_contrast = lerpf(1.04, _atmo_con, k)
	env.fog_density = lerpf(0.0026, 0.065, k)
	# no sky reflections in the tunnels (glossy claws and gems would mirror a sky that is not there)
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED if k > 0.3 else Environment.REFLECTION_SOURCE_BG
	player.light.visible = k > 0.02
	if player.paw_light:
		player.paw_light.light_energy = 0.9 * k
	# the sun cannot reach the tunnels: skip its shadows and the garden there
	var on_surface := _depth_smooth < 6.0
	sun.shadow_enabled = on_surface and Settings.quality > 0
	if env.volumetric_fog_enabled:
		env.volumetric_fog_density = lerpf(0.004, 0.012, k)
		env.volumetric_fog_albedo = Color(0.9, 0.85, 0.75).lerp(Color(0.5, 0.42, 0.34), k)
	sun.visible = _depth_smooth < 12.0
	hub.visible = player.position.y > -14.0


## Graphics quality: 3D render scale, shadow detail and grass density.
## Ultra (3) on the Forward+ engine adds SSAO, SSIL, SDFGI, volumetric fog, soft shadows and FSR2/TAA.
func apply_quality() -> void:
	var q := Settings.quality
	var adv := Settings.advanced_engine()
	var hi := q >= 2
	var vp := get_viewport()
	vp.scaling_3d_scale = [0.55, 0.75, 1.0, 1.0][q]
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if (adv and q == 3) else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if hi else DirectionalLight3D.SHADOW_ORTHOGONAL)
	sun.directional_shadow_max_distance = 80.0 if q == 3 else (60.0 if hi else 40.0)
	RenderingServer.directional_shadow_atlas_set_size(4096 if hi else 2048, true)
	env.glow_enabled = hi
	vp.msaa_3d = Viewport.MSAA_2X if hi else Viewport.MSAA_DISABLED
	var ultra := adv and q == 3
	env.ssao_enabled = ultra
	env.ssil_enabled = ultra
	# Ultra = the full Vulkan engine: real-time global illumination, reflections, volumetric fog
	env.sdfgi_enabled = ultra
	env.ssr_enabled = ultra
	env.volumetric_fog_enabled = ultra
	if ultra:
		vp.msaa_3d = Viewport.MSAA_DISABLED
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR2
		vp.scaling_3d_scale = 0.77
		env.ssao_radius = 1.2
		env.ssao_intensity = 2.2
		env.ssil_radius = 4.0
		env.sdfgi_use_occlusion = true
		env.sdfgi_cascades = 4
		env.sdfgi_min_cell_size = 0.2
		env.sdfgi_energy = 1.0
		env.sdfgi_bounce_feedback = 0.5
		env.sdfgi_read_sky_light = true
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.2
		env.ssr_fade_out = 2.5
		env.ssr_depth_tolerance = 0.3
		env.volumetric_fog_density = 0.01
		env.volumetric_fog_gi_inject = 0.6
		env.volumetric_fog_length = 48.0
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.glow_intensity = 0.45
		sun.light_angular_distance = 1.2
		sun.shadow_blur = 1.5
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_HIGH)
		RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM)
		player.light.shadow_enabled = true
	else:
		env.tonemap_mode = Environment.TONE_MAPPER_AGX if hi else Environment.TONE_MAPPER_FILMIC
		sun.light_angular_distance = 0.8 if hi else 0.0
		player.light.shadow_enabled = false
	if sharpen:
		sharpen.visible = hi and not ultra
		(sharpen.material as ShaderMaterial).set_shader_parameter("amount", 0.35)
	if hub.grass:
		hub.grass.multimesh.visible_instance_count = [hub.grass.multimesh.instance_count / 3, -1, -1, -1][q]
	if terrain_mat:
		terrain_mat.set_shader_parameter("detail", 0.0 if q == 0 else 1.0)


## First run on a slow machine: measure a few seconds of play and step the quality down once.
func _auto_quality(delta: float) -> void:
	if not Settings.quality_auto or get_tree().paused:
		return
	# never during tests, tours or probes (they must not touch the player's settings)
	if DisplayServer.get_name() == "headless" or not OS.get_cmdline_user_args().is_empty():
		return
	_fps_t += delta
	if _fps_t < 3.0:
		return
	_fps_frames += 1
	if _fps_t < 8.0:
		return
	var fps := _fps_frames / (_fps_t - 3.0)
	if fps < 35.0 and Settings.quality > 0:
		Settings.quality -= 1
		apply_quality()
		print("auto quality: %.1f fps -> level %d" % [fps, Settings.quality])
		if fps < 22.0 and Settings.quality > 0:
			Settings.quality -= 1
			apply_quality()
	Settings.quality_auto = false
	Settings.save()


## 0 = full day, 1 = deepest dusk. Dusk fills the last fifth of each cycle.
func dusk_amount() -> float:
	var phase := fmod(GameState.playtime / DAY_LENGTH, 1.0)
	return clampf(sin(clampf((phase - 0.78) / 0.22, 0.0, 1.0) * PI), 0.0, 1.0) * 0.85


var target_damage := 0.0     # 0..1 progress of the aimed cell (read by the HUD crosshair)
var target_state := 0        # 0 nothing, 1 diggable, 2 too hard / unbreakable
var hits := 0                # counters the HUD watches for hit markers
var breaks := 0
var crits := 0
const CRIT_CHANCE := 0.1
var _streak_n := 0
var _streak_last := -10.0


## Digging without stopping pays: every 10 blocks in a streak drop a little bag of yuzus.
func _streak_reward() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	_streak_n = _streak_n + 1 if now - _streak_last < 2.2 else 1
	_streak_last = now
	if _streak_n % 10 == 0:
		var layer := maxi(Content.layer_for_depth(player.depth()), 0)
		var bonus := (3 + layer * 4) * (_streak_n / 10)
		GameState.add_yuzu(bonus)
		juice.yuzu_burst(player.global_position + (-player.camera.global_basis.z) * 0.8, mini(bonus, 12))
		Events.toast.emit(tr("TOAST_STREAK") % [_streak_n, bonus], 1)
var blocks := 0


func _update_markers() -> void:
	var aim: Dictionary = player.aim
	_crack_pulse = maxf(_crack_pulse - get_process_delta_time() * 8.0, 0.0)
	target_damage = 0.0
	target_state = 0
	if aim.get("hit", false):
		var c: Vector3i = aim["cell"]
		var dmg := 0.0
		target_state = 2
		if grid.in_plot(c.x, c.y, c.z):
			var t := grid.get_tile(c.x, c.y, c.z)
			var idx := grid.idx_of(c.x, c.y, c.z)
			var def: Dictionary = Content.TILES[t]
			if bool(def.get("breakable", true)) and float(def["hard"]) > 0.0 and int(def.get("tier", 0)) <= GameState.tool_tier():
				target_state = 1
			if grid.damage.has(idx) and float(def["hard"]) > 0.0:
				dmg = float(grid.damage[idx]) / float(def["hard"])
		target_damage = clampf(dmg, 0.0, 1.0)
		terrain_mat.set_shader_parameter("target_pos", VoxelGrid.cell_center(c))
		terrain_mat.set_shader_parameter("target_amt", 0.6 + _crack_pulse)
		terrain_mat.set_shader_parameter("crack_amt", clampf(dmg, 0.0, 1.0))
	else:
		terrain_mat.set_shader_parameter("target_amt", 0.0)
		terrain_mat.set_shader_parameter("crack_amt", 0.0)


func _update_prompt() -> void:
	var kind: String = hub.near(player.position)
	if kind == "":
		kind = _near_underground()
	if kind != _interact_kind:
		_interact_kind = kind
		_emit_prompt()


func _emit_prompt() -> void:
	var key := Settings.key_name(&"interact")
	match _interact_kind:
		"stall": _prompt = tr("PROMPT_STALL") % key
		"perch": _prompt = tr("PROMPT_PERCH") % key
		"bath": _prompt = tr("PROMPT_WORKSHOP" if (GameState.finished or GameState.season > 0 or GameState.amber > 0) else "PROMPT_BATH") % key
		"chest": _prompt = tr("PROMPT_CHEST") % key
		"basket": _prompt = tr("PROMPT_BASKET") % key
		_: _prompt = ""
	prompt_changed.emit(_prompt)


func try_interact() -> void:
	match _interact_kind:
		"":
			return
		"chest":
			_open_chest(_near_chest_index())
		"basket":
			var got := GameState.sell_remote()
			if got > 0:
				Audio.play("sell")
				Events.toast.emit(tr("TOAST_BASKET") % got, 0)
				_interact_kind = ""
				_emit_prompt()
		_:
			Audio.play("ui")
			interact.emit(_interact_kind)


# ---------------- underground interactables ----------------

func _near_chest_index() -> int:
	var best := -1
	var best_d := 2.2
	for i in chests.size():
		if GameState.chests.has(i):
			continue
		var d := player.position.distance_to(chests[i].position + Vector3(0, 0.3, 0))
		if d < best_d:
			best_d = d
			best = i
	return best


func _near_underground() -> String:
	if player.position.y > -0.5:
		return ""
	if _near_chest_index() >= 0:
		return "chest"
	if GameState.level(&"basket") > 0 and GameState.bag_count() > 0:
		return "basket"
	return ""


func _build_chests() -> void:
	for i in grid.chambers.size():
		var c: Vector3i = grid.chambers[i]
		var ch := HubScript.model("chest")
		ch.position = Vector3(c.x + 1.0, -c.y - 1.0, c.z + 1.0)
		ch.rotation.y = float(i) * 1.3
		ch.scale = Vector3.ONE * 1.1
		add_child(ch)
		var ap: AnimationPlayer = ch.find_child("AnimationPlayer", true, false)
		if ap:
			ap.play("open" if GameState.chests.has(i) else "closed")
			if GameState.chests.has(i):
				ap.seek(ap.current_animation_length, true)
		var lamp := OmniLight3D.new()
		var relic := Content.relic_in_chest(GameState.season, i) != &""
		lamp.light_color = Color(0.55, 1.0, 0.75) if relic else Color(1.0, 0.8, 0.45)
		lamp.light_energy = 0.0 if GameState.chests.has(i) else (1.8 if relic else 0.8)
		lamp.omni_range = 2.5
		lamp.position = Vector3(0, 0.5, 0)
		lamp.name = "Glow"
		ch.add_child(lamp)
		chests.append(ch)


func _open_chest(i: int) -> void:
	if i < 0:
		return
	var reward := GameState.open_chest(i)
	var ch := chests[i]
	var ap: AnimationPlayer = ch.find_child("AnimationPlayer", true, false)
	if ap:
		ap.play("open")
	(ch.get_node("Glow") as OmniLight3D).light_energy = 0.0
	Audio.play("rare")
	_flash = 0.5
	_debris(ch.position + Vector3(0, 0.5, 0), Color("8a6a40"), 10)
	juice.yuzu_burst(ch.position + Vector3(0, 0.6, 0), 8)
	if Content.relic_in_chest(GameState.season, i) != &"":
		juice.pop_find(ch.position + Vector3(0, 0.7, 0), &"star_stone", true)
		_flash = 0.8
	Events.toast.emit(tr("TOAST_CHEST") % reward, 2)
	_interact_kind = ""
	_emit_prompt()


## Keen whiskers: finds and unopened chests glint through the earth near the capybara.
func _update_glints(delta: float) -> void:
	_glint_t -= delta
	var radius := float(Content.upgrade_value(&"whiskers", GameState.level(&"whiskers")))
	if radius <= 0.0:
		for g in glints:
			g.visible = false
		return
	if _glint_t > 0.0:
		for g in glints:
			if g.visible:
				g.modulate.a = 0.45 + 0.35 * sin(Time.get_ticks_msec() / 200.0 + g.position.x)
		return
	_glint_t = 0.5
	var pc := VoxelGrid.cell_at(player.position)
	var ri := int(ceil(radius))
	var spots: Array[Vector3] = []
	for rr in range(pc.y - ri, pc.y + ri + 1):
		for zz in range(pc.z - ri, pc.z + ri + 1):
			for xx in range(pc.x - ri, pc.x + ri + 1):
				if spots.size() >= 24 or not grid.in_plot(xx, rr, zz):
					continue
				if Vector3(xx - pc.x, rr - pc.y, zz - pc.z).length() > radius:
					continue
				if grid.find_at(xx, rr, zz) != &"":
					spots.append(VoxelGrid.cell_center(Vector3i(xx, rr, zz)))
	for i in chests.size():
		if not GameState.chests.has(i) and chests[i].position.distance_to(player.position) < radius * 2.5:
			spots.append(chests[i].position + Vector3(0, 0.5, 0))
	while glints.size() < spots.size():
		var g := Sprite3D.new()
		g.texture = Art.soft_sparkle()
		g.pixel_size = 0.009
		g.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		g.no_depth_test = true
		g.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		g.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED
		g.shaded = false
		add_child(g)
		glints.append(g)
	for i in glints.size():
		glints[i].visible = i < spots.size()
		if i < spots.size():
			glints[i].position = spots[i]


func _build_atmosphere() -> void:
	dust = CPUParticles3D.new()
	dust.amount = 70
	dust.lifetime = 7.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(4, 2.5, 4)
	dust.gravity = Vector3(0, -0.03, 0)
	dust.initial_velocity_min = 0.02
	dust.initial_velocity_max = 0.12
	dust.spread = 180.0
	dust.scale_amount_min = 0.5
	dust.scale_amount_max = 1.3
	var qm := QuadMesh.new()
	qm.size = Vector2(0.025, 0.025)
	var dm := StandardMaterial3D.new()
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_color = Color(1.0, 0.9, 0.7, 0.35)
	qm.material = dm
	dust.mesh = qm
	dust.emitting = false
	add_child(dust)
	var sl := CanvasLayer.new()
	sl.layer = -10
	add_child(sl)
	sharpen = ColorRect.new()
	sharpen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sharpen.size = Vector2(4096, 4096)
	var shm := ShaderMaterial.new()
	shm.shader = preload("res://shaders/sharpen.gdshader")
	sharpen.material = shm
	sl.add_child(sharpen)
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	screen_fx = ColorRect.new()
	screen_fx.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen_fx.position = Vector2.ZERO
	screen_fx.size = Vector2(4096, 4096)
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://shaders/screen.gdshader")
	screen_fx.material = sm
	layer.add_child(screen_fx)


func _on_surfaced() -> void:
	GameState.refill()
	Events.surfaced.emit()


func _toast(key: String, kind: int = 0, cooldown: float = 2.5) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if now < float(_toast_cool.get(key, -100.0)):
		return
	_toast_cool[key] = now + cooldown
	var text := tr(key)
	if key == "TOAST_FLOOD":
		text = text % [Settings.key_name(&"up"), Settings.key_name(&"plug")]
	Events.toast.emit(text, kind)


# ---------------- actions ----------------

## True when the claws can break this cell right now (for the paw animation).
func can_dig(c: Vector3i) -> bool:
	var t := grid.get_tile(c.x, c.y, c.z)
	if t == T.AIR or not grid.in_plot(c.x, c.y, c.z):
		return false
	var def: Dictionary = Content.TILES[t]
	return bool(def["breakable"]) and GameState.tool_tier() >= int(def["tier"])


func try_dig(c: Vector3i, underwater: bool) -> void:
	var t := grid.get_tile(c.x, c.y, c.z)
	if t == T.AIR:
		return
	var def: Dictionary = Content.TILES[t]
	if not grid.in_plot(c.x, c.y, c.z) or not bool(def["breakable"]):
		Audio.play("clang", 0.7, -6.0)
		_toast("TOAST_UNBREAKABLE")
		blocks += 1
		player.shake(0.05)
		juice.sparks(VoxelGrid.cell_center(c), (player.camera.global_position - VoxelGrid.cell_center(c)).normalized())
		return
	if GameState.tool_tier() < int(def["tier"]):
		Audio.play("clang", 1.0, -4.0)
		_toast("TOAST_TOO_HARD")
		blocks += 1
		player.shake(0.05)
		juice.sparks(VoxelGrid.cell_center(c), (player.camera.global_position - VoxelGrid.cell_center(c)).normalized())
		return
	if not GameState.use_stamina(1.0):
		Audio.play("no", 1.0, -8.0)
		_toast("TOAST_NO_STAMINA")
		return
	var power := GameState.dig_power() * (0.5 if underwater else 1.0)
	# critical hit: one swipe in ten lands twice as hard, with a chime and golden sparks
	if randf() < CRIT_CHANCE:
		power *= 2.0
		crits += 1
		Audio.play("crit", randf_range(0.95, 1.08), -7.0)
		player.shake(0.07)
		juice.sparks(VoxelGrid.cell_center(c), (player.camera.global_position - VoxelGrid.cell_center(c)).normalized())
	_hit_cell(c, power, true)
	# wide claws: the same swipe also hits the cells around the target, across the view
	var wide := int(Content.upgrade_value(&"wide", GameState.level(&"wide")))
	if wide > 1:
		var look: Vector3 = -player.camera.global_basis.z
		var ax := absf(look.x)
		var ay := absf(look.y)
		var az := absf(look.z)
		var u := Vector3i(0, 1, 0)
		var v := Vector3i(0, 0, 1)
		if ay >= ax and ay >= az:
			u = Vector3i(1, 0, 0)
		elif ax >= az:
			v = Vector3i(0, 0, 1)
		else:
			v = Vector3i(1, 0, 0)
		var offs: Array[Vector3i] = [u, -u, v, -v]
		if wide >= 9:
			offs.append_array([u + v, u - v, -u + v, -u - v])
		var pcells: Array[Vector3i] = player.occupied_cells()
		for o in offs:
			var nc := c + o
			if pcells.has(nc):
				continue
			var nt := grid.get_tile(nc.x, nc.y, nc.z)
			if nt == T.AIR or not grid.in_plot(nc.x, nc.y, nc.z) or nt == T.CRUST:
				continue
			var nd: Dictionary = Content.TILES[nt]
			if bool(nd["breakable"]) and GameState.tool_tier() >= int(nd["tier"]):
				_hit_cell(nc, power, false)


func _hit_cell(c: Vector3i, power: float, main_hit: bool) -> void:
	var def: Dictionary = Content.TILES[grid.get_tile(c.x, c.y, c.z)]
	var res := grid.hit(c.x, c.y, c.z, power, GameState.tool_tier())
	var center := VoxelGrid.cell_center(c)
	match String(res["result"]):
		"hit":
			if main_hit:
				hits += 1
				Net.send_hit(c)
				Audio.play("dig", randf_range(0.85, 1.15) * (1.2 - minf(float(def["hard"]) / 20.0, 0.5)), -4.0)
				player.shake(0.025)
				_crack_pulse = 1.0
			_debris(center, def["col2"] as Color, 4 if main_hit else 2)
		"broken":
			Net.send_break(c)
			GameState.cells_dug += 1
			refresh_indices(res["changed"])
			mark_dirty_cell(c.x, c.y, c.z)
			if main_hit:
				breaks += 1
				_streak_reward()
				if player.has_method("on_break"):
					player.on_break()
				Audio.play("break", randf_range(0.9, 1.1), -3.0)
				player.shake(0.06)
				_hit_stop(0.045)
			_debris(center, def["col2"] as Color, 14 if main_hit else 6)
			var fid: StringName = res["find"]
			if fid != &"":
				if GameState.add_find(fid):
					var rare := int(Content.find(fid)["rarity"]) == 2
					Audio.play("rare" if rare else "pickup", 1.0, -4.0)
					juice.pop_find(center, fid, rare)
					if rare:
						_flash = 0.35
				else:
					Audio.play("no", 1.0, -10.0)
					_toast("TOAST_BAG_FULL", 1, 4.0)
			if res["flood"]:
				Audio.play("splash")
				_toast("TOAST_FLOOD", 1, 6.0)
				Events.flood_started.emit(Vector2i(c.x, c.y))
			if res["crust"]:
				_spring_done = true


var _crack_pulse := 0.0


func try_plug(c: Vector3i) -> void:
	if GameState.plugs <= 0:
		_toast("TOAST_NO_PLUGS")
		Audio.play("no", 1.0, -8.0)
		return
	if player.occupied_cells().has(c):
		return
	if grid.place_plug(c.x, c.y, c.z):
		GameState.plugs -= 1
		Events.bag_changed.emit()
		mark_dirty_cell(c.x, c.y, c.z)
		Net.send_plug(c)
		Audio.play("plug")


func use_rope() -> void:
	if not _underground:
		return
	if GameState.ropes_left <= 0:
		_toast("TOAST_NO_ROPE")
		Audio.play("no", 1.0, -8.0)
		return
	GameState.ropes_left -= 1
	Events.stamina_changed.emit()
	Audio.play("rope")
	_toast("TOAST_ROPE", 0, 0.5)
	send_player_home()
	_underground = true


func _cave_in_hit() -> void:
	Audio.play("hit")
	if GameState.has_seated(&"turtle"):
		_toast("TOAST_SHIELD", 0, 1.0)
		return
	player.stunned(1.2)
	GameState.use_stamina(minf(GameState.stamina, GameState.max_stamina() * 0.25))
	_toast("TOAST_CAVEIN", 1, 1.0)


func send_player_home() -> void:
	player.position = SPAWN
	player.rotation.y = PI
	player.vel = Vector3.ZERO
	_underground = false
	_depth_smooth = 0.0
	_rebuild_near(true)


# ---------------- online ----------------

## What a guest needs to rebuild this world exactly.
func snapshot() -> Dictionary:
	return {"seed": GameState.world_seed, "diff": grid.get_diff(), "water": grid.get_water_list()}


func _remote(id: int) -> RemotePlayer:
	var rp: RemotePlayer = remotes.get(id)
	if rp == null or not is_instance_valid(rp):
		rp = RemotePlayer.new()
		add_child(rp)
		rp.setup(id, Net.name_of(id), Net.color_of(id))
		remotes[id] = rp
	return rp


func remote_state(id: int, pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	_remote(id).push(pos, yaw, pitch, flags)


func remote_left(id: int) -> void:
	var rp: RemotePlayer = remotes.get(id)
	if rp and is_instance_valid(rp):
		rp.queue_free()
	remotes.erase(id)


func _remote_near(at: Vector3, radius: float) -> float:
	var d: float = player.camera.global_position.distance_to(at)
	return clampf(1.0 - d / radius, 0.0, 1.0)


func remote_hit(id: int, c: Vector3i) -> void:
	if remotes.has(id):
		_remote(id).strike()
	var at := VoxelGrid.cell_center(c)
	var k := _remote_near(at, 18.0)
	if k <= 0.0 or not grid.in_plot(c.x, c.y, c.z):
		return
	var t := grid.get_tile(c.x, c.y, c.z)
	if t == T.AIR:
		return
	Audio.play("dig", randf_range(0.85, 1.1), lerpf(-30.0, -10.0, k))
	_debris(at, Content.TILES[t]["col2"] as Color, 3)


func remote_break(id: int, c: Vector3i) -> void:
	if not grid.in_plot(c.x, c.y, c.z):
		return
	var t := grid.get_tile(c.x, c.y, c.z)
	if t == T.AIR:
		return
	if remotes.has(id):
		_remote(id).strike()
	var res := grid.break_cell(c.x, c.y, c.z)
	refresh_indices(res["changed"])
	mark_dirty_cell(c.x, c.y, c.z)
	var at := VoxelGrid.cell_center(c)
	var k := _remote_near(at, 22.0)
	if k > 0.0:
		Audio.play("break", randf_range(0.9, 1.1), lerpf(-28.0, -8.0, k))
		_debris(at, Content.TILES[t]["col2"] as Color, 8)


func remote_plug(_id: int, c: Vector3i) -> void:
	if grid.place_plug(c.x, c.y, c.z):
		mark_dirty_cell(c.x, c.y, c.z)


func capture_save() -> void:
	GameState.world_diff = grid.get_diff()
	GameState.world_water = grid.get_water_list()
	GameState.player_pos = player.position
	GameState.player_yaw = player.rotation.y


# ---------------- effects ----------------

func _debris(at: Vector3, col: Color, amount: int) -> void:
	var toward: Vector3 = (player.camera.global_position - at).normalized()
	juice.clods(at, toward, col, amount, 1.0 if amount > 6 else 0.7)
	var p := Node3D.new()
	p.position = at + toward * 0.55
	p.set_meta("direction", toward)
	# and a soft puff of dust
	var d := CPUParticles3D.new()
	d.one_shot = true
	d.amount = 5
	d.lifetime = 0.9
	d.explosiveness = 0.9
	d.direction = toward
	d.spread = 70.0
	d.initial_velocity_min = 0.3
	d.initial_velocity_max = 0.9
	d.gravity = Vector3(0, 0.2, 0)
	d.scale_amount_min = 0.6
	d.scale_amount_max = 1.1
	var q := QuadMesh.new()
	q.size = Vector2.ONE * 0.45
	var dm := StandardMaterial3D.new()
	dm.albedo_texture = Art.soft_puff()
	dm.albedo_color = Color(col.r, col.g, col.b, 0.35).lightened(0.2)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	dm.vertex_color_use_as_albedo = true
	q.material = dm
	d.mesh = q
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.9))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	d.color_ramp = fade
	d.position = p.position
	p.free()
	add_child(d)
	d.emitting = true
	get_tree().create_timer(1.3, false).timeout.connect(d.queue_free)


func _pop(at: Vector3, tex: Texture2D) -> void:
	var s := Sprite3D.new()
	s.texture = tex
	s.pixel_size = 0.02
	s.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	s.no_depth_test = true
	s.position = at
	add_child(s)
	var tw := create_tween()
	tw.tween_property(s, "position", player.camera.global_position + Vector3(0, -0.15, 0) - player.camera.global_basis.z * 0.6, 0.45).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(s, "modulate:a", 0.0, 0.45).set_delay(0.25)
	tw.tween_callback(s.queue_free)


## A tiny freeze when a cell breaks: makes each break feel solid.
func _hit_stop(seconds: float) -> void:
	if Engine.time_scale < 1.0:
		return
	Engine.time_scale = 0.08
	await get_tree().create_timer(seconds, true, false, true).timeout
	Engine.time_scale = 1.0

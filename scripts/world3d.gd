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

func _chunk_of(x: int, r: int, z: int) -> Vector3i:
	return Vector3i(floori(float(x) / CH), floori(float(r) / CH), floori(float(z) / CH))


func mark_dirty_cell(x: int, r: int, z: int) -> void:
	# a vertex depends on the cells up to 2 away (its cube, occlusion, normal stencil),
	# so neighbouring chunks within that radius change too
	for dy: int in [-2, 0, 2]:
		for dz: int in [-2, 0, 2]:
			for dx: int in [-2, 0, 2]:
				var c := _chunk_of(x + dx, r + dy, z + dz)
				if c.x >= 0 and c.z >= 0 and c.x * CH < grid.p and c.z * CH < grid.p and c.y >= 0 and c.y * CH < grid.depth:
					dirty[c] = true


func refresh_indices(changed: PackedInt32Array) -> void:
	for idx in changed:
		var c := grid.coords(idx)
		mark_dirty_cell(c.x, c.y, c.z)


# Smooth organic terrain: a surface net over the voxel grid, drawn ON the collision surface.
# The player collides with a smooth "solidness" field (trilinear over cell centres, iso 0.5); the
# mesh follows that same iso-surface. Each dual cube (between 8 cell centres) that straddles
# solid/air gets one vertex, projected onto the iso inside its cube; every solid/air face becomes a
# quad joining the 4 cubes around it. A coarse quad alone cuts corners: in a 1-cell tunnel its
# edges run up to 0.35 m in front of the real surface (you could walk "behind" the drawn dead end
# and see the sky), so faces are split where needed: the face centre lies exactly on the iso, and
# a quad edge whose middle strays from it gets a midpoint projected back on it. Underground the
# surface is then pushed a little INTO the ground by noise (organic bumps that never stand in front
# of what you collide with), with normals that follow the bumps.
const PAD := 3
const SB := CH + 2 * PAD
const ISO_TOL := 0.025         # how far (in solidness) a quad edge may stray before it is split
const BUMP_WALL := 0.13        # noise depth on walls and ceilings (m)
const BUMP_FLOOR := 0.035      # ...and on floors, so feet stay on the drawn ground
const CUBE_EDGES: Array[Vector2i] = [Vector2i(0, 1), Vector2i(2, 3), Vector2i(4, 5), Vector2i(6, 7),
	Vector2i(0, 2), Vector2i(1, 3), Vector2i(4, 6), Vector2i(5, 7),
	Vector2i(0, 4), Vector2i(1, 5), Vector2i(2, 6), Vector2i(3, 7)]
var _sb := PackedByteArray()        # 1 = solid, per buffer cell
var _tb := PackedByteArray()        # tile type of every buffer cell
var _cid := PackedInt32Array()      # dual cube -> first point index (-1 unknown, -2 no vertex); one per solid group
var _cmask := PackedInt32Array()    # dual cube -> its corner pattern, once it has points
var _mid: Dictionary = {}           # quad edge (corner pair) -> midpoint index (-2 = not split)
# surface points of the chunk being built: grid-space position on the iso, world position, normal, occlusion, layer
var _pg := PackedVector3Array()
var _pw := PackedVector3Array()
var _pn := PackedVector3Array()
var _pa := PackedFloat32Array()
var _pl := PackedInt32Array()
# output triangles (one vertex per corner, so each triangle carries its own two materials)
var _ov := PackedVector3Array()
var _on := PackedVector3Array()
var _oc := PackedColorArray()
var _ou := PackedVector2Array()
var _ou2 := PackedVector2Array()
var _noise: FastNoiseLite
var _cube_local: Array[Vector3] = []          # [mask * 4 + group] -> start point inside the cube
var _cube_patch := PackedInt32Array()          # [mask * 12 + edge] -> group owning that edge (-1 none)
var _cube_groups := PackedByteArray()          # [mask] -> number of solid groups
var _edge_lut := PackedInt32Array()            # [corner a * 8 + corner b] -> cube edge index
var _ox_cache := Vector3.ZERO


func _mesher_init() -> void:
	# Every corner pattern of a dual cube: its solid corners split into groups joined by cube edges.
	# Each group gets its own vertex (two blobs touching only at a corner must not be webbed
	# together across the air), starting at the average of that group's sign-change edge midpoints.
	_cube_patch.resize(256 * 12)
	_cube_groups.resize(256)
	_cube_local.clear()
	for m in 256:
		var comp: Array[int] = [-1, -1, -1, -1, -1, -1, -1, -1]
		var groups := 0
		for c in 8:
			if (m >> c) & 1 == 0 or comp[c] >= 0:
				continue
			# flood the solid corners reachable along cube edges
			var stack: Array[int] = [c]
			comp[c] = groups
			while not stack.is_empty():
				var at: int = stack.pop_back()
				for b in 3:
					var nb := at ^ (1 << b)
					if (m >> nb) & 1 == 1 and comp[nb] < 0:
						comp[nb] = groups
						stack.append(nb)
			groups += 1
		var acc: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		var cnt: Array[int] = [0, 0, 0, 0]
		for ei in 12:
			var e: Vector2i = CUBE_EDGES[ei]
			var sa := (m >> e.x) & 1
			if sa == (m >> e.y) & 1:
				_cube_patch[m * 12 + ei] = -1
				continue
			var k := comp[e.x] if sa == 1 else comp[e.y]
			_cube_patch[m * 12 + ei] = k
			var a := Vector3(e.x & 1, (e.x >> 1) & 1, (e.x >> 2) & 1)
			var b := Vector3(e.y & 1, (e.y >> 1) & 1, (e.y >> 2) & 1)
			acc[k] += (a + b) * 0.5
			cnt[k] += 1
		for k in 4:
			_cube_local.append(acc[k] / float(cnt[k]) if cnt[k] > 0 else Vector3(0.5, 0.5, 0.5))
		_cube_groups[m] = groups
	var n := SB * SB * SB
	_sb.resize(n)
	_tb.resize(n)
	_cid.resize(n)
	_cmask.resize(n)
	_edge_lut.resize(64)
	for ei in 12:
		var e: Vector2i = CUBE_EDGES[ei]
		_edge_lut[e.x * 8 + e.y] = ei
		_edge_lut[e.y * 8 + e.x] = ei
	_noise = FastNoiseLite.new()
	_noise.seed = 7
	_noise.frequency = 0.55
	_noise.fractal_octaves = 2


func _build_chunk(key: Vector3i) -> void:
	if _sb.is_empty():
		_mesher_init()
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
	var mesh: ArrayMesh = null
	if solid_count > 0 and solid_count < SB * SB * SB:
		_cid.fill(-1)
		_mid.clear()
		_pg.clear()
		_pw.clear()
		_pn.clear()
		_pa.clear()
		_pl.clear()
		_ov = PackedVector3Array()
		_on = PackedVector3Array()
		_oc = PackedColorArray()
		_ou = PackedVector2Array()
		_ou2 = PackedVector2Array()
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
						if sc == _sb[li + step]:
							continue
						if not inside and not grid.in_plot(x + int(axis == 0), r + int(axis == 1), z + int(axis == 2)):
							continue
						_net_face(Vector3i(lx, ly, lz), axis, sc == 1)
		if not _ov.is_empty():
			var arr := []
			arr.resize(Mesh.ARRAY_MAX)
			arr[Mesh.ARRAY_VERTEX] = _ov
			arr[Mesh.ARRAY_NORMAL] = _on
			arr[Mesh.ARRAY_COLOR] = _oc
			arr[Mesh.ARRAY_TEX_UV] = _ou
			arr[Mesh.ARRAY_TEX_UV2] = _ou2
			mesh = ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_set_mesh(chunks, key, mesh, terrain_mat, true)
	# water stays as flat sheets
	var wst := SurfaceTool.new()
	wst.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wfaces := 0
	for r in range(key.y * CH, mini(key.y * CH + CH, depth)):
		for z in range(key.z * CH, mini(key.z * CH + CH, p)):
			for x in range(key.x * CH, mini(key.x * CH + CH, p)):
				if grid.water[(r * p + z) * p + x] != 0:
					wfaces += _water_cell(wst, x, r, z)
	_set_mesh(water_chunks, key, wst.commit() if wfaces > 0 else null, water_mat, false)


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
	return _surface_layer(best, nw)


func _surface_layer(t: int, nw: Vector3) -> int:
	if t == T.GRASS:
		if nw.y > 0.45:
			t = T.PACKED
		elif nw.y < -0.3:
			t = T.MUD
	return Art.terrain_layer(t, 0)


## One solid/air face: a quad over the 4 dual cubes around it, split where it would cut a corner.
func _net_face(lc: Vector3i, axis: int, c_solid: bool) -> void:
	# order around the face: (a,b) = (-1,-1), (-1,0), (0,0), (0,-1)
	var q := PackedInt32Array()
	for ab: Vector2i in [Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, 0), Vector2i(0, -1)]:
		var k := lc
		if axis == 0:
			k += Vector3i(0, ab.x, ab.y)
		elif axis == 1:
			k += Vector3i(ab.x, 0, ab.y)
		else:
			k += Vector3i(ab.x, ab.y, 0)
		# the face is the cube edge joining cells lc and lc + axis; its corners inside cube k:
		var ca := (lc.x - k.x) + 2 * (lc.y - k.y) + 4 * (lc.z - k.z)
		var cb := ca + (1 if axis == 0 else (2 if axis == 1 else 4))
		var pi := _corner((k.y * SB + k.z) * SB + k.x, _edge_lut[ca * 8 + cb])
		if pi < 0:
			return
		q.append(pi)
	# outward direction (toward air) in world space; grid r grows downward
	var out := Vector3(float(axis == 0), -float(axis == 1), float(axis == 2))
	if not c_solid:
		out = -out
	var m := PackedInt32Array()
	var split := false
	for i in 4:
		var mi := _edge_mid(q[i], q[(i + 1) % 4])
		m.append(mi)
		split = split or mi >= 0
	if not split:
		# a quad that hugs the surface: two triangles along a diagonal that stays on it
		var d02 := _chord_ok(q[0], q[2])
		if d02 or _chord_ok(q[1], q[3]):
			if d02:
				_tri(q[0], q[1], q[2], out)
				_tri(q[0], q[2], q[3], out)
			else:
				_tri(q[0], q[1], q[3], out)
				_tri(q[1], q[2], q[3], out)
			return
	# fan around the face centre, which always lies exactly on the iso (half solid, half air)
	var gc := Vector3(lc) + Vector3(0.5, 0.5, 0.5)
	gc[axis] += 0.5
	var ao := (_pa[q[0]] + _pa[q[1]] + _pa[q[2]] + _pa[q[3]]) * 0.25
	var solid_li := (lc.y * SB + lc.z) * SB + lc.x
	if not c_solid:
		solid_li += 1 if axis == 0 else (SB * SB if axis == 1 else SB)
	var c := _add_point(gc, ao, -1)
	_pl[c] = _surface_layer(_tb[solid_li], _pn[c])
	for i in 4:
		var a := q[i]
		var b := q[(i + 1) % 4]
		if m[i] >= 0:
			_tri(c, a, m[i], out)
			_tri(c, m[i], b, out)
		else:
			_tri(c, a, b, out)


## Point of the dual cube at local index li (cells li .. li+1 on each axis) for the group of solid
## corners that owns cube edge ei, or -2 if the cube has no surface.
func _corner(li: int, ei: int) -> int:
	var known := _cid[li]
	if known == -2:
		return -2
	if known >= 0:
		var g0 := _cube_patch[_cmask[li] * 12 + ei]
		return known + g0 if g0 >= 0 else -2
	var lx := li % SB
	var lz := (li / SB) % SB
	var ly := li / (SB * SB)
	if lx > SB - 2 or lz > SB - 2 or ly > SB - 2:
		_cid[li] = -2
		return -2
	var mask := 0
	for i in 8:
		if _sb[li + (i & 1) + ((i >> 2) & 1) * SB + ((i >> 1) & 1) * SB * SB] == 1:
			mask |= 1 << i
	if mask == 0 or mask == 255:
		_cid[li] = -2
		return -2
	var grp := _cube_patch[mask * 12 + ei]
	# soft occlusion from the solid fraction around the cube (stride-3 corners of a 4x4x4 block)
	var f := 0
	for dy: int in [-1, 2]:
		for dz: int in [-1, 2]:
			for dx: int in [-1, 2]:
				var lj: int = li + (dy * SB + dz) * SB + dx
				if lj >= 0 and lj < _sb.size():
					f += _sb[lj]
	var ao := clampf(1.3 - 0.8 * float(f) / 8.0, 0.5, 1.0)
	var lo := Vector3(lx, ly, lz) + Vector3(0.5, 0.5, 0.5)
	var first := _pg.size()
	for k in _cube_groups[mask]:
		var pi := _add_point(_iso_in_cube(lo, li, mask, k), ao, -1)
		_pl[pi] = _vertex_layer(li, _pn[pi])
	_cid[li] = first
	_cmask[li] = mask
	return first + grp if grp >= 0 else -2


## A point on the iso inside one dual cube, near the sign changes of one group of solid corners.
func _iso_in_cube(lo: Vector3, li: int, mask: int, grp: int) -> Vector3:
	# start at the mass point of the group's sign changes, then Newton steps onto the iso
	var g: Vector3 = lo + _cube_local[mask * 4 + grp]
	for it in 5:
		var dg := _dens_grad(g)
		var e := dg.w - 0.5
		if absf(e) < 0.002:
			break
		var gr := Vector3(dg.x, dg.y, dg.z)
		var l2 := gr.length_squared()
		if l2 < 0.0025:
			break
		var stp := gr * (-e / l2)
		if stp.length() > 0.35:
			stp = stp.normalized() * 0.35
		g = (g + stp).clamp(lo, lo + Vector3.ONE)
	var miss := _dens_local(g) - 0.5
	if absf(miss) > 0.01:
		# a saddle stalls Newton: bisect toward the nearest cell centre on the other side of the
		# iso (a corner of this group if we are in the open), where solidness is exactly 0 or 1
		var best := Vector3.ZERO
		var bd := 9.0
		for i in 8:
			var solid := (mask >> i) & 1 == 1
			var ok := (solid and _cube_patch_corner(mask, i) == grp) if miss < 0.0 else not solid
			if ok:
				var cpos := lo + Vector3(i & 1, (i >> 1) & 1, (i >> 2) & 1)
				if cpos.distance_squared_to(g) < bd:
					bd = cpos.distance_squared_to(g)
					best = cpos
		if bd < 9.0:
			var near := g
			var far := best
			for it in 8:
				var mid := (near + far) * 0.5
				if (_dens_local(mid) - 0.5) * miss > 0.0:
					near = mid
				else:
					far = mid
			g = (near + far) * 0.5
	return g


## Group of a solid corner of a cube pattern (via any of its sign-change edges; -1 if it has none).
func _cube_patch_corner(mask: int, c: int) -> int:
	for ei in 12:
		var e: Vector2i = CUBE_EDGES[ei]
		if e.x == c or e.y == c:
			var k := _cube_patch[mask * 12 + ei]
			if k >= 0:
				return k
	return -1


## Midpoint of a quad edge, pulled back onto the iso if the drawn edge would stand in front of it
## (or cut deep behind it); -2 if not needed. Shared by the two faces on either side, and decided
## the same way by the neighbouring chunk, so the surface never cracks.
func _edge_mid(a: int, b: int) -> int:
	var k := mini(a, b) * 65536 + maxi(a, b)
	if _mid.has(k):
		return _mid[k]
	var res := -2
	if not _chord_ok(a, b):
		var start := (_pg[a] + _pg[b]) * 0.5
		var t := (_pg[b] - _pg[a]).normalized()
		var g := start
		for it in 6:
			var dg := _dens_grad(g)
			var e := dg.w - 0.5
			if absf(e) < 0.002:
				break
			# slide across the edge only, so the midpoint stays between its two ends
			var gr := Vector3(dg.x, dg.y, dg.z)
			gr -= t * gr.dot(t)
			var l2 := gr.length_squared()
			if l2 < 0.0025:
				break
			var stp := gr * (-e / l2)
			if stp.length() > 0.3:
				stp = stp.normalized() * 0.3
			g += stp
			if g.distance_to(start) > 0.6:
				g = start + (g - start).normalized() * 0.6
		res = _add_point(g, (_pa[a] + _pa[b]) * 0.5, _pl[a])
	_mid[k] = res
	return res


## True if the straight segment between two points is a faithful piece of surface: its middle,
## as drawn (bumps included), is not in front of the iso, and before the bumps not deep behind it.
func _chord_ok(a: int, b: int) -> bool:
	var w := (_pw[a] + _pw[b]) * 0.5
	if _dens_local(Vector3(w.x - _ox_cache.x, -w.y - _ox_cache.y, w.z - _ox_cache.z)) < 0.5 - ISO_TOL:
		return false
	return _dens_local((_pg[a] + _pg[b]) * 0.5) < 0.5 + 2.0 * ISO_TOL


## Adds a surface point from its grid-space position on the iso: world position, normal and the
## underground bumps (always into the ground), with the normal tilted to follow them.
func _add_point(g: Vector3, ao: float, layer: int) -> int:
	# outward normal: the field's gradient over a wide stencil, so shading stays smooth across cubes
	# (tetrahedral stencil: 4 samples)
	var e := 0.3
	var f1 := _dens_local(g + Vector3(e, e, e))
	var f2 := _dens_local(g + Vector3(e, -e, -e))
	var f3 := _dens_local(g + Vector3(-e, e, -e))
	var f4 := _dens_local(g + Vector3(-e, -e, e))
	var nw := Vector3(f3 + f4 - f1 - f2, f1 - f2 + f3 - f4, f2 + f3 - f1 - f4)
	nw = nw.normalized() if nw.length_squared() > 1e-8 else Vector3.UP
	var wp := Vector3(g.x + _ox_cache.x, -(g.y + _ox_cache.y), g.z + _ox_cache.z)
	# organic bumps underground (the lawn stays flat to meet the garden), shallow on floors
	var k := clampf((-wp.y - 0.6) / 1.4, 0.0, 1.0)
	if k > 0.0:
		var amp := lerpf(BUMP_WALL, BUMP_FLOOR, smoothstep(0.35, 0.85, nw.y)) * k
		var d0 := _bump(wp) * amp
		var t1 := nw.cross(Vector3.UP if absf(nw.y) < 0.9 else Vector3.RIGHT).normalized()
		var t2 := nw.cross(t1)
		var h := 0.2
		var d1 := _bump(wp + t1 * h) * amp
		var d2 := _bump(wp + t2 * h) * amp
		wp -= nw * d0
		nw = (nw + t1 * ((d1 - d0) / h) + t2 * ((d2 - d0) / h)).normalized()
	_pg.append(g)
	_pw.append(wp)
	_pn.append(nw)
	_pa.append(ao)
	_pl.append(layer)
	return _pg.size() - 1


func _bump(wp: Vector3) -> float:
	return _noise.get_noise_3dv(wp) * 0.5 + 0.5


## Emits one triangle wound clockwise as seen from the air (Godot's front face).
func _tri(a: int, b: int, c: int, out: Vector3) -> void:
	var pa := _pw[a]
	var cr := (_pw[b] - pa).cross(_pw[c] - pa)
	if cr.length_squared() < 1e-10:
		return
	if cr.dot(out) > 0.0:
		var s := b
		b = c
		c = s
	# two materials per triangle: the majority (A) and one other (B), blended per vertex
	var l0 := _pl[a]
	var l1 := _pl[b]
	var l2 := _pl[c]
	var la := l0 if (l0 == l1 or l0 == l2) else (l1 if l1 == l2 else l0)
	var lb := la
	if l0 != la:
		lb = l0
	elif l1 != la:
		lb = l1
	elif l2 != la:
		lb = l2
	var mats := Vector2(la, lb)
	for i: int in [a, b, c]:
		var ao := _pa[i]
		_ov.append(_pw[i])
		_on.append(_pn[i])
		_oc.append(Color(ao, ao, ao))
		_ou.append(Vector2(1.0 if (_pl[i] == lb and lb != la) else 0.0, 0.0))
		_ou2.append(mats)


## Trilinear solidness of the chunk's local cell buffer at a grid-space point (cell l centred at l + 0.5).
## Hot path of the mesher: plain arithmetic, and the callers keep points inside the padded buffer.
func _dens_local(g: Vector3) -> float:
	var gx := g.x - 0.5
	var gy := g.y - 0.5
	var gz := g.z - 0.5
	var x0 := int(gx)
	var y0 := int(gy)
	var z0 := int(gz)
	var i0 := (y0 * SB + z0) * SB + x0
	var c000 := _sb[i0]
	var c100 := _sb[i0 + 1]
	var c010 := _sb[i0 + SB * SB]
	var c110 := _sb[i0 + SB * SB + 1]
	var c001 := _sb[i0 + SB]
	var c101 := _sb[i0 + SB + 1]
	var c011 := _sb[i0 + SB * SB + SB]
	var c111 := _sb[i0 + SB * SB + SB + 1]
	var sum := c000 + c100 + c010 + c110 + c001 + c101 + c011 + c111
	if sum == 0:
		return 0.0
	if sum == 8:
		return 1.0
	var fx := gx - x0
	var fy := gy - y0
	var fz := gz - z0
	var a0 := c000 + (c100 - c000) * fx
	var a1 := c010 + (c110 - c010) * fx
	var b0 := c001 + (c101 - c001) * fx
	var b1 := c011 + (c111 - c011) * fx
	var a := a0 + (a1 - a0) * fy
	return a + (b0 + (b1 - b0) * fy - a) * fz


## The same field and its exact gradient (grid space) in one pass: xyz = gradient, w = solidness.
func _dens_grad(g: Vector3) -> Vector4:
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
	var c000 := float(_sb[i0])
	var c100 := float(_sb[i0 + 1])
	var c010 := float(_sb[i0 + SB * SB])
	var c110 := float(_sb[i0 + SB * SB + 1])
	var c001 := float(_sb[i0 + SB])
	var c101 := float(_sb[i0 + SB + 1])
	var c011 := float(_sb[i0 + SB * SB + SB])
	var c111 := float(_sb[i0 + SB * SB + SB + 1])
	var x00 := lerpf(c000, c100, fx)
	var x10 := lerpf(c010, c110, fx)
	var x01 := lerpf(c001, c101, fx)
	var x11 := lerpf(c011, c111, fx)
	var y0v := lerpf(x00, x10, fy)
	var y1v := lerpf(x01, x11, fy)
	var dx := lerpf(lerpf(c100 - c000, c110 - c010, fy), lerpf(c101 - c001, c111 - c011, fy), fz)
	var dy := lerpf(x10 - x00, x11 - x01, fz)
	var dz := y1v - y0v
	return Vector4(dx, dy, dz, lerpf(y0v, y1v, fz))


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


func _set_mesh(store: Dictionary, key: Vector3i, mesh: Mesh, m: Material, shadows: bool) -> void:
	var mi: MeshInstance3D = store.get(key)
	if mesh == null:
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

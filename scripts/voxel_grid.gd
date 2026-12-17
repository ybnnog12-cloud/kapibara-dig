class_name VoxelGrid
extends RefCounted
## Pure 3D world data: a PLOT x PLOT dig plot, DEPTH layers deep. No nodes, testable headless.
## Cell (x, r, z): r = depth row (0 = top layer). It fills world space y in [-r-1, -r).

const T := preload("res://autoload/content.gd").T

var world_seed := 0
var p := 16          # plot width (x and z)
var depth := 400
var cells := PackedByteArray()
var base := PackedByteArray()
var water := PackedByteArray()
var damage: Dictionary = {}      # idx -> float
var unstable: Dictionary = {}    # idx -> seconds left
var _mark := PackedInt32Array()
var _tick := 0
var _rng := RandomNumberGenerator.new()
var chambers: Array[Vector3i] = []   # chest cell (x, r, z) of every hidden burrow, index = chamber id


func _init(p_seed: int) -> void:
	world_seed = p_seed
	p = Content.PLOT
	depth = Content.DEPTH
	_rng.seed = p_seed
	generate()


func generate() -> void:
	var n := p * p * depth
	cells.resize(n)
	water.resize(n)
	water.fill(0)
	_mark.resize(n)
	_mark.fill(-1)
	for r in depth:
		for z in p:
			for x in p:
				cells[(r * p + z) * p + x] = _gen_tile(x, r, z)
	_place_pockets()
	_place_chambers()
	base = cells.duplicate()


func _gen_tile(x: int, r: int, z: int) -> int:
	if r == 0:
		return T.GRASS
	if r >= Content.CRUST_DEPTH + 2:
		return T.DEEP
	if r >= Content.CRUST_DEPTH:
		return T.CRUST
	var layer: Dictionary = Content.LAYERS[Content.layer_for_depth(r)]
	var weights: Dictionary = layer["tiles"]
	var total := 0
	for k: int in weights:
		total += int(weights[k])
	var roll := _rand(x, r, z, 3) * total
	for k: int in weights:
		roll -= int(weights[k])
		if roll < 0.0:
			return k
	return int(weights.keys()[0])


func _place_pockets() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = world_seed * 31 + 17
	for li in Content.LAYERS.size():
		var l: Dictionary = Content.LAYERS[li]
		var rows := int(l["to"]) - int(l["from"])
		var count := int(round(float(l["pockets"]) * rows / 100.0 * 3.0))
		for i in count:
			var x := rng.randi_range(1, p - 2)
			var z := rng.randi_range(1, p - 2)
			var r := rng.randi_range(int(l["from"]) + 2, int(l["to"]) - 2)
			var size := rng.randi_range(8, 24)
			for s in size:
				var idx := (r * p + z) * p + x
				var t := cells[idx]
				if t != T.CRUST and t != T.DEEP and t != T.GRASS:
					cells[idx] = T.POCKET
				match rng.randi_range(0, 5):
					0: x = clampi(x + 1, 0, p - 1)
					1: x = clampi(x - 1, 0, p - 1)
					2: z = clampi(z + 1, 0, p - 1)
					3: z = clampi(z - 1, 0, p - 1)
					4: r = clampi(r + 1, int(l["from"]) + 1, int(l["to"]) - 1)
					_: r = clampi(r - 1, int(l["from"]) + 1, int(l["to"]) - 1)


# ---------- hashing ----------

## Hidden burrows: a 4x3x4 room per chamber with a chest on the floor, deterministic per seed.
func _place_chambers() -> void:
	chambers.clear()
	for li in Content.LAYERS.size():
		var l: Dictionary = Content.LAYERS[li]
		var top := maxi(int(l["from"]) + 4, 3)
		var bottom := mini(int(l["to"]) - 5, Content.CRUST_DEPTH - 6)
		for k in Content.CHAMBERS_PER_LAYER:
			var span := maxi(bottom - top, 1)
			var rr := top + (_hash(li, k, 1, 31) % span)
			var x0 := 1 + _hash(li, k, 2, 37) % (p - 6)
			var z0 := 1 + _hash(li, k, 3, 41) % (p - 6)
			for r in range(rr, rr + 3):
				for z in range(z0, z0 + 4):
					for x in range(x0, x0 + 4):
						cells[(r * p + z) * p + x] = T.AIR
			# a floor that will not fall away and a ceiling that will not cave in
			var stable: int = T.CLAY if li < 3 else T.LIMESTONE
			for t: int in (l["tiles"] as Dictionary):
				if t != T.GRAVEL:
					stable = t
					break
			for z in range(z0 - 1, z0 + 5):
				for x in range(x0 - 1, x0 + 5):
					if x < 0 or x >= p or z < 0 or z >= p:
						continue
					for rrow: int in [rr - 1, rr + 3]:
						var fi := (rrow * p + z) * p + x
						if cells[fi] == T.GRAVEL or cells[fi] == T.POCKET:
							cells[fi] = stable
			chambers.append(Vector3i(x0 + 1, rr + 2, z0 + 1))


func _hash(x: int, r: int, z: int, salt: int) -> int:
	var n: int = x * 374761393 + r * 668265263 + z * 2246822519 + world_seed * 982451653 + salt * 144665
	n = (n ^ (n >> 13)) * 1274126177
	n = n ^ (n >> 16)
	return n & 0x7fffffff


func _rand(x: int, r: int, z: int, salt: int) -> float:
	return float(_hash(x, r, z, salt) % 1000003) / 1000003.0


# ---------- queries ----------

func in_plot(x: int, r: int, z: int) -> bool:
	return x >= 0 and x < p and z >= 0 and z < p and r >= 0 and r < depth


func idx_of(x: int, r: int, z: int) -> int:
	return (r * p + z) * p + x


func coords(idx: int) -> Vector3i:
	var x := idx % p
	var z := (idx / p) % p
	var r := idx / (p * p)
	return Vector3i(x, r, z)


func get_tile(x: int, r: int, z: int) -> int:
	if r < 0:
		return T.AIR
	if not in_plot(x, r, z):
		return T.BORDER
	return cells[(r * p + z) * p + x]


func is_solid(x: int, r: int, z: int) -> bool:
	if r < 0:
		return false
	if not in_plot(x, r, z):
		return true
	return cells[(r * p + z) * p + x] != T.AIR


func is_water(x: int, r: int, z: int) -> bool:
	if not in_plot(x, r, z):
		return false
	return water[(r * p + z) * p + x] != 0


func is_empty(idx: int) -> bool:
	return cells[idx] == T.AIR and water[idx] == 0


## World position -> cell (x, r, z).
static func cell_at(pos: Vector3) -> Vector3i:
	return Vector3i(int(floor(pos.x)), int(floor(-pos.y)), int(floor(pos.z)))


## Cell -> world-space centre.
static func cell_center(c: Vector3i) -> Vector3:
	return Vector3(c.x + 0.5, -c.y - 0.5, c.z + 0.5)


func find_at(x: int, r: int, z: int) -> StringName:
	if not in_plot(x, r, z) or r < 1:
		return &""
	var idx := (r * p + z) * p + x
	var t := base[idx]
	if cells[idx] != t:
		return &""
	if t == T.AIR or t == T.PLUG or t == T.DEEP or t == T.CRUST or t == T.POCKET or t == T.GRASS:
		return &""
	if _rand(x, r, z, 7) >= Content.FIND_CHANCE:
		return &""
	var roll := _rand(x, r, z, 11) * 100.0
	var rarity := 0 if roll < 66.0 else (1 if roll < 93.0 else 2)
	return Content.layer_find(Content.layer_for_depth(r), rarity)


# ---------- digging ----------

## Returns {result: air|unbreakable|too_hard|hit|broken, find, flood, crust, tile, progress, changed}
func hit(x: int, r: int, z: int, power: float, tier: int) -> Dictionary:
	var t := get_tile(x, r, z)
	var out := {"result": "air", "find": &"", "flood": false, "crust": false, "tile": t, "progress": 0.0, "changed": PackedInt32Array()}
	if t == T.AIR:
		return out
	var def: Dictionary = Content.TILES[t]
	if not in_plot(x, r, z) or not bool(def["breakable"]):
		out["result"] = "unbreakable"
		return out
	if tier < int(def["tier"]):
		out["result"] = "too_hard"
		return out
	var idx := (r * p + z) * p + x
	var dmg := float(damage.get(idx, 0.0)) + power
	var hard := float(def["hard"])
	if dmg + 0.0001 >= hard:
		var br := break_cell(x, r, z)
		br["result"] = "broken"
		br["tile"] = t
		br["progress"] = 1.0
		return br
	damage[idx] = dmg
	out["result"] = "hit"
	out["progress"] = dmg / hard
	return out


func break_cell(x: int, r: int, z: int) -> Dictionary:
	var idx := (r * p + z) * p + x
	var t := cells[idx]
	var changed := PackedInt32Array([idx])
	var out := {"find": find_at(x, r, z), "flood": false, "crust": t == T.CRUST, "changed": changed}
	cells[idx] = T.AIR
	damage.erase(idx)
	unstable.erase(idx)
	if t == T.POCKET:
		out["flood"] = true
		water[idx] = 1
		_flood_pocket(Vector3i(x, r, z), changed)
	return out


const DIRS6: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]
const DIRS4: Array[Vector3i] = [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]


func _flood_pocket(start: Vector3i, changed: PackedInt32Array) -> void:
	var stack: Array[Vector3i] = [start]
	var guard := 0
	while not stack.is_empty() and guard < 600:
		guard += 1
		var c: Vector3i = stack.pop_back()
		for d in DIRS6:
			var n := c + d
			if in_plot(n.x, n.y, n.z):
				var ni := (n.y * p + n.z) * p + n.x
				if cells[ni] == T.POCKET:
					cells[ni] = T.AIR
					water[ni] = 1
					damage.erase(ni)
					changed.append(ni)
					stack.append(n)


func place_plug(x: int, r: int, z: int) -> bool:
	if not in_plot(x, r, z):
		return false
	var idx := (r * p + z) * p + x
	if cells[idx] != T.AIR:
		return false
	cells[idx] = T.PLUG
	water[idx] = 0
	return true


# ---------- water ----------

## One step of 3D cellular water within rows r0..r1. Returns changed indices.
func step_water(r0: int, r1: int) -> PackedInt32Array:
	_tick += 1
	var changed := PackedInt32Array()
	var lo := maxi(r0, 0)
	var hi := mini(r1, depth - 2)
	var plane := p * p
	for r in range(hi, lo - 1, -1):
		for k in plane:
			var idx := r * plane + k
			if water[idx] == 0 or _mark[idx] == _tick:
				continue
			var below := idx + plane
			if is_empty(below):
				_move_water(idx, below, changed)
				continue
			var x := k % p
			var z := k / p
			var start := _rng.randi_range(0, 3)
			var moved := false
			for j in 4:
				var d := DIRS4[(start + j) % 4]
				if _has_drop(x, r, z, d):
					_move_water(idx, (r * p + z + d.z) * p + x + d.x, changed)
					moved = true
					break
			if moved:
				continue
			if r > 0 and water[idx - plane] != 0:
				for j in 4:
					var d := DIRS4[(start + j) % 4]
					var nx := x + d.x
					var nz := z + d.z
					if nx >= 0 and nx < p and nz >= 0 and nz < p:
						var n := (r * p + nz) * p + nx
						if is_empty(n):
							_move_water(idx, n, changed)
							break
	return changed


func _has_drop(x: int, r: int, z: int, d: Vector3i) -> bool:
	for k in range(1, 7):
		var nx := x + d.x * k
		var nz := z + d.z * k
		if nx < 0 or nx >= p or nz < 0 or nz >= p:
			return false
		var n := (r * p + nz) * p + nx
		if not is_empty(n):
			return false
		if r + 1 < depth and is_empty(n + p * p):
			return true
	return false


func _move_water(from: int, to: int, changed: PackedInt32Array) -> void:
	water[from] = 0
	water[to] = 1
	_mark[to] = _tick
	changed.append(from)
	changed.append(to)


func water_count() -> int:
	var n := 0
	for v in water:
		n += v
	return n


# ---------- falling gravel ----------

## player_cells: cells the capybara occupies. Returns {changed, hit}
func step_falling(dt: float, r0: int, r1: int, player_cells: Array[Vector3i]) -> Dictionary:
	var changed := PackedInt32Array()
	var hit_player := false
	var plane := p * p
	var lo := maxi(r0, 0)
	var hi := mini(r1, depth - 2)
	for r in range(lo, hi + 1):
		for k in plane:
			var idx := r * plane + k
			if cells[idx] == T.GRAVEL and cells[idx + plane] == T.AIR and not unstable.has(idx):
				unstable[idx] = 0.7
	var pset := {}
	for c in player_cells:
		if in_plot(c.x, c.y, c.z):
			pset[(c.y * p + c.z) * p + c.x] = true
	for idx: int in unstable.keys():
		var left: float = float(unstable[idx]) - dt
		if cells[idx] != T.GRAVEL or idx + plane >= cells.size() or cells[idx + plane] != T.AIR:
			unstable.erase(idx)
			continue
		if left > 0.0:
			unstable[idx] = left
			continue
		unstable.erase(idx)
		var below := idx + plane
		if pset.has(below) or pset.has(idx):
			cells[idx] = T.AIR
			damage.erase(idx)
			changed.append(idx)
			hit_player = true
			continue
		cells[below] = T.GRAVEL
		cells[idx] = T.AIR
		if water[below] != 0:
			water[below] = 0
			water[idx] = 1
		damage.erase(idx)
		changed.append(idx)
		changed.append(below)
		unstable[below] = 0.06
	return {"changed": changed, "hit": hit_player}


# ---------- raycast ----------

## Voxel DDA from origin along dir (normalised). Returns {hit: bool, cell: Vector3i, prev: Vector3i, dist}
func raycast(origin: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	# work in (x, -y, z) space so r grows downward like the grid
	var o := Vector3(origin.x, -origin.y, origin.z)
	var d := Vector3(dir.x, -dir.y, dir.z)
	var c := Vector3i(int(floor(o.x)), int(floor(o.y)), int(floor(o.z)))
	var prev := c
	var step := Vector3i(int(sign(d.x)), int(sign(d.y)), int(sign(d.z)))
	var t_max := Vector3.ZERO
	var t_delta := Vector3.ZERO
	for a in 3:
		if d[a] == 0.0:
			t_max[a] = INF
			t_delta[a] = INF
		else:
			var nb: float = floor(o[a]) + (1.0 if d[a] > 0.0 else 0.0)
			t_max[a] = (nb - o[a]) / d[a]
			t_delta[a] = absf(1.0 / d[a])
	var t := 0.0
	while t <= max_dist:
		if c.y >= 0 and is_solid(c.x, c.y, c.z) and (in_plot(c.x, c.y, c.z) or c.y < depth):
			return {"hit": true, "cell": c, "prev": prev, "dist": t}
		prev = c
		if t_max.x < t_max.y and t_max.x < t_max.z:
			c.x += step.x
			t = t_max.x
			t_max.x += t_delta.x
		elif t_max.y < t_max.z:
			c.y += step.y
			t = t_max.y
			t_max.y += t_delta.y
		else:
			c.z += step.z
			t = t_max.z
			t_max.z += t_delta.z
	return {"hit": false, "cell": c, "prev": prev, "dist": t}


# ---------- save support ----------

func get_diff() -> Array:
	var out := []
	for i in cells.size():
		if cells[i] != base[i]:
			out.append(i)
			out.append(cells[i])
	return out


func get_water_list() -> Array:
	var out := []
	for i in water.size():
		if water[i] != 0:
			out.append(i)
	return out


func apply_diff(diff: Array, water_list: Array) -> void:
	var n := cells.size()
	var i := 0
	while i + 1 < diff.size():
		var idx := int(diff[i])
		var t := int(diff[i + 1])
		if idx >= 0 and idx < n and t >= 0 and t < Content.TILE_COUNT:
			cells[idx] = t
		i += 2
	water.fill(0)
	for v: Variant in water_list:
		var idx := int(v)
		if idx >= 0 and idx < n and cells[idx] == T.AIR:
			water[idx] = 1

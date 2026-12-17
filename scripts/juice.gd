extends Node3D
class_name Juice
## Hit feedback in the world: clods of earth that fly, bounce on the voxel ground and settle;
## finds that pop out of the wall as real 3D objects and fly into the paws; sparks when the
## claws meet rock that is too hard; yuzu bursts from chests. All clods share one MultiMesh.

const MAX_CLODS := 96
const GRAV := 14.0

var grid: VoxelGrid
var camera: Camera3D
var _mm: MultiMesh
var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _rot: Array[Basis] = []
var _spin := PackedVector3Array()
var _life := PackedFloat32Array()
var _size := PackedFloat32Array()
var _col: Array[Color] = []
var _next := 0
var _find_cache := {}


func _ready() -> void:
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	_mm.mesh = _rock_mesh()
	_mm.instance_count = MAX_CLODS
	_mm.visible_instance_count = MAX_CLODS
	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	_pos.resize(MAX_CLODS)
	_vel.resize(MAX_CLODS)
	_spin.resize(MAX_CLODS)
	_life.resize(MAX_CLODS)
	_size.resize(MAX_CLODS)
	for i in MAX_CLODS:
		_rot.append(Basis())
		_col.append(Color.WHITE)
		_life[i] = 0.0
		_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -9999, 0)))


## A lumpy little rock: a low sphere with displaced vertices and flat-ish shading.
func _rock_mesh() -> ArrayMesh:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 0.8
	sm.radial_segments = 8
	sm.rings = 5
	var arr := sm.get_mesh_arrays()
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var noise := FastNoiseLite.new()
	noise.frequency = 2.2
	for i in v.size():
		var p := v[i]
		v[i] = p * (1.0 + noise.get_noise_3dv(p * 3.0) * 0.45)
	arr[Mesh.ARRAY_VERTEX] = v
	var st := SurfaceTool.new()
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(am, 0)
	st.generate_normals()
	var out := st.commit()
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	out.surface_set_material(0, m)
	return out


## Earth flies out of the hit point towards the digger and bounces on the ground.
func clods(at: Vector3, toward: Vector3, col: Color, n: int, power: float = 1.0) -> void:
	for k in n:
		var i := _next
		_next = (_next + 1) % MAX_CLODS
		var dir := (toward + Vector3(randf_range(-0.9, 0.9), randf_range(0.2, 1.3), randf_range(-0.9, 0.9))).normalized()
		_pos[i] = at + toward * 0.45 + Vector3(randf_range(-0.15, 0.15), randf_range(-0.15, 0.15), randf_range(-0.15, 0.15))
		_vel[i] = dir * randf_range(1.6, 4.2) * power
		_spin[i] = Vector3(randf_range(-14, 14), randf_range(-14, 14), randf_range(-14, 14))
		_rot[i] = Basis.from_euler(Vector3(randf() * TAU, randf() * TAU, randf() * TAU))
		_life[i] = randf_range(1.8, 3.0)
		_size[i] = randf_range(0.035, 0.11) * (0.7 + 0.3 * power)
		_col[i] = col.lightened(randf_range(-0.05, 0.12)).darkened(randf_range(0.0, 0.3))


func _process(delta: float) -> void:
	if grid == null:
		return
	delta = minf(delta, 1.0 / 20.0)
	for i in MAX_CLODS:
		if _life[i] <= 0.0:
			continue
		_life[i] -= delta
		var p := _pos[i]
		var v := _vel[i]
		v.y -= GRAV * delta
		var np := p + v * delta
		var c := VoxelGrid.cell_at(np)
		if grid.is_solid(c.x, c.y, c.z):
			# bounce off whichever axis we crossed into the solid cell
			var cx := VoxelGrid.cell_at(Vector3(np.x, p.y, p.z))
			var cy := VoxelGrid.cell_at(Vector3(p.x, np.y, p.z))
			if grid.is_solid(cy.x, cy.y, cy.z):
				v.y = -v.y * 0.32
				v.x *= 0.6
				v.z *= 0.6
				np.y = p.y
				_spin[i] *= 0.6
			elif grid.is_solid(cx.x, cx.y, cx.z):
				v.x = -v.x * 0.35
				np.x = p.x
			else:
				v.z = -v.z * 0.35
				np.z = p.z
			if v.length() < 0.25:
				v = Vector3.ZERO
				_spin[i] = Vector3.ZERO
		_pos[i] = np
		_vel[i] = v
		_rot[i] = _rot[i].rotated(Vector3(1, 0, 0), _spin[i].x * delta).rotated(Vector3(0, 1, 0), _spin[i].y * delta)
		var s := _size[i] * clampf(_life[i] / 0.5, 0.0, 1.0)
		_mm.set_instance_transform(i, Transform3D(_rot[i].orthonormalized().scaled(Vector3.ONE * s), np))
		_mm.set_instance_color(i, _col[i])
		if _life[i] <= 0.0:
			_mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3(0, -9999, 0)))


func _find_scene(id: StringName) -> PackedScene:
	if _find_cache.has(id):
		return _find_cache[id]
	var path := "res://assets/finds/%s.glb" % id
	var ps: PackedScene = load(path) if ResourceLoader.exists(path) else null
	_find_cache[id] = ps
	return ps


## A find jumps out of the broken cell, spins in the air, then flies into the paws.
func pop_find(at: Vector3, id: StringName, rare: bool) -> void:
	var ps := _find_scene(id)
	if ps == null:
		return
	var holder := Node3D.new()
	var model := ps.instantiate() as Node3D
	holder.add_child(model)
	model.position = Vector3(0, -0.08, 0)
	add_child(holder)
	holder.position = at
	holder.scale = Vector3.ONE * 0.2
	if rare:
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.85, 0.5)
		glow.light_energy = 1.6
		glow.omni_range = 2.5
		holder.add_child(glow)
	var up := at + Vector3(0, 0.55 if rare else 0.4, 0) + (camera.global_position - at).normalized() * 0.3
	var tw := create_tween()
	tw.tween_property(holder, "scale", Vector3.ONE * (1.25 if rare else 0.9), 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(holder, "position", up, 0.3).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(holder, "rotation", Vector3(0.4, TAU * (1.5 if rare else 1.0), 0.2), 0.75 if rare else 0.5)
	tw.tween_interval(0.35 if rare else 0.12)
	tw.tween_method(func(k: float) -> void:
		var target := camera.global_position - camera.global_basis.z * 0.45 + camera.global_basis.y * -0.22
		holder.position = up.lerp(target, k * k)
		holder.scale = Vector3.ONE * lerpf(1.25 if rare else 0.9, 0.25, k), 0.0, 1.0, 0.28)
	tw.tween_callback(holder.queue_free)


## Bright sparks where claws meet rock they cannot break.
func sparks(at: Vector3, toward: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 14
	p.lifetime = 0.35
	p.explosiveness = 1.0
	p.direction = toward
	p.spread = 55.0
	p.initial_velocity_min = 2.5
	p.initial_velocity_max = 5.5
	p.gravity = Vector3(0, -9, 0)
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.0
	var q := QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(1.0, 0.85, 0.5)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.7, 0.3)
	m.emission_energy_multiplier = 3.0
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	q.material = m
	p.mesh = q
	p.position = at + toward * 0.5
	add_child(p)
	p.emitting = true
	get_tree().create_timer(0.8, false).timeout.connect(p.queue_free)


## Yuzu fruit burst (chests, big sales): real 3D fruit that hop and vanish.
func yuzu_burst(at: Vector3, n: int) -> void:
	var ps := _find_scene(&"yuzu")
	if ps == null:
		return
	for k in n:
		var y := ps.instantiate() as Node3D
		add_child(y)
		y.position = at
		y.scale = Vector3.ONE * 0.5
		var to := at + Vector3(randf_range(-0.6, 0.6), randf_range(0.5, 1.1), randf_range(-0.6, 0.6))
		var tw := create_tween()
		tw.tween_property(y, "position", to, 0.35 + randf() * 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(y, "rotation", Vector3(randf() * 3.0, randf() * 6.0, 0), 0.5)
		tw.tween_method(func(k2: float) -> void:
			var target := camera.global_position - camera.global_basis.z * 0.4 + camera.global_basis.y * -0.25
			y.position = to.lerp(target, k2 * k2)
			y.scale = Vector3.ONE * lerpf(0.5, 0.15, k2), 0.0, 1.0, 0.3 + randf() * 0.15)
		tw.tween_callback(y.queue_free)

extends Node3D
## The riverbank garden around the dig plot: lawn, river, the Heron's stall, the friends' perch,
## the bath that grows with depth, trees, reeds and a fence. All models come from Blender (assets/models).

const STALL := Vector3(-5.0, 0.0, 5.0)
const PERCH := Vector3(-5.0, 0.0, 11.5)
const BATH := Vector3(22.0, 0.0, 8.0)
const SIGN := Vector3(10.8, 0.0, -1.2)
const MODELS := "res://assets/models/%s.glb"

var cover_plot := false          # title screen: lawn over the plot too
var force_stage := -1            # showcase scenes pick the bath stage
var _bath: Node3D
var _perch_spots: Array[Vector3] = [Vector3(-0.45, 1.8, 0), Vector3(0.35, 1.8, 0), Vector3(-0.3, 1.2, 0), Vector3(0.3, 1.2, 0)]
var _perch_riders: Node3D
var _spa_guests: Node3D
var _steam: CPUParticles3D
var obstacles: Array = []        # [Vector2 centre, radius]
var shown_stage := -1
var shown_met := -1
var shown_decor := -1
var _decor: Node3D
var _clouds: Array[Node3D] = []
var grass: MultiMeshInstance3D
# where each spa decoration goes around the bath (offsets from BATH)
const DECOR_SPOTS := {
	&"lanterns": [Vector3(-2.8, 0, -2.4), Vector3(2.8, 0, -2.4), Vector3(-2.8, 0, 2.4), Vector3(2.8, 0, 2.4)],
	&"stones": [Vector3(-7.6, 0, 0.2)],
	&"flowers": [Vector3(0, 0, -3.6), Vector3(0, 0, 3.6)],
	&"parasol": [Vector3(3.4, 0, 0.0)],
	&"bench": [Vector3(-3.6, 0, 0.0)],
	&"chimes": [Vector3(2.2, 0, 3.4)],
}
const DECOR_MODELS := {&"lanterns": "lantern", &"stones": "stepping_stones", &"flowers": "flower_bed",
	&"parasol": "parasol", &"bench": "bench", &"chimes": "chimes"}


static func model(name: String) -> Node3D:
	var ps: PackedScene = load(MODELS % name)
	var n: Node3D = ps.instantiate()
	var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
	if ap:
		for a in ap.get_animation_list():
			if a != "dig":
				ap.get_animation(a).loop_mode = Animation.LOOP_LINEAR
		if ap.has_animation("idle"):
			ap.play("idle")
			ap.seek(randf() * ap.current_animation_length)
	return n


func _ready() -> void:
	_build_ground()
	_build_river()
	_place("stall", STALL, -PI / 2.0)
	obstacles.append([Vector2(STALL.x, STALL.z - 0.8), 0.75])
	obstacles.append([Vector2(STALL.x, STALL.z), 0.75])
	obstacles.append([Vector2(STALL.x, STALL.z + 0.8), 0.75])
	var heron := _place("heron", STALL + Vector3(-0.9, 0.0, 0.0), -PI / 2.0)
	heron.scale = Vector3.ONE * 1.2
	_place("perch", PERCH, 0.0)
	obstacles.append([Vector2(PERCH.x, PERCH.z), 0.3])
	_perch_riders = Node3D.new()
	_perch_riders.position = PERCH
	add_child(_perch_riders)
	_bath = _place("bath", BATH, 0.0)
	_spa_guests = Node3D.new()
	_spa_guests.position = BATH
	add_child(_spa_guests)
	_steam = CPUParticles3D.new()
	_steam.position = BATH + Vector3(0, 0.1, 0)
	_steam.amount = 40
	_steam.lifetime = 3.0
	_steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_steam.emission_sphere_radius = 1.6
	_steam.direction = Vector3.UP
	_steam.spread = 15.0
	_steam.gravity = Vector3(0, 0.3, 0)
	_steam.initial_velocity_min = 0.2
	_steam.initial_velocity_max = 0.5
	_steam.scale_amount_min = 0.6
	_steam.scale_amount_max = 1.4
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	sm.radial_segments = 6
	sm.rings = 3
	var smat := StandardMaterial3D.new()
	smat.albedo_color = Color(1, 1, 1, 0.18)
	smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.material = smat
	_steam.mesh = sm
	add_child(_steam)
	_place("sign", SIGN, -0.5)
	obstacles.append([Vector2(SIGN.x, SIGN.z), 0.15])
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for p: Vector3 in [Vector3(-9, 0, -7), Vector3(25, 0, -6), Vector3(26, 0, 22), Vector3(-8, 0, 22), Vector3(12, 0, 24), Vector3(19, 0, 20), Vector3(-1, 0, -8)]:
		var t := _place("tree", p, rng.randf() * TAU)
		t.scale = Vector3.ONE * rng.randf_range(0.9, 1.4)
		obstacles.append([Vector2(p.x, p.z), 0.35])
	for i in 7:
		_place("reeds", Vector3(-9.2 + rng.randf_range(-0.5, 0.5), 0, -6 + i * 4.5 + rng.randf_range(-1, 1)), rng.randf() * TAU)
	for p: Vector3 in [Vector3(20, 0, -4), Vector3(-2, 0, 18), Vector3(26, 0, 14)]:
		_place("rock", p, rng.randf() * TAU)
	_build_fence()
	_build_grass()
	_build_clouds()
	var hills := model("hills")
	hills.position = Vector3(8.0, 0.0, 8.0)
	for mi in hills.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hills)
	_decor = Node3D.new()
	add_child(_decor)
	if force_stage < 0:
		Events.riders_changed.connect(refresh)
	refresh()


func _place(name: String, pos: Vector3, yaw: float) -> Node3D:
	var n := model(name)
	n.position = pos
	n.rotation.y = yaw
	add_child(n)
	return n


func _ground_mat() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	var lawn := Art.lawn_textures()
	m.albedo_texture = lawn[0]
	m.normal_enabled = true
	m.normal_texture = lawn[1]
	m.normal_scale = 0.8
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * 0.5
	m.albedo_color = Color(0.92, 0.95, 0.86)
	m.roughness = 0.9
	return m


func _quad(rect: Rect2, y: float, mat: Material) -> void:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = rect.size
	pm.material = mat
	mi.mesh = pm
	mi.position = Vector3(rect.position.x + rect.size.x / 2.0, y, rect.position.y + rect.size.y / 2.0)
	add_child(mi)


func _build_ground() -> void:
	var gm := _ground_mat()
	var lo := float(Content.GARDEN_MIN) - 140.0
	var hi := float(Content.GARDEN_MAX) + 140.0
	var p := float(Content.PLOT)
	# four strips around the plot hole
	_quad(Rect2(lo, lo, hi - lo, 0.0 - lo), 0.0, gm)
	_quad(Rect2(lo, p, hi - lo, hi - p), 0.0, gm)
	_quad(Rect2(lo, 0.0, 0.0 - lo, p), 0.0, gm)
	_quad(Rect2(p, 0.0, hi - p, p), 0.0, gm)
	if cover_plot:
		_quad(Rect2(0.0, 0.0, p, p), 0.0, gm)
	# a low dirt rim so the plot edge reads as a dug garden bed
	var rim := StandardMaterial3D.new()
	rim.albedo_color = Color("6b4a2e")
	rim.roughness = 1.0
	for r: Rect2 in [Rect2(-0.3, -0.3, p + 0.6, 0.3), Rect2(-0.3, p, p + 0.6, 0.3), Rect2(-0.3, 0, 0.3, p), Rect2(p, 0, 0.3, p)]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(r.size.x, 0.08, r.size.y)
		bm.material = rim
		mi.mesh = bm
		mi.position = Vector3(r.position.x + r.size.x / 2.0, 0.04, r.position.y + r.size.y / 2.0)
		add_child(mi)


func _build_river() -> void:
	var wm := ShaderMaterial.new()
	wm.shader = preload("res://shaders/water.gdshader")
	wm.set_shader_parameter("wave", 0.06)
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(14, 120)
	pm.subdivide_width = 14
	pm.subdivide_depth = 80
	pm.material = wm
	mi.mesh = pm
	mi.position = Vector3(float(Content.GARDEN_MIN) - 7.5, 0.02, 8.0)
	add_child(mi)


func _build_fence() -> void:
	var lo := float(Content.GARDEN_MIN)
	var hi := float(Content.GARDEN_MAX)
	var x := lo + 1.0
	while x < hi:
		for z: float in [lo, hi]:
			_place("fence", Vector3(x, 0, z), 0.0)
		x += 2.0
	var z2 := lo + 1.0
	while z2 < hi:
		_place("fence", Vector3(hi, 0, z2), PI / 2.0)
		z2 += 2.0


## Wind-swayed grass tufts over the lawn, never on the plot, paths or props.
func _build_grass() -> void:
	var tuft := ArrayMesh.new()
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	for k in 3:
		var a := k * PI / 3.0
		var d := Vector3(cos(a), 0, sin(a)) * 0.07
		for tri: Array in [[-d, d, d * 0.2 + Vector3(0, 0.24, 0)], [-d * 1.6 + Vector3(0, 0, 0.05), -d * 0.6, -d * 1.4 + Vector3(0, 0.17, 0.04)]]:
			for v: Vector3 in tri:
				verts.append(v)
				cols.append(Color.WHITE)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	tuft.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var gm := ShaderMaterial.new()
	gm.shader = preload("res://shaders/grass.gdshader")
	tuft.surface_set_material(0, gm)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = tuft
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	var xs: Array[Transform3D] = []
	var tint: Array[Color] = []
	var lo := float(Content.GARDEN_MIN) + 0.5
	var hi := float(Content.GARDEN_MAX) - 0.5
	var p := float(Content.PLOT)
	var tries := 0
	while xs.size() < 5200 and tries < 20000:
		tries += 1
		var pos := Vector3(rng.randf_range(lo, hi), 0.0, rng.randf_range(lo, hi))
		if pos.x > -0.8 and pos.x < p + 0.8 and pos.z > -0.8 and pos.z < p + 0.8 and not cover_plot:
			continue
		if Vector2(pos.x, pos.z).distance_to(Vector2(BATH.x, BATH.z)) < 4.2:
			continue
		if Vector2(pos.x, pos.z).distance_to(Vector2(STALL.x, STALL.z)) < 2.4:
			continue
		if Vector2(pos.x, pos.z).distance_to(Vector2(PERCH.x, PERCH.z)) < 1.2:
			continue
		var b := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(0.6, 1.15))
		xs.append(Transform3D(b, pos))
		tint.append(Color.from_hsv(rng.randf_range(0.22, 0.3), 0.15, rng.randf_range(0.8, 1.15)))
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])
		mm.set_instance_color(i, tint[i])
	grass = MultiMeshInstance3D.new()
	grass.multimesh = mm
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grass)


func _build_clouds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in 9:
		var c := model("cloud")
		c.position = Vector3(rng.randf_range(-80, 100), rng.randf_range(32, 46), rng.randf_range(-80, 100))
		c.scale = Vector3.ONE * rng.randf_range(2.0, 3.8)
		c.rotation.y = rng.randf() * TAU
		for mi in c.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(c)
		_clouds.append(c)


func _build_decor() -> void:
	for c in _decor.get_children():
		c.queue_free()
	for id: StringName in GameState.decor:
		if not DECOR_SPOTS.has(id):
			continue
		for off: Vector3 in DECOR_SPOTS[id]:
			var n := model(DECOR_MODELS[id])
			n.position = BATH + off
			n.rotation.y = atan2(-off.x, -off.z) if id != &"stones" else 0.0
			_decor.add_child(n)
			if id == &"lanterns":
				var l := OmniLight3D.new()
				l.light_color = Color(1.0, 0.7, 0.4)
				l.light_energy = 0.6
				l.omni_range = 3.0
				l.position = Vector3(0.42, 1.3, 0)
				n.add_child(l)
	shown_decor = GameState.decor.size()


## Updates the perch riders, the bath stage and the spa guests from GameState.
func refresh() -> void:
	_build_decor()
	for c in _perch_riders.get_children():
		c.queue_free()
	var i := 0
	for id: StringName in GameState.riders_owned:
		if GameState.riders_seated.has(id) or i >= _perch_spots.size():
			continue
		var r := model(String(id))
		r.position = _perch_spots[i]
		r.rotation.y = PI / 2.0
		r.scale = Vector3.ONE * 2.0
		_perch_riders.add_child(r)
		i += 1
	for rd: Dictionary in Content.RIDERS:
		if GameState.riders_met.has(rd["id"]) and not GameState.riders_owned.has(rd["id"]) and i < _perch_spots.size():
			var s := model(String(rd["id"]))
			s.position = _perch_spots[i]
			s.rotation.y = PI / 2.0
			s.scale = Vector3.ONE * 2.0
			_silhouette(s)
			_perch_riders.add_child(s)
			i += 1
	var stage := GameState.bath_stage if force_stage < 0 else force_stage
	shown_stage = stage
	shown_met = GameState.riders_met.size()
	for c in _bath.find_children("*", "MeshInstance3D", true, false):
		var n := String(c.name)
		if n.begins_with("Stage1"):
			c.visible = stage >= 1
		elif n.begins_with("Stage2"):
			c.visible = stage >= 2
		elif n.begins_with("Stage3"):
			c.visible = stage >= 3
	_steam.emitting = stage >= 1
	_steam.amount = 12 if stage < 3 else 40
	for c in _spa_guests.get_children():
		c.queue_free()
	if stage < 3:
		# Grandma Yaya waits by her dry pool
		var yaya := model("capybara")
		yaya.position = Vector3(2.6, 0.0, 1.4)
		yaya.rotation.y = -2.2
		yaya.scale = Vector3.ONE * 1.1
		_spa_guests.add_child(yaya)
	if stage >= 3:
		var bruno := model("mole")
		bruno.position = Vector3(0.6, 0.05, -1.0)
		bruno.rotation.y = 2.6
		bruno.scale = Vector3.ONE * 1.6
		_spa_guests.add_child(bruno)
		for k in 2:
			var capy := model("capybara")
			capy.position = Vector3(-0.7 + k * 1.3, 0.0, 0.3 - k * 0.6)
			capy.rotation.y = 0.6 + k * 2.4
			var ap: AnimationPlayer = capy.find_child("AnimationPlayer", true, false)
			if ap and ap.has_animation("soak"):
				ap.play("soak")
			_spa_guests.add_child(capy)
		var j := 0
		for rd: Dictionary in Content.RIDERS:
			var g := model(String(rd["id"]))
			var a := j * TAU / 4.0
			g.position = Vector3(cos(a) * 2.55, 0.2, sin(a) * 2.55)
			g.rotation.y = -a - PI / 2.0
			g.scale = Vector3.ONE * 2.0
			_spa_guests.add_child(g)
			j += 1


func _process(delta: float) -> void:
	for c in _clouds:
		c.position.x += delta * 0.8
		if c.position.x > 140.0:
			c.position.x = -120.0
	if force_stage < 0 and (GameState.bath_stage != shown_stage or GameState.riders_met.size() != shown_met \
			or GameState.decor.size() != shown_decor):
		refresh()


func _silhouette(n: Node) -> void:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(0.08, 0.08, 0.1)
	for c in n.find_children("*", "MeshInstance3D", true, false):
		(c as MeshInstance3D).material_override = m


## Which interactable is near this point (player position), or "".
func near(p: Vector3) -> String:
	if p.y < -0.2:
		return ""
	var flat := Vector2(p.x, p.z)
	if flat.distance_to(Vector2(STALL.x + 1.0, STALL.z)) < 2.4:
		return "stall"
	if flat.distance_to(Vector2(PERCH.x, PERCH.z)) < 2.0:
		return "perch"
	if flat.distance_to(Vector2(BATH.x, BATH.z)) < 3.2:
		return "bath"
	return ""

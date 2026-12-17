class_name RemotePlayer
extends Node3D
## Another player seen online: a capybara with a scarf in their colour and a name tag.
## Positions arrive 15 times a second and are smoothed; walking, digging, swimming and
## climbing are animated procedurally on top of the model.

var peer_id := 0
var col := Color.WHITE
var model: Node3D
var tag: Label3D
var lamp: OmniLight3D
var _target := Vector3.ZERO
var _yaw := 0.0
var _pitch := 0.0
var _flags := 0
var _t := 0.0
var _walk := 0.0
var _strike := 0.0
var _strike_side := 1.0
var _has_state := false
var _head: Node3D


func setup(id: int, p_name: String, p_col: Color) -> void:
	peer_id = id
	col = p_col
	model = preload("res://scripts/hub3d.gd").model("capybara")
	model.scale = Vector3.ONE * 0.78
	model.position = Vector3(0, -0.35, 0.12)
	add_child(model)
	var ap: AnimationPlayer = model.find_child("AnimationPlayer", true, false)
	if ap:
		ap.speed_scale = 1.0 + randf() * 0.2
	_head = model.find_child("head*", true, false) as Node3D
	# scarf in the player's colour, so friends can be told apart from far away
	var scarf := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.13
	tm.outer_radius = 0.2
	tm.rings = 24
	tm.ring_segments = 10
	scarf.mesh = tm
	var sm := StandardMaterial3D.new()
	sm.albedo_color = col
	sm.roughness = 0.85
	scarf.material_override = sm
	scarf.position = Vector3(0, 0.05, -0.2)
	scarf.rotation_degrees = Vector3(72, 0, 0)
	add_child(scarf)
	var tail := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.07, 0.2, 0.025)
	tail.mesh = bm
	tail.material_override = sm
	tail.position = Vector3(0.12, -0.06, -0.16)
	tail.rotation_degrees = Vector3(10, 0, -12)
	add_child(tail)
	tag = Label3D.new()
	tag.text = p_name
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.no_depth_test = true
	tag.fixed_size = false
	tag.pixel_size = 0.0032
	tag.font_size = 56
	tag.outline_size = 14
	tag.modulate = col.lightened(0.25)
	tag.outline_modulate = Color(0, 0, 0, 0.75)
	tag.position = Vector3(0, 0.62, 0)
	tag.render_priority = 10
	tag.outline_render_priority = 9
	add_child(tag)
	lamp = OmniLight3D.new()
	lamp.light_color = Color(1.0, 0.86, 0.6).lerp(col, 0.25)
	lamp.omni_range = 4.5
	lamp.light_energy = 0.0
	lamp.position = Vector3(0, 0.3, -0.3)
	add_child(lamp)


func push(pos: Vector3, yaw: float, pitch: float, flags: int) -> void:
	if not _has_state or pos.distance_to(position) > 6.0:
		position = pos
		rotation.y = yaw
	_has_state = true
	_target = pos
	_yaw = yaw
	_pitch = pitch
	if flags & 2 and not (_flags & 2):
		strike()
	_flags = flags


func strike() -> void:
	_strike = 1.0
	_strike_side = -_strike_side


func _process(delta: float) -> void:
	_t += delta
	position = position.lerp(_target, 1.0 - exp(-14.0 * delta))
	rotation.y = lerp_angle(rotation.y, _yaw, 1.0 - exp(-12.0 * delta))
	var walking := (_flags & 1) != 0
	var sprint := (_flags & 16) != 0
	var swim := (_flags & 4) != 0
	var climb := (_flags & 8) != 0
	_walk = move_toward(_walk, 1.0 if walking or swim or climb else 0.0, delta * 5.0)
	_strike = maxf(_strike - delta * 3.6, 0.0)
	var f := 9.0 if not sprint else 13.0
	var ph := _t * f
	# waddle: a little hop per step and a roll from side to side
	model.position.y = -0.35 + absf(sin(ph)) * 0.045 * _walk
	model.rotation.z = sin(ph) * 0.07 * _walk
	var lunge := sin(_strike * PI)
	# digging: dip the nose toward where they look and shove forward
	model.rotation.x = clampf(-_pitch * 0.35, -0.5, 0.5) - lunge * 0.32 + (0.5 if climb else 0.0)
	model.rotation.y = lunge * 0.18 * _strike_side
	model.position.z = 0.12 - lunge * 0.1
	if swim:
		model.position.y = -0.42 + sin(_t * 2.4) * 0.03
	if _head:
		_head.rotation.x = clampf(-_pitch, -0.6, 0.6) * 0.5
	# the lamp only matters in the tunnels
	var under := position.y < -1.5
	lamp.light_energy = move_toward(lamp.light_energy, 0.9 if under else 0.0, delta * 2.0)
	lamp.visible = lamp.light_energy > 0.01
	# the tag fades with distance so a crowd does not clutter the view
	var cam := get_viewport().get_camera_3d()
	if cam:
		var d := cam.global_position.distance_to(global_position)
		tag.modulate.a = clampf(1.3 - d / 40.0, 0.25, 1.0)

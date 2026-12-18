extends Node3D
## First-person capybara. Box-vs-voxel physics (no physics engine), mouse/gamepad look,
## Blender-animated front paws, friends peeking from the top of the view.
## Feel: acceleration and friction, sprint, coyote time, jump buffer, automatic one-block
## step-up, landing dip, head bob, paw sway and trauma-based camera shake.

const HALF := Vector3(0.3, 0.35, 0.3)
const EYE := 0.22
const GRAV := 20.0
const WALK := 4.2
const SPRINT := 1.55
const ACCEL := 38.0
const AIR_ACCEL := 14.0
const FRICTION := 30.0
const JUMP := 6.9
const SWIM_UP := 3.0
const MAX_FALL := 30.0
const WALL := 0.24
const COYOTE := 0.12
const JUMP_BUFFER := 0.15
const STEP := 1.02
const FOV := 78.0

var world: Node3D
var vel := Vector3.ZERO
var on_floor := false
var in_water := false
var climbing := false
var sprinting := false
var controls_enabled := true
var stun := 0.0
var dig_cd := 0.0
var since_dig := 9.0
var dig_anim := 0.0
var pitch := 0.0
var aim: Dictionary = {}
var _bob := 0.0
var _step_t := 0.0
var _coyote := 0.0
var _jump_buf := 0.0
var _cam_off := 0.0
var _cam_vel := 0.0
var _trauma := 0.0
var _sway := Vector2.ZERO
var _punch := 0.0
var _pending_dig := -1.0      # seconds until the swinging claws reach the ground
var _pending_cell := Vector3i.ZERO
var _pending_water := false
const IMPACT_DELAY := 0.15    # matches the swipe in PawsRig (wind-up + swipe)

var camera: Camera3D
var light: OmniLight3D
var paws: Node3D
var paws_anim: AnimationPlayer
var rig: PawsRig
var paw_light: OmniLight3D
var riders_node: Node3D
var _paws_base := Vector3(0, 0.035, -0.02)


func _ready() -> void:
	camera = Camera3D.new()
	camera.position = Vector3(0, EYE, 0)
	camera.near = 0.04
	camera.far = 300.0
	camera.fov = FOV
	add_child(camera)
	light = OmniLight3D.new()
	light.light_color = Color(1.0, 0.86, 0.6)
	light.light_energy = 1.6
	light.omni_attenuation = 0.9
	light.position = Vector3(0, 0.1, -0.2)
	camera.add_child(light)
	paws = preload("res://scripts/hub3d.gd").model("paws")
	paws.position = _paws_base
	paws.scale = Vector3.ONE * 0.74
	camera.add_child(paws)
	paws_anim = paws.find_child("AnimationPlayer", true, false)
	rig = PawsRig.new()
	if rig.setup(paws):
		if paws_anim:
			paws_anim.stop()
			paws_anim.active = false
		paws_anim = null
	else:
		rig = null
	Events.find_collected.connect(func(_id: StringName) -> void:
		if rig:
			rig.grab())
	for mi in paws.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	apply_fur()
	Events.quality_changed.connect(apply_fur)
	# the lantern sits right next to the paws and would burn them white: they get their own soft light
	for gi in paws.find_children("*", "GeometryInstance3D", true, false):
		(gi as VisualInstance3D).layers = 2
	light.light_cull_mask = 0xFFFFF & ~2
	paw_light = OmniLight3D.new()
	paw_light.light_cull_mask = 2
	paw_light.light_color = Color(1.0, 0.86, 0.62)
	paw_light.omni_range = 2.5
	paw_light.light_energy = 0.0
	paw_light.position = Vector3(0, 0.35, 0.35)
	camera.add_child(paw_light)
	riders_node = Node3D.new()
	camera.add_child(riders_node)
	Events.riders_changed.connect(_rebuild_riders)
	Events.upgrade_bought.connect(func(_k: StringName, _l: int) -> void: _update_light())
	_rebuild_riders()
	_update_light()
	_ready_motion()


func _update_light() -> void:
	light.omni_range = GameState.light_radius()


func _rebuild_riders() -> void:
	for c in riders_node.get_children():
		c.queue_free()
	var spots := [Vector3(0.34, 0.33, -0.62), Vector3(-0.34, 0.33, -0.62)]
	var i := 0
	for id: StringName in GameState.riders_seated:
		var r := preload("res://scripts/hub3d.gd").model(String(id))
		r.position = spots[i % 2]
		r.rotation = Vector3(0.5, PI + (0.5 if i == 0 else -0.5), 0)
		r.scale = Vector3.ONE * 0.5
		for mi in r.find_children("*", "MeshInstance3D", true, false):
			(mi as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		riders_node.add_child(r)
		i += 1


func climb_speed() -> float:
	return float(Content.upgrade_value(&"climb", GameState.level(&"climb")))


# ---------------- collision ----------------

## Collision against the terrain as it is drawn: the smooth surface over the cells, not their boxes.
## A smooth "solidness" field (trilinear over cell centres; the drawn surface sits near 0.5) is
## sampled at points over the body: 3 heights x (centre + ring of 8). Flat floors and walls lie
## exactly on cell faces, so standing, digging and climbing keep the same heights as before,
## while rounded edges and inner corners now push back where you see them.
const SOLID_ISO := 0.5
const RING := 0.22
const FEET_RING := 0.35     # feet ring radius as a fraction of RING
var _nb := PackedByteArray()
var _nb_key := Vector3i(-99999, 0, 0)
var _nb_any := false
var _nb_dirty := true          # set every frame: digging may have changed the cells


func _fill_nb(bx: int, br: int, bz: int) -> void:
	_nb_key = Vector3i(bx, br, bz)
	_nb_dirty = false
	_nb_any = false
	if _nb.size() != 64:
		_nb.resize(64)
	for i in 64:
		var x := bx + (i & 3)
		var r := br + ((i >> 2) & 3)
		var z := bz + ((i >> 4) & 3)
		var v := 1 if world.solid_at(x, r, z) else 0
		_nb[i] = v
		if v:
			_nb_any = true
var _ring_pts: Array[Vector3] = []


func _overlaps(p: Vector3) -> bool:
	# broad phase: the cells around the body (one cell of margin for the smooth blend)
	var bx := int(floor(p.x - HALF.x - 0.5))
	var bz := int(floor(p.z - HALF.z - 0.5))
	var br := int(floor(-(p.y + HALF.y) - 0.5))
	if bx != _nb_key.x or br != _nb_key.y or bz != _nb_key.z or _nb_dirty:
		_fill_nb(bx, br, bz)
	if not _nb_any:
		return false
	if _ring_pts.is_empty():
		for k in 9:
			if k == 8:
				_ring_pts.append(Vector3.ZERO)
			else:
				var a := k * TAU / 8.0
				_ring_pts.append(Vector3(cos(a) * RING, 0.0, sin(a) * RING))
	# feet are a narrow ring (so Kapi stands on the floor she sees, not floating over its rounded edges);
	# the body and head use the full ring to keep the eye away from walls
	for hy: float in [-HALF.y + 0.03, 0.0, HALF.y - 0.05]:
		var k := FEET_RING if hy < 0.0 else 1.0
		for o: Vector3 in _ring_pts:
			if _nb_density(p.x + o.x * k, p.y + hy, p.z + o.z * k, bx, br, bz) > SOLID_ISO + 0.002:
				return true
	return false


func _nb_density(px: float, py: float, pz: float, bx: int, br: int, bz: int) -> float:
	var gx := px - 0.5 - bx
	var gr := -py - 0.5 - br
	var gz := pz - 0.5 - bz
	var x0 := clampi(int(floor(gx)), 0, 2)
	var r0 := clampi(int(floor(gr)), 0, 2)
	var z0 := clampi(int(floor(gz)), 0, 2)
	var fx := clampf(gx - x0, 0.0, 1.0)
	var fr := clampf(gr - r0, 0.0, 1.0)
	var fz := clampf(gz - z0, 0.0, 1.0)
	var i0 := x0 + r0 * 4 + z0 * 16
	var sum := _nb[i0] + _nb[i0 + 1] + _nb[i0 + 4] + _nb[i0 + 5] + _nb[i0 + 16] + _nb[i0 + 17] + _nb[i0 + 20] + _nb[i0 + 21]
	if sum == 0:
		return 0.0
	if sum == 8:
		return 1.0
	var c000 := float(_nb[i0])
	var c100 := float(_nb[i0 + 1])
	var c010 := float(_nb[i0 + 4])
	var c110 := float(_nb[i0 + 5])
	var c001 := float(_nb[i0 + 16])
	var c101 := float(_nb[i0 + 17])
	var c011 := float(_nb[i0 + 20])
	var c111 := float(_nb[i0 + 21])
	var a := lerpf(lerpf(c000, c100, fx), lerpf(c010, c110, fx), fr)
	var b := lerpf(lerpf(c001, c101, fx), lerpf(c011, c111, fx), fr)
	return lerpf(a, b, fz)


func occupied_cells() -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var p := position
	for r in range(int(floor(-(p.y + HALF.y) + 0.001)), int(floor(-(p.y - HALF.y) - 0.001)) + 1):
		for z in range(int(floor(p.z - HALF.z)), int(floor(p.z + HALF.z - 0.001)) + 1):
			for x in range(int(floor(p.x - HALF.x)), int(floor(p.x + HALF.x - 0.001)) + 1):
				out.append(Vector3i(x, r, z))
	return out


func depth() -> int:
	var r := int(floor(-(position.y - HALF.y) - 0.01))
	return maxi(r, 0)


func feet_cell() -> Vector3i:
	return Vector3i(int(floor(position.x)), int(floor(-(position.y - HALF.y) - 0.01)), int(floor(position.z)))


func head_in_water() -> bool:
	if world == null or camera == null:
		return false
	var c := VoxelGrid.cell_at(camera.global_position)
	return world.grid.is_water(c.x, c.y, c.z)


## Moves along one axis in small steps; returns true if blocked.
## Grounded horizontal moves walk up one-block ledges without a jump.
func _move_axis(axis: int, amount: float) -> bool:
	if amount == 0.0:
		return false
	var steps := int(ceil(absf(amount) / 0.1))
	var s := amount / steps
	for i in steps:
		var np := position
		np[axis] += s
		if _overlaps(np):
			if axis != 1 and on_floor and not in_water and vel.y <= 0.01:
				var lift := Vector3(0, STEP, 0)
				if not _overlaps(position + lift) and not _overlaps(np + lift):
					position = np + lift
					_cam_off -= STEP
					continue
			return true
		position = np
	return false


func _push_out_of_obstacles() -> void:
	if position.y < -0.5 or world.hub == null:
		return
	var flat := Vector2(position.x, position.z)
	for o: Array in world.hub.obstacles:
		var c: Vector2 = o[0]
		var rad: float = float(o[1]) + HALF.x
		var d := flat - c
		if d.length() < rad:
			var n := d.normalized() if d.length() > 0.001 else Vector2.RIGHT
			flat = c + n * rad
	position.x = flat.x
	position.z = flat.y


# ---------------- input ----------------

# _input, not _unhandled_input: HUD panels under the (captured) cursor must never eat the look,
# whatever keys are held.
func _input(event: InputEvent) -> void:
	if not controls_enabled or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return
	if event is InputEventMouseMotion:
		var m := event as InputEventMouseMotion
		# screen_relative: raw pixels, independent of window size and UI stretch
		var rel := m.screen_relative
		var k := Settings.sensitivity * 0.005
		rotation.y -= rel.x * k
		pitch -= rel.y * k * (-1.0 if Settings.invert_y else 1.0)
		pitch = clampf(pitch, -1.53, 1.53)
		camera.rotation.x = pitch
		_sway += rel * 0.0003


func shake(amount: float) -> void:
	_trauma = minf(_trauma + amount, 0.6)


func _ready_motion() -> void:
	set_physics_process(false)


func _process(delta: float) -> void:
	if world == null:
		return

	var n := clampi(int(ceil(delta * 120.0)), 1, 8)
	_steps = n
	_nb_dirty = true
	for i in n:
		_actions_this_step = i == 0
		_physics_process(minf(delta, 1.0 / 15.0) / n)
	_actions_this_step = true


var _actions_this_step := true
var _steps := 1


func _physics_process(delta: float) -> void:
	if world == null:
		return
	stun = maxf(stun - delta, 0.0)
	dig_cd -= delta
	since_dig += delta
	dig_anim = maxf(dig_anim - delta, 0.0)
	_coyote = maxf(_coyote - delta, 0.0)
	_jump_buf = maxf(_jump_buf - delta, 0.0)
	var active := controls_enabled and stun <= 0.0
	# the cells may have changed (digging, plugs, other players, falling gravel): re-read them
	_nb_dirty = true
	_unstick()
	var c := VoxelGrid.cell_at(position)
	in_water = world.grid.is_water(c.x, c.y, c.z)

	# gamepad look
	if controls_enabled:
		var lx := Input.get_joy_axis(0, JOY_AXIS_RIGHT_X)
		var ly := Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y)
		if absf(lx) > 0.15:
			rotation.y -= lx * 2.6 * delta
			_sway.x += lx * 0.01
		if absf(ly) > 0.15:
			pitch = clampf(pitch - ly * 2.0 * delta * (-1.0 if Settings.invert_y else 1.0), -1.5, 1.5)
			camera.rotation.x = pitch

	# horizontal movement with acceleration and friction
	var wish := Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back") if active else Vector2.ZERO
	var dir := Basis(Vector3.UP, rotation.y) * Vector3(wish.x, 0, wish.y)
	sprinting = active and Input.is_action_pressed(&"sprint") and wish.y < -0.1 and not in_water
	var speed := WALK * (0.6 if in_water else 1.0) * (SPRINT if sprinting else 1.0)
	var target := Vector2(dir.x, dir.z) * speed
	var hv := Vector2(vel.x, vel.z)
	var acc := ACCEL if on_floor or in_water else AIR_ACCEL
	if target.length() < 0.01:
		acc = FRICTION if on_floor or in_water else AIR_ACCEL * 0.5
	hv = hv.move_toward(target, acc * delta)
	vel.x = hv.x
	vel.z = hv.y

	var up := active and Input.is_action_pressed(&"up")
	var down := active and Input.is_action_pressed(&"down")
	if active and _actions_this_step and Input.is_action_just_pressed(&"up"):
		_jump_buf = JUMP_BUFFER
	var wall: bool = up and (_overlaps(position + Vector3(WALL, 0, 0)) or _overlaps(position + Vector3(-WALL, 0, 0)) \
		or _overlaps(position + Vector3(0, 0, WALL)) or _overlaps(position + Vector3(0, 0, -WALL)))
	var was_climbing := climbing
	climbing = false
	if in_water:
		var mult := float(Content.rider(&"duckling")["value"]) if GameState.has_seated(&"duckling") else 1.0
		vel.y = clampf(vel.y - GRAV * 0.15 * delta, -2.0, 1.0)
		if up:
			vel.y = SWIM_UP * mult
		elif down:
			vel.y = -SWIM_UP
	elif _jump_buf > 0.0 and (on_floor or _coyote > 0.0):
		vel.y = JUMP
		_jump_buf = 0.0
		_coyote = 0.0
		on_floor = false
		Audio.play("step", 1.3, -10.0)
	elif up and wall and not on_floor:
		climbing = true
		vel.y = climb_speed()
	else:
		if was_climbing and up:
			vel.y = 4.6     # little hop over the lip
		vel.y = maxf(vel.y - GRAV * delta, -MAX_FALL)

	var was_floor := on_floor
	if _move_axis(0, vel.x * delta):
		vel.x = 0.0
	if _move_axis(2, vel.z * delta):
		vel.z = 0.0
	_push_out_of_obstacles()
	var pre_fall := vel.y
	var hit_y := _move_axis(1, vel.y * delta)
	on_floor = false
	if hit_y:
		if vel.y < 0.0:
			on_floor = true
		vel.y = 0.0
	elif absf(vel.y) < 0.01:
		on_floor = _overlaps(position + Vector3(0, -0.02, 0))
	if on_floor:
		_coyote = COYOTE
		if not was_floor and pre_fall < -6.0:
			_cam_vel -= minf(-pre_fall, 22.0) * 0.12
			if rig:
				rig.land(-pre_fall)
			shake(clampf((-pre_fall - 6.0) / 40.0, 0.0, 0.25))
			Audio.play("step", 0.7, -4.0)
	# start climbing from the floor when hugging a wall and holding jump
	if on_floor and up and wall and not in_water and not Input.is_action_just_pressed(&"up"):
		vel.y = climb_speed()
		on_floor = false

	# aim, dig, plug
	if since_dig > 1.0:
		GameState.regen_stamina(5.0 * delta)
	if not _actions_this_step:
		_animate(delta, Vector2(vel.x, vel.z).length() > 0.5)
		return
	aim = world.grid.raycast(camera.global_position, -camera.global_basis.z, Content.REACH)
	if _pending_dig >= 0.0:
		_pending_dig -= delta * _steps    # actions run on one substep per frame
		if _pending_dig < 0.0:
			world.try_dig(_pending_cell, _pending_water)
			_nb_dirty = true
			_punch = 0.04
	if active and Input.is_action_pressed(&"dig") and dig_cd <= 0.0 and aim.get("hit", false):
		dig_cd = Content.DIG_INTERVAL
		since_dig = 0.0
		dig_anim = 0.22
		if paws_anim:
			paws_anim.stop()
			paws_anim.play("dig", -1, 2.2)
		if rig:
			rig.strike(not world.can_dig(aim["cell"]))
			# the hit lands when the claws do, so sound, debris and shake meet the motion
			_pending_dig = IMPACT_DELAY
			_pending_cell = aim["cell"]
			_pending_water = in_water
		else:
			world.try_dig(aim["cell"], in_water)
			_punch = 0.035
	if active:
		if Input.is_action_just_pressed(&"plug"):
			if aim.get("hit", false):
				world.try_plug(aim["prev"])
				_nb_dirty = true
		if Input.is_action_just_pressed(&"rope"):
			world.use_rope()
		if Input.is_action_just_pressed(&"interact"):
			world.try_interact()

	_animate(delta, Vector2(vel.x, vel.z).length() > 0.5)


func _animate(delta: float, moving: bool) -> void:
	var walking := moving and on_floor
	if walking:
		_bob += delta * (12.0 if sprinting else 9.0)
		_step_t -= delta
		if _step_t <= 0.0:
			_step_t = 0.26 if sprinting else 0.34
			var underground := position.y < -0.5
			Audio.play("step", randf_range(0.9, 1.1) * (0.8 if underground else 1.0), -11.0 if underground else -13.0)
	elif climbing:
		_bob += delta * 7.0
		_step_t -= delta
		if _step_t <= 0.0:
			_step_t = 0.3
			Audio.play("dig", randf_range(1.4, 1.6), -18.0)
	else:
		_bob = lerpf(_bob, round(_bob / PI) * PI, minf(delta * 6.0, 1.0))
	# spring the camera offset back to rest (step-ups and landings)
	_cam_vel += (-_cam_off * 90.0 - _cam_vel * 14.0) * delta
	# the dip may never carry the eye out of the body (it used to sink through the floor on landings)
	_cam_off = clampf(_cam_off + _cam_vel * delta, -0.42, 0.1)
	var amp := 0.035 if sprinting else 0.024
	var bob_y := sin(_bob * 2.0) * amp if (walking or climbing) else 0.0
	var bob_x := cos(_bob) * amp * 0.6 if walking else 0.0
	_trauma = maxf(_trauma - delta * 1.6, 0.0)
	var sh := _trauma * _trauma
	var t := Time.get_ticks_msec() / 1000.0
	camera.position = Vector3(bob_x + sin(t * 47.0) * sh * 0.06, EYE + bob_y + _cam_off + cos(t * 53.0) * sh * 0.05, 0)
	_keep_eye_clear()
	var local_vel: Vector3 = global_basis.inverse() * vel
	var strafe_tilt: float = clampf(-local_vel.x * 0.011, -0.04, 0.04) if (on_floor and not climbing) else 0.0
	var roll: float = sin(t * 39.0) * sh * 0.05 - _sway.x * 0.6 + strafe_tilt
	if stun > 0.0:
		roll += sin(stun * 18.0) * 0.08
	camera.rotation.z = lerpf(camera.rotation.z, roll, minf(delta * 12.0, 1.0))
	if light and light.visible:
		light.light_energy = 1.62 + sin(t * 3.7) * 0.05 + sin(t * 7.3) * 0.025
	_punch = move_toward(_punch, 0.0, delta * 0.35)
	camera.rotation.x = pitch - _punch
	camera.fov = lerpf(camera.fov, FOV + (9.0 if sprinting and walking else 0.0), minf(delta * 6.0, 1.0))
	# paws lag behind the view and follow the bob
	_sway = _sway.lerp(Vector2.ZERO, minf(delta * 8.0, 1.0))
	paws.position = _paws_base + Vector3(-_sway.x * 0.6 + bob_x * 0.5, _sway.y * 0.6 + bob_y * 0.6 - (0.02 if sprinting else 0.0), 0)
	paws.rotation = Vector3(0.1 - _sway.y * 0.8, -_sway.x * 1.2, 0)
	if rig:
		rig.look = _sway * 7.0
		rig.airborne = not on_floor and not in_water and not climbing
		rig.update(delta, walking, sprinting and walking, climbing, in_water and not on_floor, _bob)
		return
	if paws_anim == null or dig_anim > 0.0:
		return
	var want := "idle"
	if in_water:
		want = "swim"
	elif walking or climbing:
		want = "walk"
	if paws_anim.current_animation != want:
		paws_anim.play(want, 0.15, 1.35 if sprinting else 1.0)


func stunned(seconds: float) -> void:
	stun = seconds
	vel = Vector3.ZERO
	shake(0.4)


## Shell fur on the paws: more shells on higher quality (none on Low).
func apply_fur() -> void:
	for n in paws.find_children("*", "MeshInstance3D", true, false):
		if n.get_meta("fur_shell", false):
			n.get_parent().remove_child(n)
			n.queue_free()
	var shells: int = [0, 4, 8, 12][clampi(Settings.quality, 0, 3)]
	if shells > 0:
		Fur.add(paws, shells, 0.01, 240.0, Vector3(0, 0, 0.6))
		for gi in paws.find_children("*", "GeometryInstance3D", true, false):
			(gi as VisualInstance3D).layers = 2


## The block under the claws broke: a firmer kick of the view and a follow-through.
func on_break() -> void:
	_punch = 0.06
	if rig:
		rig.on_break()


# ---------------- eye clearance ----------------
# The terrain is drawn as a smooth surface over the voxel cells, so its rounded inner corners
# (floor meets wall, ceiling of a narrow shaft) bulge a little into cells the box collision
# calls empty. The eye is nudged out of that bulge so the view never pokes through the ground.

const EYE_CLEAR := 0.3     # smooth "solidness" allowed at the eye (the surface sits near 0.5)


func _cell_solid(x: int, r: int, z: int) -> float:
	if r < 0:
		return 0.0
	return 1.0 if world.grid.is_solid(x, r, z) else 0.0


## Trilinear blend of the 8 cell centres around a world point: 0 in open air, 1 inside rock.
func solid_density(p: Vector3) -> float:
	var gx := p.x - 0.5
	var gr := -p.y - 0.5
	var gz := p.z - 0.5
	var x0 := int(floor(gx))
	var r0 := int(floor(gr))
	var z0 := int(floor(gz))
	var fx := gx - x0
	var fr := gr - r0
	var fz := gz - z0
	var d := 0.0
	for i in 8:
		var dx := i & 1
		var dr := (i >> 1) & 1
		var dz := (i >> 2) & 1
		var w := (fx if dx else 1.0 - fx) * (fr if dr else 1.0 - fr) * (fz if dz else 1.0 - fz)
		if w > 0.0:
			d += w * _cell_solid(x0 + dx, r0 + dr, z0 + dz)
	return d


## If the body ever ends up inside the ground (a cell filled on top of it, a lag spike),
## slide it to the nearest free spot instead of letting it fall through.
func _unstick() -> void:
	if not _overlaps(position):
		return
	for rad: float in [0.1, 0.2, 0.35, 0.5, 0.75, 1.0, 1.5]:
		for o: Vector3 in [Vector3.UP, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK,
				Vector3(1, 1, 0), Vector3(-1, 1, 0), Vector3(0, 1, 1), Vector3(0, 1, -1), Vector3.DOWN]:
			var q := position + o.normalized() * rad
			if not _overlaps(q):
				position = q
				vel = Vector3.ZERO
				return


func _keep_eye_clear() -> void:
	if world == null or world.grid == null:
		return
	var p := camera.global_position
	var moved := false
	for i in 5:
		var d := solid_density(p)
		if d <= EYE_CLEAR:
			break
		var h := 0.06
		var g := Vector3(
			solid_density(p + Vector3(h, 0, 0)) - solid_density(p - Vector3(h, 0, 0)),
			solid_density(p + Vector3(0, h, 0)) - solid_density(p - Vector3(0, h, 0)),
			solid_density(p + Vector3(0, 0, h)) - solid_density(p - Vector3(0, 0, h)))
		if g.length_squared() < 1e-6:
			# deep in a flat solid region: fall back toward the body centre
			g = p - global_position
			if g.length_squared() < 1e-6:
				break
		p -= g.normalized() * minf((d - EYE_CLEAR) * 0.6 + 0.02, 0.12)
		moved = true
	if moved:
		var local := to_local(p)
		# never leave the body: the eye stays within the capybara's own box
		local = local.clamp(-HALF + Vector3(0.04, 0.04, 0.04), HALF - Vector3(0.04, 0.02, 0.04))
		camera.position = local

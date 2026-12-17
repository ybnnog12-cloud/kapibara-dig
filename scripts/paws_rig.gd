extends RefCounted
class_name PawsRig
## Procedural first-person paw animation, bone by bone on the Skeleton3D of paws.glb:
## arm_R/L (elbow), hand_R/L (wrist) and f0..f3_R/L (fingers; f0 is the outer one).
##
## Every paw lives on its own: the fingers fidget independently, the wrists lag behind the arms,
## and impacts ring out on springs. Layers, summed every frame:
##   idle      breathing, finger fidgets, and now and then a little action
##             (inspect the claws, shake off dirt, stretch, drum the fingers)
##   move      figure-of-eight walk swing with wrist follow-through, sprint pumping,
##             arms up in the air, a dip on landing, sway against the camera's turn
##   climb     hand over hand: reach, grip, pull
##   swim      breaststroke
##   strike    alternate paws: wind-up -> accelerating swipe -> impact (+ recoil and tremble on
##             rock that is too hard, follow-through when the block gives way) -> rake the earth
##             back -> spring home. Every fifth quick hit is a two-paw slam.
##   grab      a paw snatches the find and pulls it in, palm up

const SIDES := ["R", "L"]
const STRIKE_TIME := 0.34
const GRAB_TIME := 0.75
## Pose = [arm pitch, arm twist, arm swing, fwd, lift, side, hand pitch, hand twist, hand swing, curl, spread]
const P_ZERO := [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
const HAND_REST := 0.45

var skel: Skeleton3D
var _arm := {}
var _hand := {}
var _fing := {}
var _rest := {}
var t := 0.0
var _next_side := 0
var _strike := {"R": 9.0, "L": 9.0}      # time since this paw's strike started
var _hard := {"R": false, "L": false}
var _heavy := {"R": false, "L": false}
var _through := {"R": 0.0, "L": 0.0}      # follow-through when the block breaks
var _jig := {"R": 0.0, "L": 0.0}          # impact ring-out
var _last_side := "R"
var _last_strike_t := -9.0
var _combo := 0
var _grab := 9.0
var _grab_side := "R"
var _walk := 0.0
var _sprint := 0.0
var _climb := 0.0
var _swim := 0.0
var _air := 0.0
var _phase := 0.0
var _land := 0.0
var _land_v := 0.0
var _idle_t := 0.0
var _action := ""
var _action_t := 0.0
var _rng := RandomNumberGenerator.new()
var look := Vector2.ZERO        # camera turn this frame (set by the player), for sway
var airborne := false


func setup(root: Node) -> bool:
	_rng.randomize()
	skel = null
	for c in root.find_children("*", "Skeleton3D", true, false):
		skel = c
		break
	if skel == null:
		return false
	for s: String in SIDES:
		_arm[s] = skel.find_bone("arm_" + s)
		_hand[s] = skel.find_bone("hand_" + s)
		var f := []
		for i in 4:
			f.append(skel.find_bone("f%d_%s" % [i, s]))
		_fing[s] = f
	if int(_arm["R"]) < 0 or int(_hand["R"]) < 0:
		skel = null
		return false
	for b in skel.get_bone_count():
		_rest[b] = skel.get_bone_rest(b)
	return true


# ---------------- events ----------------

## A dig hit: the next paw strikes. hard = the claws bounce off.
func strike(hard: bool) -> void:
	_combo = _combo + 1 if t - _last_strike_t < 0.65 else 0
	_last_strike_t = t
	_idle_t = 0.0
	_action = ""
	if _combo > 0 and _combo % 5 == 4 and not hard:
		for s: String in SIDES:
			_start_strike(s, false, true)
		return
	var s: String = SIDES[_next_side]
	_next_side = 1 - _next_side
	_start_strike(s, hard, false)


func _start_strike(s: String, hard: bool, heavy: bool) -> void:
	_strike[s] = 0.0
	_hard[s] = hard
	_heavy[s] = heavy
	_through[s] = 0.0
	_last_side = s


## The block under the claws gave way: the striking paw follows through.
func on_break() -> void:
	_through[_last_side] = 1.0
	_jig[_last_side] = 1.0


func grab() -> void:
	_grab = 0.0
	_grab_side = "L" if _last_side == "R" else "R"
	_idle_t = 0.0


## Landing: speed is the fall speed (m/s).
func land(speed: float) -> void:
	_land_v -= clampf(speed / 14.0, 0.0, 1.0) * 6.0


# ---------------- curves ----------------

static func _ease_out(x: float) -> float:
	return 1.0 - pow(1.0 - clampf(x, 0.0, 1.0), 3.0)


static func _ease_in(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * x


static func _smooth(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return x * x * (3.0 - 2.0 * x)


## Settles to 1 with a little overshoot (a damped spring), for recoveries.
static func _springy(x: float) -> float:
	x = clampf(x, 0.0, 1.0)
	return 1.0 - exp(-6.0 * x) * cos(x * 9.0)


static func _mix(a: Array, b: Array, k: float) -> Array:
	var o := []
	for i in a.size():
		o.append(lerpf(float(a[i]), float(b[i]), k))
	return o


func _strike_pose(s: String) -> Array:
	var st: float = float(_strike[s]) / STRIKE_TIME
	if st >= 1.0:
		return P_ZERO
	var hard: bool = _hard[s]
	var big := 1.35 if bool(_heavy[s]) else 1.0
	var wind := [0.2 * big, -0.3, -0.12, -0.04, 0.035, 0.01, 0.55, -0.25, 0.0, -0.45, 0.3]
	var hit := [-0.2 * big, 0.25, 0.1, 0.07 * big, -0.025, -0.01, -0.65, 0.15, 0.0, 0.15, 0.32]
	var rake := [-0.04, 0.1, 0.04, -0.03, 0.0, 0.0, -0.05, 0.35, 0.0, 1.0, 0.05]
	if st < 0.3:                               # wind-up: raise, cock the wrist, open the claws
		return _mix(P_ZERO, wind, _ease_out(st / 0.3))
	if st < 0.46:                              # swipe: accelerating into the ground
		return _mix(wind, hit, _ease_in((st - 0.3) / 0.16))
	if st < 0.6:                               # impact
		var k := (st - 0.46) / 0.14
		var p := hit.duplicate()
		if hard:                               # the rock wins: bounce back and tremble
			var b := sin(k * PI)
			p[0] = float(p[0]) + 0.25 * b
			p[6] = float(p[6]) + 0.5 * b
			p[3] = float(p[3]) - 0.06 * b
			p[1] = float(p[1]) + sin(k * 55.0) * 0.12 * (1.0 - k)
			p[9] = 0.05
			p[10] = 0.4
		else:                                  # claws sink in and grab
			p[9] = lerpf(0.15, 0.85, _smooth(k))
			p[3] = float(p[3]) + 0.05 * float(_through[s]) * sin(k * PI * 0.5)
		return p
	var k2 := (st - 0.6) / 0.4                 # rake the earth back, then spring home
	if hard:
		return _mix(hit, P_ZERO, _springy(k2))
	if k2 < 0.45:
		return _mix(hit, rake, _smooth(k2 / 0.45))
	return _mix(rake, P_ZERO, _springy((k2 - 0.45) / 0.55))


func _grab_pose(s: String) -> Array:
	if s != _grab_side or _grab >= GRAB_TIME:
		return P_ZERO
	var g := _grab / GRAB_TIME
	var reach := [0.06, 0.1, 0.05, 0.07, 0.02, 0.0, -0.2, 0.0, 0.0, -0.35, 0.3]
	var snatch := [0.04, 0.2, 0.08, 0.05, 0.02, 0.0, -0.35, 0.2, 0.0, 1.15, 0.0]
	var show := [0.16, 0.9, 0.1, -0.04, 0.04, 0.02, -0.1, 0.6, 0.0, 0.85, 0.0]
	if g < 0.2:
		return _mix(P_ZERO, reach, _ease_out(g / 0.2))
	if g < 0.38:
		return _mix(reach, snatch, _ease_in((g - 0.2) / 0.18))
	if g < 0.7:
		return _mix(snatch, show, _smooth((g - 0.38) / 0.32))
	return _mix(show, P_ZERO, _springy((g - 0.7) / 0.3))


## Little idle actions so the paws feel alive when nothing happens.
func _action_pose(s: String) -> Array:
	if _action == "":
		return P_ZERO
	var a := _action_t
	match _action:
		"claws":                 # turn the right paw over and look at the claws
			if s != "R":
				return P_ZERO
			var k := _smooth(a / 0.5) * (1.0 - _smooth((a - 1.8) / 0.5))
			return [0.32 * k, 1.25 * k, 0.12 * k, -0.03 * k, 0.04 * k, 0.0, 0.25 * k, 0.4 * k, 0.0, 0.0, 0.0]
		"shake":                 # flick the dirt off both paws
			var k := sin(clampf(a / 1.0, 0.0, 1.0) * PI)
			var w := sin(a * 42.0) * k
			return [0.12 * k, w * 0.35, w * 0.08, 0.0, 0.02 * k, 0.0, w * 0.5, w * 0.4, 0.0, -0.2 * k, 0.35 * k]
		"stretch":               # spread every claw, then flex
			var k := sin(clampf(a / 1.4, 0.0, 1.0) * PI)
			var c := -0.55 * k if a < 0.8 else 0.7 * k
			return [0.18 * k, 0.0, 0.0, 0.03 * k, 0.0, 0.0, 0.35 * k, 0.0, 0.0, c, 0.45 * k if a < 0.8 else 0.0]
		"drum":                  # the left paw drums its fingers
			if s != "L":
				return P_ZERO
			var k := _smooth(a / 0.3) * (1.0 - _smooth((a - 1.4) / 0.3))
			return [0.08 * k, 0.0, 0.05 * k, 0.0, 0.0, 0.0, -0.15 * k, 0.0, 0.0, 0.0, 0.0]
	return P_ZERO


func _action_len() -> float:
	return float({"claws": 2.4, "shake": 1.0, "stretch": 1.4, "drum": 1.8}.get(_action, 0.0))


## Starts an idle action right away (screenshots and tests).
func play_action(name: String, at: float = 0.0) -> void:
	_action = name
	_action_t = at


# ---------------- frame ----------------

func update(delta: float, walking: bool, sprinting: bool, climbing: bool, swimming: bool, bob: float) -> void:
	if skel == null:
		return
	t += delta
	for s: String in SIDES:
		_strike[s] = float(_strike[s]) + delta
		_jig[s] = maxf(float(_jig[s]) - delta * 3.0, 0.0)
		_through[s] = maxf(float(_through[s]) - delta * 2.0, 0.0)
	_grab += delta
	_walk = move_toward(_walk, 1.0 if walking else 0.0, delta * 5.0)
	_sprint = move_toward(_sprint, 1.0 if sprinting else 0.0, delta * 4.0)
	_climb = move_toward(_climb, 1.0 if climbing else 0.0, delta * 5.0)
	_swim = move_toward(_swim, 1.0 if swimming else 0.0, delta * 3.0)
	_air = move_toward(_air, 1.0 if airborne and not climbing and not swimming else 0.0, delta * 4.0)
	_phase = bob
	# landing spring
	_land_v += (-_land * 120.0 - _land_v * 12.0) * delta
	_land += _land_v * delta
	# idle actions
	var busy := walking or climbing or swimming or airborne or float(_strike["R"]) < 1.0 or float(_strike["L"]) < 1.0 or _grab < 1.0
	if busy:
		_idle_t = 0.0
		if _action != "" and _action != "shake":
			_action = ""
	else:
		_idle_t += delta
	if _action != "":
		_action_t += delta
		if _action_t > _action_len():
			_action = ""
			_idle_t = -_rng.randf_range(3.0, 7.0)
	elif _idle_t > 7.0:
		_action = ["claws", "shake", "stretch", "drum"][_rng.randi() % 4]
		_action_t = 0.0
	for si in 2:
		var s: String = SIDES[si]
		var sx := 1.0 if s == "R" else -1.0
		var ph := float(si) * PI
		var o := float(si) * 1.7
		# breathing and drift, each paw out of step with the other
		var pitch := sin(t * 1.6 + o) * 0.022 + sin(t * 0.37 + o) * 0.015
		var twist := sin(t * 0.9 + o) * 0.03
		var swing := sin(t * 0.53 + o) * 0.012
		var fwd := sin(t * 0.8 + o) * 0.004
		var lift := sin(t * 1.6 + o) * 0.003
		var side := 0.0
		# rest: wrists cocked up so the toes and nails face the view, ready to dig
		var hp := HAND_REST + sin(t * 1.25 + o + 0.6) * 0.035
		var htw := sin(t * 0.7 + o) * 0.04
		var hsw := 0.0
		var curl := 0.2 + sin(t * 0.9 + o) * 0.05
		var spread := 0.04 + sin(t * 0.6 + o) * 0.03
		# walk: a figure of eight, the wrist trailing the arm
		var w := _walk * (1.0 - _climb) * (1.0 - _swim)
		var amp := lerpf(1.0, 1.9, _sprint)
		var wph := _phase + ph
		pitch += sin(wph) * 0.08 * w * amp
		swing += cos(wph) * 0.05 * w * sx * amp
		twist += sin(wph) * 0.07 * w
		lift += absf(cos(wph)) * 0.012 * w * amp
		fwd += sin(wph) * 0.012 * w * amp
		hp += sin(wph - 0.7) * 0.13 * w * amp
		htw += sin(wph - 0.4) * 0.08 * w
		curl += (0.12 + 0.1 * sin(wph - 1.0)) * w + 0.3 * _sprint * w
		# sprint: paws pulled in and pumping
		fwd -= 0.03 * _sprint * w
		pitch -= 0.08 * _sprint * w
		# airborne: paws lift and spread for balance; landing dips them
		pitch += 0.16 * _air - _land * 0.5
		lift += 0.02 * _air - _land * 0.05
		spread += 0.25 * _air
		curl -= 0.15 * _air
		# camera turns: the paws drag behind
		swing += clampf(-look.x * 0.9, -0.12, 0.12)
		pitch += clampf(look.y * 0.8, -0.1, 0.1)
		# climbing: hand over hand
		if _climb > 0.0:
			var c := fposmod(t * 1.25 + float(si) * 0.5, 1.0)
			var reach := _smooth(c / 0.35) if c < 0.35 else 1.0 - _smooth((c - 0.35) / 0.65)
			var grip := 1.0 if c > 0.32 else 0.0
			pitch += (0.18 + reach * 0.28) * _climb
			lift += (0.03 + reach * 0.07) * _climb
			fwd += (0.03 + reach * 0.04) * _climb
			swing += 0.06 * sx * _climb
			hp += (0.2 + reach * 0.35) * _climb
			curl += lerpf(-0.3, 0.95, grip) * _climb
			spread += (1.0 - grip) * 0.3 * _climb
		# swimming: breaststroke
		if _swim > 0.0:
			var sw := fposmod(t * 0.75, 1.0)
			var out := sin(sw * TAU)
			var fwd_k := cos(sw * TAU)
			swing += -out * 0.35 * sx * _swim
			twist += -out * 0.5 * sx * _swim
			fwd += (0.03 + fwd_k * 0.05) * _swim
			pitch += (0.12 + fwd_k * 0.12) * _swim
			hp += -0.2 * _swim
			spread += 0.35 * _swim
			curl -= 0.25 * _swim
		# strike, grab and idle actions on top
		for layer: Array in [_strike_pose(s), _grab_pose(s), _action_pose(s)]:
			pitch += float(layer[0])
			twist += float(layer[1]) * sx
			swing += float(layer[2]) * sx
			fwd += float(layer[3])
			lift += float(layer[4])
			side += float(layer[5]) * sx
			hp += float(layer[6])
			htw += float(layer[7]) * sx
			hsw += float(layer[8]) * sx
			curl += float(layer[9])
			spread += float(layer[10])
		# the other paw braces while one strikes
		var op := _strike_pose(SIDES[1 - si])
		pitch -= float(op[0]) * 0.15
		swing -= float(op[2]) * 0.3 * sx
		fwd -= float(op[3]) * 0.2
		# impact ring-out
		var j: float = _jig[s]
		if j > 0.0:
			pitch += sin(t * 46.0) * 0.05 * j * j
			hp += sin(t * 46.0 + 1.0) * 0.08 * j * j
		_pose(int(_arm[s]), Vector3(pitch, twist, swing), Vector3(side, fwd, lift))
		_pose(int(_hand[s]), Vector3(hp, htw, hsw), Vector3.ZERO)
		var fl: Array = _fing[s]
		for i in 4:
			var b: int = fl[i]
			if b < 0:
				continue
			# each finger has a mind of its own: a slow fidget, plus the idle actions
			var fc := curl + sin(t * (0.9 + i * 0.23) + o + i * 2.1) * 0.06 + sin(t * (2.3 + i * 0.41) + i) * 0.025
			if _action == "drum" and s == "L":
				fc += maxf(sin(_action_t * 14.0 - i * 0.9), 0.0) * 0.7
			if _action == "claws" and s == "R":
				fc += maxf(sin(_action_t * 3.0 - i * 0.6), 0.0) * 0.5
			_pose(b, Vector3(-fc, 0.0, (float(i) - 1.5) * spread * 0.35 * -sx), Vector3.ZERO)


## Applies an offset (euler radians in bone space, translation in bone space) on top of the rest pose.
func _pose(b: int, rot: Vector3, offset: Vector3) -> void:
	var rest: Transform3D = _rest[b]
	var q := rest.basis.get_rotation_quaternion() * Quaternion.from_euler(rot)
	skel.set_bone_pose_rotation(b, q)
	skel.set_bone_pose_position(b, rest.origin + rest.basis * offset)

extends SubViewportContainer
## A small 3D stage behind the title and ending screens, built from the same Blender models.
## mode "title": the riverbank by day, a capybara with a kingfisher, slow orbit.
## mode "ending": night, the warm bath full, friends soaking together.

const HubScript := preload("res://scripts/hub3d.gd")

var mode := "title"
var t := 0.0
var cam: Camera3D
var vp: SubViewport
var guests_arrive: Array[Node3D] = []


func _ready() -> void:
	# screens are plain Controls with no size of their own: take the whole viewport
	position = Vector2.ZERO
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stretch = false
	vp = SubViewport.new()
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_2X if Settings.quality >= 2 else Viewport.MSAA_DISABLED
	if Settings.quality >= 3:
		vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	# same budget as the game view: weak GPUs draw the 3D at a lower resolution, the UI stays sharp
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = [0.5, 0.7, 1.0, 1.0][clampi(Settings.quality, 0, 3)]
	add_child(vp)
	_fit()
	get_viewport().size_changed.connect(_fit)
	var root := Node3D.new()
	vp.add_child(root)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = Settings.quality > 0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	sun.directional_shadow_max_distance = 30.0
	if mode == "ending":
		sm.sky_top_color = Color("0d1230")
		sm.sky_horizon_color = Color("3a2f5a")
		sm.ground_horizon_color = Color("3a2f5a")
		sm.ground_bottom_color = Color("10140c")
		sm.sun_angle_max = 6.0
		env.ambient_light_color = Color(0.35, 0.38, 0.6)
		env.ambient_light_energy = 0.7
		sun.light_color = Color(0.7, 0.75, 1.0)
		sun.light_energy = 0.45
		sun.rotation = Vector3(deg_to_rad(-35.0), deg_to_rad(-140.0), 0.0)
	else:
		sm.sky_top_color = Color("4f8fd6")
		sm.sky_horizon_color = Color("cfe6f2")
		sm.ground_horizon_color = Color("cfe6f2")
		env.ambient_light_color = Color(0.75, 0.78, 0.85)
		env.ambient_light_energy = 0.55
		sun.light_energy = 0.9
		sun.light_color = Color(1.0, 0.95, 0.85)
		sun.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(30.0), 0.0)
	sky.sky_material = sm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 1.6
	we.environment = env
	root.add_child(we)
	root.add_child(sun)
	var hub := Node3D.new()
	hub.set_script(HubScript)
	hub.set("cover_plot", true)
	hub.set("force_stage", 3 if mode == "ending" else 1)
	root.add_child(hub)
	cam = Camera3D.new()
	cam.fov = 60.0
	root.add_child(cam)
	if mode == "ending":
		var glow := OmniLight3D.new()
		glow.position = HubScript.BATH + Vector3(0, 1.2, 0)
		glow.light_color = Color(1.0, 0.75, 0.45)
		glow.light_energy = 2.0
		glow.omni_range = 9.0
		root.add_child(glow)
		var moon := MeshInstance3D.new()
		var mm := SphereMesh.new()
		mm.radius = 3.0
		mm.height = 6.0
		var mmat := StandardMaterial3D.new()
		mmat.albedo_color = Color("f4f0d0")
		mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mm.material = mmat
		moon.mesh = mm
		moon.position = HubScript.BATH + Vector3(30, 40, 70)
		root.add_child(moon)
		# the digger herself walks in last
		var capy := HubScript.model("capybara")
		capy.position = HubScript.BATH + Vector3(-8, 0, -4)
		root.add_child(capy)
		guests_arrive.append(capy)
		# and Bruno right behind her
		var mole := HubScript.model("mole")
		mole.position = HubScript.BATH + Vector3(-9, 0, -5)
		mole.scale = Vector3.ONE * 1.6
		root.add_child(mole)
		guests_arrive.append(mole)
	else:
		var capy := HubScript.model("capybara")
		capy.position = Vector3(7.0, 0.0, 6.0)
		capy.rotation.y = 0.7
		capy.scale = Vector3.ONE * 1.6
		root.add_child(capy)
		var kf := HubScript.model("kingfisher")
		kf.position = Vector3(0, 0.98, 0.45)
		kf.scale = Vector3.ONE * 1.2
		capy.add_child(kf)


## Render the stage at the window's real resolution (the UI canvas is 640x360 and scaled up),
## so the 3D behind the menus is as sharp as the game itself.
func _fit() -> void:
	var canvas := get_viewport().get_visible_rect().size
	var win := Vector2(get_window().size) if get_window() else canvas
	if win.x < 2.0 or canvas.x < 2.0:
		win = canvas
	win = win.min(Vector2(2560, 1440))
	vp.size = Vector2i(win)
	size = win
	scale = canvas / win


func _process(delta: float) -> void:
	t += delta
	if mode == "ending":
		var target := HubScript.BATH + Vector3(0, 0.3, 0)
		var a := 2.4 + t * 0.05
		var dist := lerpf(12.0, 6.5, clampf(t / 8.0, 0.0, 1.0))
		cam.position = target + Vector3(cos(a) * dist, lerpf(5.0, 2.6, clampf(t / 8.0, 0.0, 1.0)), sin(a) * dist)
		cam.look_at(target)
		for gi in guests_arrive.size():
			var g: Node3D = guests_arrive[gi]
			var k := clampf((t - 3.0 - gi * 2.5) / 5.0, 0.0, 1.0)
			var goal := HubScript.BATH + (Vector3(0.2, 0.0, -0.9) if gi == 0 else Vector3(-1.4, 0.32, 1.75))
			g.position = (HubScript.BATH + Vector3(-8 - gi, 0, -4 - gi)).lerp(goal, k)
			g.look_at(HubScript.BATH + Vector3(0, g.position.y, 0) + Vector3(0.01, 0, 0), Vector3.UP, true)
	else:
		var c := Vector3(6.0, 0.8, 7.0)
		var a := -1.2 + sin(t * 0.08) * 0.5
		cam.position = c + Vector3(cos(a) * 7.5, 2.4, sin(a) * 7.5)
		cam.look_at(c + Vector3(-1.5, 0.3, 0))

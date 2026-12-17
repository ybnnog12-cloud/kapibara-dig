extends Node
## Paw animation check: godot --path . -- --paws=/folder
## Freezes the procedural rig at several strike phases and saves screenshots.

var main: Node
var out_dir := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveManager.save_dir = "user://look_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out_dir.path_join(n + ".png"))


func _run() -> void:
	await _wait(1.0)
	main.start_slot(1, true)
	main.close_overlay()
	await _wait(2.0)
	var w: Node3D = main.world
	var pl: Node3D = w.player
	pl.position = Vector3(8.5, 0.4, 8.5)
	pl.rotation.y = 0.0
	pl.pitch = -0.5
	pl.camera.rotation.x = -0.5
	main.hud.visible = false
	var rig: PawsRig = pl.rig
	if rig == null:
		printerr("PAWS: no rig")
		get_tree().quit()
		return
	pl.controls_enabled = false
	await _wait(0.6)
	await shot("p0_idle")
	for ph: float in [0.06, 0.11, 0.15, 0.2, 0.27]:
		rig._strike["R"] = ph
		rig._strike["L"] = 9.0
		rig._hard["R"] = false
		pl.set_process(false)
		pl.set_physics_process(false)
		rig.t = 0.0
		rig.update(0.0, false, false, false, false, 0.0)
		await shot("p1_strike_%03d" % int(ph * 100))
	rig._strike["R"] = 9.0
	rig._grab = 9.0
	for ph: float in [0.12, 0.3, 0.5]:
		rig._grab = ph
		rig._grab_side = "R"
		rig.update(0.0, false, false, false, false, 0.0)
		await shot("p2_grab_%02d" % int(ph * 100))
	rig._grab = 9.0
	for ph: float in [0.06, 0.13, 0.25]:
		rig._strike["R"] = ph
		rig._strike["L"] = ph
		rig._heavy["R"] = true
		rig._heavy["L"] = true
		rig.update(0.0, false, false, false, false, 0.0)
		await shot("p4_slam_%02d" % int(ph * 100))
	rig._strike["R"] = 9.0
	rig._strike["L"] = 9.0
	for act: String in ["claws", "shake", "stretch", "drum"]:
		rig.play_action(act, 1.0 if act != "shake" else 0.3)
		rig.update(0.0, false, false, false, false, 0.0)
		await shot("p5_" + act)
	rig.play_action("", 0.0)
	rig._climb = 1.0
	rig.t = 0.1
	rig.update(0.0, false, false, true, false, 0.0)
	await shot("p3_climb_a")
	rig.t = 0.5
	rig.update(0.0, false, false, true, false, 0.0)
	await shot("p3_climb_b")
	rig._climb = 0.0
	rig._walk = 1.0
	rig.update(0.0, true, false, false, false, 1.2)
	await shot("p6_walk")
	get_tree().quit()

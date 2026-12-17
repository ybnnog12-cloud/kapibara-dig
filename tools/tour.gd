extends Node
## Scripted play-through that saves screenshots, for checking the game visually.
## Run:  godot --path . -- --shots=/some/folder
## Uses its own save folder so real saves are never touched.

var main: Node
var out_dir := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveManager.save_dir = "user://tour_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png(out_dir.path_join(n + ".png"))
	print("shot ", n, " fps ", Engine.get_frames_per_second())


func _hold(actions: Array, seconds: float) -> void:
	for a: StringName in actions:
		Input.action_press(a)
	await _wait(seconds)
	for a: StringName in actions:
		Input.action_release(a)


func _carve(w: Node3D, x0: int, x1: int, r0: int, r1: int, z0: int, z1: int) -> void:
	var g: VoxelGrid = w.grid
	for r in range(r0, r1 + 1):
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				g.cells[g.idx_of(x, r, z)] = 0


func _face(w: Node3D, pos: Vector3, target: Vector3, pitch: float) -> void:
	var pl: Node3D = w.player
	pl.position = pos
	pl.vel = Vector3.ZERO
	var d := target - pos
	pl.rotation.y = atan2(-d.x, -d.z)
	pl.pitch = pitch
	pl.camera.rotation.x = pitch


func _run() -> void:
	await _wait(7.0)
	await shot("01_title")
	main.show_slots()
	await _wait(0.4)
	await shot("02_slots")
	main.start_slot(1, true)
	main.open_overlay("intro")
	await _wait(2.5)
	await shot("02b_intro")
	main.close_overlay()
	await _wait(2.0)
	await shot("03_surface")
	var w: Node3D = main.world
	# walk to the plot and dig straight down
	_face(w, Vector3(8.5, 0.4, 8.5), Vector3(8.5, 0.4, 20), -1.25)
	await _hold([&"dig"], 4.0)
	_face(w, w.player.position, w.player.position + Vector3(1, 0, 0.3), -0.35)
	await _hold([&"dig"], 1.2)
	await _wait(0.3)
	await shot("04_digging")
	# skip ahead: rich, deeper, with friends
	GameState.add_yuzu(20000)
	for k: StringName in [&"dig", &"dig", &"dig", &"bag", &"bag", &"light", &"light", &"stamina", &"rope"]:
		GameState.buy_upgrade(k)
	for id: StringName in [&"round_pebble", &"snail_shell", &"clay_shard", &"amber_bead", &"quartz"]:
		GameState.add_find(id)
	GameState.update_depth(130)
	GameState.recruit(&"kingfisher")
	GameState.recruit(&"orange_monkey")
	GameState.recruit(&"turtle")
	main.world.send_player_home()
	_face(w, Vector3(3.0, 0.4, 2.0), Vector3(-5, 0.8, 7.5), -0.08)
	await _wait(1.0)
	await shot("05_surface_friends")
	main.open_overlay("stall")
	await _wait(0.4)
	await shot("06_stall")
	main.close_overlay()
	main.open_overlay("perch")
	await _wait(0.4)
	await shot("07_perch")
	main.close_overlay()
	main.open_overlay("journal")
	await _wait(0.4)
	await shot("08_journal")
	GameState.open_chest(0)
	GameState.open_chest(1)
	var jn: Node = main.overlay
	jn._tab = 2
	jn.build()
	await _wait(0.3)
	await shot("08b_achievements")
	jn._tab = 1
	jn.build()
	await _wait(0.3)
	await shot("08c_notes")
	main.close_overlay()
	main.open_overlay("pause")
	await _wait(0.3)
	await shot("09_pause")
	main.open_overlay("settings")
	await _wait(0.3)
	await shot("10_settings")
	main.close_all_overlays()
	get_tree().paused = false
	# go deep into the gravel layer and dig around
	_carve(w, 7, 9, 0, 140, 7, 9)
	_carve(w, 4, 11, 136, 140, 4, 11)
	_face(w, Vector3(8.5, -140.6, 8.5), Vector3(14, -140.6, 6), -0.2)
	w.remesh_all()
	await _wait(0.8)
	await _hold([&"dig"], 2.0)
	await _wait(0.5)
	await shot("11_deep_gravel")
	# a hidden burrow with its chest, seen with keen whiskers
	GameState.upgrades[&"whiskers"] = 2
	var ch: Vector3i = w.grid.chambers[6]
	var cpos := Vector3(ch.x + 1.0, -ch.y - 1.0, ch.z + 1.0)
	_face(w, cpos + Vector3(1.2, 0.36, 1.4), cpos, -0.35)
	w.remesh_all()
	await _wait(1.0)
	await shot("11b_burrow_chest")
	w._interact_kind = "chest"
	w.try_interact()
	await _wait(1.2)
	await shot("11c_chest_open")
	# an underground pool with water
	_carve(w, 7, 9, 140, 266, 7, 9)
	_carve(w, 2, 13, 262, 270, 2, 13)
	var g: VoxelGrid = w.grid
	for z in range(6, 13):
		for x in range(6, 13):
			g.water[g.idx_of(x, 270, z)] = 1
			g.water[g.idx_of(x, 269, z)] = 1
	_face(w, Vector3(2.6, -270.6, 3.0), Vector3(10, -271, 9), -0.15)
	w.remesh_all()
	await _wait(2.0)
	await shot("12_river_water")
	main.on_upgrade_bought()
	main._on_spring()
	await _wait(12.5)
	await shot("13_ending")
	main.finish_ending()
	for d: Dictionary in Content.DECOR:
		GameState.add_yuzu(int(d["cost"]))
		GameState.buy_decor(d["id"])
	_face(w, Vector3(14.0, 0.4, 2.0), Vector3(22, 0.2, 8), -0.12)
	await _wait(1.5)
	await shot("14_spa_open")
	GameState.amber = 0
	main.open_overlay("season")
	await _wait(0.5)
	await shot("15_workshop")
	main.next_season()
	await _wait(0.6)
	await shot("16_workshop_spring")
	main.close_overlay()
	await _wait(2.5)
	await shot("17_spring_surface")
	main.save_and_quit_to_title()
	await _wait(0.5)
	get_tree().quit()

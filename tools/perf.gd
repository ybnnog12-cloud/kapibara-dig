extends Node
## Frame-rate probe: godot --path . -- --perf
## Starts a throwaway game and prints average FPS in a few situations and settings.

var main: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	SaveManager.save_dir = "user://perf_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	_run()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _measure(label: String) -> void:
	await _wait(1.0)
	var frames := 0
	var t0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < 3000000:
		await get_tree().process_frame
		frames += 1
	print("PERF %-28s %.1f fps  process %.1f ms  physics %.1f ms  draws %d  objects %d  prims %dk" % [label, frames / ((Time.get_ticks_usec() - t0) / 1e6),
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME), Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await _wait(1.0)
	main.start_slot(1, true)
	await _wait(2.0)
	var w: Node3D = main.world
	var vp := get_viewport()
	var tb := Time.get_ticks_usec()
	for i in 10:
		w._build_chunk(Vector3i(i % 2, 1 + i / 4, (i / 2) % 2))
	print("PERF chunk build avg %.1f ms" % ((Time.get_ticks_usec() - tb) / 10000.0))
	await _measure("warmup")
	var qs := [1, 2, 0, 1]
	if Settings.advanced_engine():
		qs = [3, 1]
	for q in qs:
		Settings.quality = q
		w.apply_quality()
		await _measure("surface quality %d" % q)
	w.player.position = Vector3(8.5, -20.6, 8.5)
	for x in range(6, 11):
		for z in range(6, 11):
			for r in range(0, 22):
				w.grid.cells[w.grid.idx_of(x, r, z)] = 0
	w.remesh_all()
	await _wait(2.0)
	await _measure("underground quality 1")
	Settings.quality = 2
	w.apply_quality()
	await _measure("underground quality 2")
	Settings.quality = 1
	w.apply_quality()
	w.screen_fx.visible = false
	await _measure("underground no screenfx")
	w.screen_fx.visible = true
	w.env.fog_enabled = false
	await _measure("underground no fog")
	w.env.fog_enabled = true
	w.dust.visible = false
	await _measure("underground no dust")
	main.hud.visible = false
	await _measure("underground no hud")
	Settings.quality = 1
	get_tree().quit()

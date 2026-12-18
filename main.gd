extends Node
## Top-level flow: title → slots → game (world + HUD + overlays) → ending.

const WorldScript := preload("res://scripts/world3d.gd")
const TitleScript := preload("res://ui/title.gd")
const SlotsScript := preload("res://ui/slots.gd")
const SettingsScript := preload("res://ui/settings_menu.gd")
const HudScript := preload("res://ui/hud.gd")
const StallScript := preload("res://ui/stall.gd")
const PerchScript := preload("res://ui/perch.gd")
const JournalScript := preload("res://ui/journal.gd")
const PauseScript := preload("res://ui/pause.gd")
const EndingScript := preload("res://ui/ending.gd")
const IntroScript := preload("res://ui/intro.gd")
const SeasonScript := preload("res://ui/season.gd")
const OnlineScript := preload("res://ui/online.gd")
const TourScript := preload("res://tools/tour.gd")

const AUTOSAVE_EVERY := 300.0

var ui: CanvasLayer
var screen: Control
var overlay: Control
var overlay_kind := ""
var overlay_stack: Array[String] = []
var hud: Control
var world: Node3D
var _autosave_t := 0.0
var _tut_t := 0.0
var net_plan: Dictionary = {}      # {"mode": "host"|"join", "ip": ...} chosen on the online screen
var title_message := ""            # shown once on the next title/online screen (e.g. "the host left")


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().set_auto_accept_quit(false)
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	Events.surfaced.connect(_on_surfaced)
	Events.language_changed.connect(_on_language)
	Net.joined.connect(_on_net_joined)
	Net.join_failed.connect(_on_net_failed)
	Net.session_ended.connect(_on_net_ended)
	if Settings.first_run_engine():
		return
	show_title()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--quality="):
			Settings.quality = int(a.substr(10))
			Settings.quality_auto = false
		if a.begins_with("--look="):
			var look := Node.new()
			look.set_script(load("res://tools/look.gd"))
			look.set("main", self)
			look.set("out_dir", a.substr(7))
			add_child(look)
		if a.begins_with("--clip="):
			var cs := Node.new()
			cs.set_script(load("res://tools/clipshots.gd"))
			cs.set("main", self)
			cs.set("out_dir", a.substr(7))
			add_child(cs)
		if a.begins_with("--paws="):
			var ps := Node.new()
			ps.set_script(load("res://tools/pawshots.gd"))
			ps.set("main", self)
			ps.set("out_dir", a.substr(7))
			add_child(ps)
		if a.begins_with("--nettest="):
			var nt := Node.new()
			nt.set_script(load("res://tools/nettest.gd"))
			nt.set("main", self)
			nt.set("role", a.substr(10))
			add_child(nt)
		if a == "--meshbench":
			var mb := Node.new()
			mb.set_script(load("res://tools/meshbench.gd"))
			add_child(mb)
		if a == "--perf":
			var perf := Node.new()
			perf.set_script(load("res://tools/perf.gd"))
			perf.set("main", self)
			add_child(perf)
		if a.begins_with("--shots="):
			var tour := Node.new()
			tour.set_script(TourScript)
			tour.set("main", self)
			tour.set("out_dir", a.substr(8))
			add_child(tour)


func _make(script: Script) -> Control:
	var c := Control.new()
	c.set_script(script)
	c.set("main", self)
	return c


func _set_screen(c: Control) -> void:
	if screen:
		screen.queue_free()
	screen = c
	if c:
		ui.add_child(c)


# ---------------- screens ----------------

func show_title() -> void:
	_end_game()
	_set_screen(_make(TitleScript))
	Audio.play_music(-1)


func show_slots() -> void:
	_set_screen(_make(SlotsScript))


func show_online() -> void:
	net_plan = {}
	_set_screen(_make(OnlineScript))


## The online screen picked host or join: next the player picks which capybara (save) to bring.
func plan_online(plan: Dictionary) -> void:
	net_plan = plan
	var sl := _make(SlotsScript)
	sl.set("online", true)
	_set_screen(sl)


func show_settings(back: Callable) -> void:
	var s := _make(SettingsScript)
	s.set("on_back", back)
	_set_screen(s)


func quit_game() -> void:
	if GameState.playing:
		_save()
	get_tree().quit()


func start_slot(s: int, new_game: bool) -> void:
	if new_game:
		SaveManager.delete_slot(s)
		var rng := RandomNumberGenerator.new()
		rng.randomize()
		GameState.new_game(s, rng.randi_range(1, 2000000000))
	elif not SaveManager.load_slot(s):
		show_slots()
		return
	if net_plan.get("mode", "") == "join":
		var ip := str(net_plan.get("ip", "127.0.0.1"))
		var err := Net.join_game(ip, int(net_plan.get("port", Net.PORT)))
		if err != OK:
			_on_net_failed("NET_ERR_CONNECT")
			return
		var wait := _make(OnlineScript)
		wait.set("connecting", ip)
		_set_screen(wait)
		return
	_start_world()
	if net_plan.get("mode", "") == "host":
		host_current()
	if new_game and OS.get_cmdline_user_args().is_empty():
		open_overlay("intro")


## Opens the running game to other players. Returns OK or the ENet error.
func host_current() -> Error:
	var err := Net.host_game(int(net_plan.get("port", Net.PORT)))
	if err == OK:
		var ips := Net.local_addresses()
		Events.toast.emit(tr("NET_HOSTING") % [", ".join(ips) if not ips.is_empty() else "127.0.0.1", Net.port], 2)
	else:
		Events.toast.emit(tr("NET_ERR_PORT") % Net.port, 1)
	return err


func _on_net_joined(snap: Dictionary) -> void:
	GameState.enter_guest(snap)
	_start_world()
	Events.toast.emit(tr("NET_WELCOME") % Net.name_of(1), 2)


func _on_net_failed(reason: String) -> void:
	title_message = tr(reason)
	if GameState.playing:
		_end_game()
	show_online()


func _on_net_ended(reason: String) -> void:
	title_message = tr(reason)
	if GameState.playing:
		_save()
	show_online()


func _start_world() -> void:
	_set_screen(null)
	var grid := VoxelGrid.new(GameState.world_seed)
	grid.apply_diff(GameState.world_diff, GameState.world_water)
	world = Node3D.new()
	world.set_script(WorldScript)
	add_child(world)
	move_child(world, 0)
	world.setup(grid)
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	hud = Control.new()
	hud.set_script(HudScript)
	hud.set("world", world)
	ui.add_child(hud)
	world.prompt_changed.connect(hud.set_prompt)
	world.interact.connect(_on_interact)
	GameState.playing = true
	get_tree().paused = false
	_autosave_t = 0.0
	if GameState.finished:
		GameState.bath_stage = 3
	_update_tutorial()
	_update_mouse()


## The mouse is captured while walking around, and free whenever a menu is open.
func _update_mouse() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var want := Input.MOUSE_MODE_CAPTURED if GameState.playing and overlay == null and world != null else Input.MOUSE_MODE_VISIBLE
	if Input.mouse_mode != want:
		Input.mouse_mode = want


func _end_game() -> void:
	close_all_overlays()
	Net.leave()
	GameState.leave_guest()
	if world:
		world.queue_free()
		world = null
	if hud:
		hud.queue_free()
		hud = null
	GameState.playing = false
	get_tree().paused = false
	_update_mouse()


func _save() -> void:
	if world:
		world.capture_save()
	SaveManager.save_current()


func save_and_quit_to_title() -> void:
	_save()
	show_title()


# ---------------- overlays ----------------

func open_overlay(kind: String) -> void:
	if overlay:
		overlay_stack.append(overlay_kind)
		overlay.queue_free()
		overlay = null
	var o: Control
	match kind:
		"stall": o = _make(StallScript)
		"perch": o = _make(PerchScript)
		"journal": o = _make(JournalScript)
		"pause": o = _make(PauseScript)
		"ending": o = _make(EndingScript)
		"intro": o = _make(IntroScript)
		"season": o = _make(SeasonScript)
		"settings":
			o = _make(SettingsScript)
			o.set("on_back", close_overlay)
			o.set("_overlay", true)
	overlay = o
	overlay_kind = kind
	if hud:
		hud.visible = kind != "ending" and kind != "intro"
	ui.add_child(o)
	# online the world keeps running for everyone else: only this player's controls stop
	get_tree().paused = not Net.online()
	if world and world.player:
		world.player.controls_enabled = false
	if hud:
		hud.set_prompt("")
	_update_mouse()


func close_overlay() -> void:
	if overlay:
		overlay.queue_free()
		overlay = null
	overlay_kind = ""
	if not overlay_stack.is_empty():
		var prev: String = overlay_stack.pop_back()
		open_overlay(prev)
		return
	get_tree().paused = false
	if hud:
		hud.visible = true
	if world:
		world._emit_prompt()
		if world.player:
			world.player.controls_enabled = true
	_update_mouse()


func close_all_overlays() -> void:
	overlay_stack.clear()
	if overlay:
		overlay.queue_free()
		overlay = null
	overlay_kind = ""
	_update_mouse()


func _input(event: InputEvent) -> void:
	if not GameState.playing:
		return
	# clicking back into the window re-captures the mouse
	if event is InputEventMouseButton and event.is_pressed() and overlay == null and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		_update_mouse()
	if not event.is_pressed() or event.is_echo():
		return
	if overlay:
		var close := false
		if event.is_action_pressed(&"pause"):
			close = overlay_kind != "ending"
		elif event.is_action_pressed(&"journal") and overlay_kind == "journal":
			close = true
		elif event.is_action_pressed(&"interact") and (overlay_kind == "stall" or overlay_kind == "perch"):
			close = true
		if close:
			get_viewport().set_input_as_handled()
			close_overlay()
		return
	if hud and hud.chat_open():
		return
	if Net.online() and hud and event is InputEventKey and (event.keycode == KEY_T or event.keycode == KEY_ENTER):
		get_viewport().set_input_as_handled()
		hud.open_chat()
		return
	if event.is_action_pressed(&"interact") and hud and world and world._interact_kind == "" and hud.advance_dialogue():
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"pause"):
		get_viewport().set_input_as_handled()
		open_overlay("pause")
	elif event.is_action_pressed(&"journal"):
		get_viewport().set_input_as_handled()
		open_overlay("journal")


# ---------------- game events ----------------

func _on_interact(kind: String) -> void:
	match kind:
		"stall", "perch":
			open_overlay(kind)
		"bath":
			if GameState.finished or GameState.season > 0 or GameState.amber > 0:
				open_overlay("season")
			else:
				Events.toast.emit(tr("BATH_%d" % GameState.bath_stage), 0)
		"spring":
			_on_spring()


func _on_spring() -> void:
	GameState.finished = true
	GameState.bath_stage = 3
	_save()
	open_overlay("ending")


## The flood of the spring refills the tunnel: a new season on a fresh, harder world.
func next_season() -> void:
	if Net.online():
		Events.toast.emit(tr("NET_NO_SEASON"), 1)
		return
	close_all_overlays()
	GameState.start_season()
	if world:
		world.free()
		world = null
	if hud:
		hud.free()
		hud = null
	_start_world()
	_save()
	Audio.play("rare")
	open_overlay("season")


func finish_ending() -> void:
	close_all_overlays()
	if hud:
		hud.visible = true
	get_tree().paused = false
	if world:
		world.send_player_home()
	GameState.refill()
	_save()
	Audio.play_music(-1)


func on_upgrade_bought() -> void:
	GameState.tutorial["bought"] = true
	_update_tutorial()


func _on_surfaced() -> void:
	GameState.tutorial["climbed"] = true
	_update_tutorial()
	_save()
	Events.toast.emit(tr("TOAST_SAVED"), 0)


func _on_language() -> void:
	if world:
		world._emit_prompt()
	_update_tutorial()


func _update_tutorial() -> void:
	if not GameState.playing or hud == null:
		return
	var t := GameState.tutorial
	var hint := ""
	if not t.get("dug", false):
		if GameState.depth_record >= 3:
			t["dug"] = true
		else:
			hint = tr("TUT_1") % [Settings.key_name(&"move_forward"), Settings.key_name(&"move_left"), Settings.key_name(&"move_back"), Settings.key_name(&"move_right"), Settings.key_name(&"dig")]
	if hint == "" and t.get("dug", false) and not t.get("climbed", false):
		hint = tr("TUT_2") % Settings.key_name(&"up")
	if hint == "" and t.get("climbed", false) and not t.get("bought", false):
		hint = tr("TUT_3") % Settings.key_name(&"interact")
	hud.set_hint(hint)


func _process(delta: float) -> void:
	if not GameState.playing or get_tree().paused:
		return
	_autosave_t += delta
	if _autosave_t >= AUTOSAVE_EVERY:
		_autosave_t = 0.0
		_save()
	_tut_t += delta
	if _tut_t > 0.5:
		_tut_t = 0.0
		_update_tutorial()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_update_mouse()
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and GameState.playing and overlay == null and world \
			and OS.get_cmdline_user_args().is_empty() and not Net.online():
		open_overlay("pause")
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if GameState.playing:
			_save()
		get_tree().quit()

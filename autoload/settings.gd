extends Node
## Player settings: audio, window, language and key bindings. Stored in user://settings.cfg

const PATH := "user://settings.cfg"
const ACTIONS: Array[StringName] = [&"move_forward", &"move_back", &"move_left", &"move_right", &"up", &"down", &"sprint", &"dig", &"interact", &"plug", &"rope", &"journal", &"pause"]

const DEFAULT_KEYS := {
	&"move_forward": [KEY_W, KEY_UP],
	&"move_back": [KEY_S, KEY_DOWN],
	&"move_left": [KEY_A, KEY_LEFT],
	&"move_right": [KEY_D, KEY_RIGHT],
	&"up": [KEY_SPACE],
	&"down": [KEY_C, KEY_CTRL],
	&"sprint": [KEY_SHIFT],
	&"dig": [KEY_J],
	&"interact": [KEY_E],
	&"plug": [KEY_F],
	&"rope": [KEY_R],
	&"journal": [KEY_TAB],
	&"pause": [KEY_ESCAPE, KEY_P],
}
const MOUSE_BUTTONS := {
	&"dig": [MOUSE_BUTTON_LEFT],
	&"plug": [MOUSE_BUTTON_RIGHT],
}
const PAD_BUTTONS := {
	&"move_forward": [JOY_BUTTON_DPAD_UP],
	&"move_back": [JOY_BUTTON_DPAD_DOWN],
	&"move_left": [JOY_BUTTON_DPAD_LEFT],
	&"move_right": [JOY_BUTTON_DPAD_RIGHT],
	&"up": [JOY_BUTTON_A],
	&"down": [JOY_BUTTON_RIGHT_STICK],
	&"sprint": [JOY_BUTTON_LEFT_STICK],
	&"dig": [JOY_BUTTON_X, JOY_BUTTON_RIGHT_SHOULDER],
	&"interact": [JOY_BUTTON_Y],
	&"plug": [JOY_BUTTON_B],
	&"rope": [JOY_BUTTON_LEFT_SHOULDER],
	&"journal": [JOY_BUTTON_BACK],
	&"pause": [JOY_BUTTON_START],
}

var master := 0.8
var music := 0.6
var sfx := 0.8
var fullscreen := false
var sensitivity := 0.35
var invert_y := false
var quality := 1          # 0 low, 1 medium, 2 high, 3 ultra (advanced Vulkan engine)
var quality_auto := true  # until the player picks one, the game may lower it once on slow machines
var language := ""
const FPS_CHOICES := [30, 60, 100, 120, 240, 0]   # 0 = unlimited
var fps_limit := 60
var show_fps := false
var binds: Dictionary = {}   # action -> primary keycode (rebindable)
var player_name := ""     # shown to other players online
var last_ip := "127.0.0.1"


func _ready() -> void:
	_load()
	if language == "":
		language = "es" if OS.get_locale_language() == "es" else "en"
	if player_name == "":
		player_name = "Capi%03d" % (randi() % 1000)
	apply_all()


func apply_all() -> void:
	_build_input_map()
	apply_language()
	apply_window()
	apply_fps()
	apply_audio()


func apply_language() -> void:
	TranslationServer.set_locale(language)
	if has_node("/root/Events"):
		Events.language_changed.emit()


func apply_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	elif DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


## Frame cap: vsync off so the game can run above the screen's refresh rate, Engine.max_fps does the cap.
func apply_fps() -> void:
	Engine.max_fps = fps_limit
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func apply_audio() -> void:
	if has_node("/root/Audio"):
		Audio.apply_volumes()


func key_for(action: StringName) -> int:
	if binds.has(action):
		return int(binds[action])
	return int((DEFAULT_KEYS[action] as Array)[0])


func key_name(action: StringName) -> String:
	if action == &"dig":
		return TranslationServer.translate("KEY_MOUSE_LEFT") + " / " + OS.get_keycode_string(key_for(action))
	if action == &"plug":
		return TranslationServer.translate("KEY_MOUSE_RIGHT") + " / " + OS.get_keycode_string(key_for(action))
	return OS.get_keycode_string(key_for(action))


func rebind(action: StringName, keycode: int) -> void:
	# a key can only do one thing: clear it from other actions first
	for a: StringName in ACTIONS:
		if a != action and key_for(a) == keycode:
			binds[a] = (DEFAULT_KEYS[a] as Array)[0] if int((DEFAULT_KEYS[a] as Array)[0]) != keycode else KEY_NONE
	binds[action] = keycode
	_build_input_map()
	save()


func reset_binds() -> void:
	binds.clear()
	_build_input_map()
	save()


func _build_input_map() -> void:
	for a: StringName in ACTIONS:
		if InputMap.has_action(a):
			InputMap.action_erase_events(a)
		else:
			InputMap.add_action(a, 0.4)
		var keys: Array = (DEFAULT_KEYS[a] as Array).duplicate()
		keys[0] = key_for(a)
		for k: int in keys:
			if k == KEY_NONE:
				continue
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
		for mb: int in MOUSE_BUTTONS.get(a, []):
			var me := InputEventMouseButton.new()
			me.button_index = mb
			InputMap.action_add_event(a, me)
		for b: int in PAD_BUTTONS[a]:
			var jb := InputEventJoypadButton.new()
			jb.button_index = b
			InputMap.action_add_event(a, jb)
	_add_axis(&"move_left", JOY_AXIS_LEFT_X, -1.0)
	_add_axis(&"move_right", JOY_AXIS_LEFT_X, 1.0)
	_add_axis(&"move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_add_axis(&"move_back", JOY_AXIS_LEFT_Y, 1.0)
	_add_axis(&"dig", JOY_AXIS_TRIGGER_RIGHT, 1.0)


func _add_axis(action: StringName, axis: int, dir: float) -> void:
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = dir
	InputMap.action_add_event(action, ev)


func save() -> void:
	var cf := ConfigFile.new()
	cf.set_value("audio", "master", master)
	cf.set_value("audio", "music", music)
	cf.set_value("audio", "sfx", sfx)
	cf.set_value("video", "fullscreen", fullscreen)
	cf.set_value("input", "sensitivity", sensitivity)
	cf.set_value("input", "invert_y", invert_y)
	cf.set_value("video", "quality", quality)
	cf.set_value("video", "quality_auto", quality_auto)
	cf.set_value("video", "fps_limit", fps_limit)
	cf.set_value("video", "show_fps", show_fps)
	cf.set_value("general", "language", language)
	cf.set_value("net", "name", player_name)
	cf.set_value("net", "last_ip", last_ip)
	for a: StringName in binds:
		cf.set_value("binds", String(a), int(binds[a]))
	cf.save(PATH)


func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	master = clampf(float(cf.get_value("audio", "master", master)), 0.0, 1.0)
	music = clampf(float(cf.get_value("audio", "music", music)), 0.0, 1.0)
	sfx = clampf(float(cf.get_value("audio", "sfx", sfx)), 0.0, 1.0)
	fullscreen = bool(cf.get_value("video", "fullscreen", fullscreen))
	sensitivity = clampf(float(cf.get_value("input", "sensitivity", sensitivity)), 0.05, 1.0)
	invert_y = bool(cf.get_value("input", "invert_y", invert_y))
	quality = clampi(int(cf.get_value("video", "quality", quality)), 0, 3)
	quality_auto = bool(cf.get_value("video", "quality_auto", quality_auto))
	fps_limit = int(cf.get_value("video", "fps_limit", fps_limit))
	if fps_limit not in FPS_CHOICES:
		fps_limit = 60
	show_fps = bool(cf.get_value("video", "show_fps", show_fps))
	language = str(cf.get_value("general", "language", ""))
	player_name = str(cf.get_value("net", "name", "")).strip_edges().left(16)
	last_ip = str(cf.get_value("net", "last_ip", last_ip)).strip_edges().left(64)
	if language not in ["es", "en"]:
		language = ""
	if cf.has_section("binds"):
		for k: String in cf.get_section_keys("binds"):
			if StringName(k) in ACTIONS:
				binds[StringName(k)] = int(cf.get_value("binds", k))


## The renderer this quality needs: Ultra runs on Forward+ (Vulkan), the rest on Compatibility (OpenGL).
static func renderer_for(q: int) -> String:
	return "forward_plus" if q >= 3 else "gl_compatibility"


static func advanced_engine() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"


func _override_path() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("override.cfg")
	return ProjectSettings.globalize_path("res://override.cfg")


## Writes override.cfg so the next start uses the right renderer. True if a restart is needed.
func set_renderer_for(q: int) -> bool:
	var want := renderer_for(q)
	var path := _override_path()
	if want == "gl_compatibility":
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)
	else:
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string("[rendering]\n\nrenderer/rendering_method=\"forward_plus\"\n")
	return RenderingServer.get_current_rendering_method() != want


func restart() -> void:
	OS.set_restart_on_exit(true, OS.get_cmdline_user_args())
	get_tree().quit()

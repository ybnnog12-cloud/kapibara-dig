extends Control
## S03 Settings: volumes, fullscreen, language and key rebinding.

var main: Node
var on_back: Callable
var _waiting: StringName = &""
var _overlay := false


var _restart_note: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	if not _overlay:
		var bg := ColorRect.new()
		bg.color = Color("1e1510")
		bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
	var v := UiKit.modal(self, Vector2(470, 330))
	v.add_child(UiKit.label(tr("SET_TITLE"), 16, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(450, 260)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var body := UiKit.vbox(5)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)
	body.add_child(_slider(tr("SET_MASTER"), Settings.master, func(x: float) -> void: Settings.master = x))
	body.add_child(_slider(tr("SET_MUSIC"), Settings.music, func(x: float) -> void: Settings.music = x))
	body.add_child(_slider(tr("SET_SFX"), Settings.sfx, func(x: float) -> void: Settings.sfx = x))
	var fs := CheckButton.new()
	fs.text = tr("SET_FULLSCREEN")
	fs.button_pressed = Settings.fullscreen
	fs.toggled.connect(func(on: bool) -> void:
		Settings.fullscreen = on
		Settings.apply_window()
		Settings.save())
	body.add_child(fs)
	var lang := UiKit.hbox(6)
	lang.add_child(UiKit.label(tr("SET_LANGUAGE"), 11))
	lang.add_child(UiKit.spacer())
	for code: String in ["es", "en"]:
		var b := UiKit.button("Español" if code == "es" else "English", func() -> void:
			Settings.language = code
			Settings.save()
			Settings.apply_language()
			build())
		b.disabled = Settings.language == code
		lang.add_child(b)
	body.add_child(lang)
	var qrow := UiKit.hbox(4)
	qrow.add_child(UiKit.label(tr("SET_QUALITY"), 11))
	qrow.add_child(UiKit.spacer())
	for q in 4:
		var qb := UiKit.button(tr(["SET_Q_LOW", "SET_Q_MED", "SET_Q_HIGH", "SET_Q_ULTRA"][q]), func() -> void:
			Settings.quality = q
			Settings.quality_auto = false
			Settings.save()
			Events.quality_changed.emit()
			if Settings.set_renderer_for(q):
				_restart_note.visible = true
			build(), 10)
		qb.name = "Quality%d" % q
		qb.disabled = Settings.quality == q
		qrow.add_child(qb)
	body.add_child(qrow)
	_restart_note = UiKit.button(tr("SET_RESTART"), func() -> void: Settings.restart(), 9)
	_restart_note.visible = Settings.renderer_for(Settings.quality) != RenderingServer.get_current_rendering_method()
	body.add_child(_restart_note)
	# frame cap
	var frow := UiKit.hbox(3)
	frow.add_child(UiKit.label(tr("SET_FPS"), 11))
	frow.add_child(UiKit.spacer())
	for f: int in [30, 60, 100, 120, 240, 0]:
		var fb := UiKit.button(str(f) if f > 0 else tr("SET_FPS_UNLIMITED"), func() -> void:
			Settings.fps_limit = f
			Settings.apply_fps()
			Settings.save()
			build(), 10)
		fb.name = "Fps%d" % f
		fb.disabled = Settings.fps_limit == f
		frow.add_child(fb)
	body.add_child(frow)
	var sf := CheckButton.new()
	sf.text = tr("SET_SHOW_FPS")
	sf.button_pressed = Settings.show_fps
	sf.toggled.connect(func(on: bool) -> void:
		Settings.show_fps = on
		Settings.save())
	body.add_child(sf)
	body.add_child(UiKit.label(tr("SET_CONTROLS"), 13, UiKit.GOLD))
	body.add_child(_slider(tr("SET_SENS"), Settings.sensitivity, func(x: float) -> void: Settings.sensitivity = maxf(x, 0.05)))
	var inv := CheckButton.new()
	inv.text = tr("SET_INVERT")
	inv.button_pressed = Settings.invert_y
	var on_inv := func(on: bool) -> void:
		Settings.invert_y = on
		Settings.save()
	inv.toggled.connect(on_inv)
	body.add_child(inv)
	for a: StringName in Settings.ACTIONS:
		var row := UiKit.hbox(6)
		row.add_child(UiKit.label(tr("ACTION_" + String(a)), 10))
		row.add_child(UiKit.spacer())
		var txt := tr("SET_PRESS_KEY") if _waiting == a else Settings.key_name(a)
		var start_wait := func() -> void:
			_waiting = a
			build()
		var kb := UiKit.button(txt, start_wait, 10)
		kb.custom_minimum_size.x = 110
		row.add_child(kb)
		body.add_child(row)
	body.add_child(UiKit.wrap(tr("SET_GAMEPAD"), 9, UiKit.MUTED, 420))
	var reset := func() -> void:
		Settings.reset_binds()
		build()
	body.add_child(UiKit.button(tr("SET_RESET"), reset, 10))
	v.add_child(UiKit.button(tr("BACK"), func() -> void:
		Settings.save()
		on_back.call()))
	if _waiting == &"":
		UiKit.focus_first(self)


func set_overlay(on: bool) -> void:
	_overlay = on
	build()


func _slider(text: String, value: float, setter: Callable) -> Control:
	var row := UiKit.hbox(8)
	var l := UiKit.label(text, 11)
	l.custom_minimum_size.x = 150
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.custom_minimum_size.y = 14
	s.value_changed.connect(func(x: float) -> void:
		setter.call(x)
		Settings.apply_audio()
		Audio.play("ui"))
	row.add_child(s)
	return row


func _input(event: InputEvent) -> void:
	if _waiting == &"":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var k := (event as InputEventKey).physical_keycode
		if k != KEY_ESCAPE:
			Settings.rebind(_waiting, k)
		_waiting = &""
		get_viewport().set_input_as_handled()
		build()

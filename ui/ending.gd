extends Control
## S10 Ending: the warm spring fills the riverside bath; friends arrive; credits.

var main: Node
var _t := 0.0
var _lines: Array[Label] = []
var _button: Button
var _stats: Label
var _credits: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	var stage := SubViewportContainer.new()
	stage.set_script(preload("res://scripts/showcase3d.gd"))
	stage.set("mode", "ending")
	add_child(stage)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.02, 0.06, 0.5)
	shade.size = Vector2(640, 178)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)
	var shade2 := ColorRect.new()
	shade2.color = Color(0.02, 0.02, 0.06, 0.55)
	shade2.position = Vector2(0, 292)
	shade2.size = Vector2(640, 68)
	shade2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade2)
	var v := UiKit.vbox(3)
	v.position = Vector2(40, 14)
	v.custom_minimum_size.x = 560
	add_child(v)
	var pre: String = ["END", "END2", "END3", "ENDF"][mini(GameState.season, 3)]
	var count := 3 if pre == "ENDF" else 6
	v.add_child(UiKit.label(tr(pre + "_TITLE"), 22, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var keys: Array[String] = []
	for i in count:
		keys.append("%s_%d" % [pre, i + 1])
	for k in keys:
		var l := UiKit.label(tr(k), 10, UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 560
		l.modulate.a = 0.0
		_lines.append(l)
		v.add_child(l)
	_stats = UiKit.label(tr("END_STATS") % [UiKit.fmt_time(GameState.playtime), GameState.yuzu_earned, GameState.journal.size(), Content.FINDS.size()], 10, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_stats.position = Vector2(20, 300)
	_stats.size = Vector2(600, 16)
	_stats.modulate.a = 0.0
	add_child(_stats)
	_credits = UiKit.label(tr("END_CREDITS"), 9, UiKit.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_credits.position = Vector2(20, 316)
	_credits.size = Vector2(600, 14)
	_credits.modulate.a = 0.0
	add_child(_credits)
	_button = UiKit.button(tr("END_BACK" if GameState.season < 2 else "END_BACK_FREE"), func() -> void: main.finish_ending())
	_button.position = Vector2(240, 334)
	_button.custom_minimum_size = Vector2(160, 0)
	_button.visible = false
	add_child(_button)
	Audio.play_music(7)


func _process(delta: float) -> void:
	_t += delta
	for i in _lines.size():
		_lines[i].modulate.a = clampf((_t - 1.0 - i * 2.6) / 1.0, 0.0, 1.0)
	_stats.modulate.a = clampf((_t - 17.0) / 1.0, 0.0, 1.0)
	_credits.modulate.a = _stats.modulate.a
	if _t > 17.5 and not _button.visible:
		_button.visible = true
		_button.grab_focus()


func skip() -> void:
	_t = maxf(_t, 18.0)

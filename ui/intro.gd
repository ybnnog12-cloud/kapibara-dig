extends Control
## New-game intro: five story beats over the riverbank stage. Click/Space: next · Esc: skip.

var main: Node
var _i := -1
var _t := 0.0
var _text: Label
var _hint: Label
var _dots: HBoxContainer
const BEATS := ["INTRO_1", "INTRO_2", "INTRO_3", "INTRO_4", "INTRO_5"]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	var stage := SubViewportContainer.new()
	stage.set_script(preload("res://scripts/showcase3d.gd"))
	stage.set("mode", "title")
	add_child(stage)
	var band := ColorRect.new()
	band.color = Color(0.03, 0.02, 0.02, 0.62)
	band.position = Vector2(0, 236)
	band.size = Vector2(640, 124)
	band.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(band)
	var top := ColorRect.new()
	top.color = Color(0, 0, 0, 1)
	top.size = Vector2(640, 26)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	_text = UiKit.label("", 13, UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER)
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.position = Vector2(60, 256)
	_text.size = Vector2(520, 60)
	add_child(_text)
	_dots = UiKit.hbox(5)
	_dots.position = Vector2(296, 322)
	add_child(_dots)
	for i in BEATS.size():
		var d := ColorRect.new()
		d.custom_minimum_size = Vector2(6, 6)
		_dots.add_child(d)
	_hint = UiKit.label(tr("INTRO_NEXT"), 8, UiKit.MUTED, HORIZONTAL_ALIGNMENT_CENTER)
	_hint.position = Vector2(0, 340)
	_hint.size = Vector2(640, 12)
	add_child(_hint)
	_next()


func _next() -> void:
	_i += 1
	if _i >= BEATS.size():
		main.close_overlay()
		return
	_t = 0.0
	_text.text = tr(BEATS[_i])
	_text.visible_ratio = 0.0
	for j in _dots.get_child_count():
		(_dots.get_child(j) as ColorRect).color = UiKit.GOLD if j == _i else Color(1, 1, 1, 0.25)
	Audio.play("ui", 0.7, -10.0)


func _process(delta: float) -> void:
	_t += delta
	_text.visible_ratio = clampf(_t * 32.0 / maxf(float(_text.text.length()), 1.0), 0.0, 1.0)
	_hint.modulate.a = 0.5 + 0.5 * sin(_t * 3.0)
	if _t > 4.0 + _text.text.length() * 0.05:
		_next()


func _unhandled_input(event: InputEvent) -> void:
	var go := false
	if event is InputEventMouseButton and event.pressed:
		go = true
	elif event.is_action_pressed(&"up") or event.is_action_pressed(&"ui_accept") or event.is_action_pressed(&"interact"):
		go = true
	if go:
		get_viewport().set_input_as_handled()
		if _text.visible_ratio < 1.0:
			_t = float(_text.text.length()) / 32.0
		else:
			_next()

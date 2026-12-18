extends Control
## In-game HUD.
##
## Layout (640x360 canvas):
##   top-left      depth readout, layer, record, yuzu counter, players online
##   top-centre    toasts, achievement cards, layer title cards
##   top-right     quest tracker (season, chapter, objective, progress)
##   right edge    depth gauge
##   centre        dynamic crosshair with hit markers and a break burst
##   bottom-left   chat (online), energy and bag
##   bottom-centre interaction prompt, tutorial hint, dialogue, tool belt (rope, plug, friends)

var world: Node3D

var _depth: Label
var _depth_unit: Label
var _record: Label
var _layer: Label
var _yuzu: Label
var _yuzu_box: Control
var _yuzu_shown := 0.0
var _players: VBoxContainer
var _vitals_panel: PanelContainer
var _stam: ProgressBar
var _stam_val: Label
var _bag: ProgressBar
var _bag_val: Label
var _bag_fill: StyleBoxFlat
var _stam_fill: StyleBoxFlat
var _rope_n: Label
var _plug_n: Label
var _rope_key: PanelContainer
var _plug_key: PanelContainer
var _riders: HBoxContainer
var _toasts: VBoxContainer
var _prompt_box: HBoxContainer
var _prompt_key: PanelContainer
var _prompt: Label
var _hint: Label
var _card: Control
var _card_caps: Label
var _card_title: Label
var _card_t := 0.0
var _cross: Control
var _gauge: Control
var _obj_panel: PanelContainer
var _obj_caps: Label
var _obj_title: Label
var _obj_text: Label
var _obj_bar: ProgressBar
var _obj_num: Label
var _obj_flash := 0.0
var _obj_refresh_t := 0.0
var _dlg_panel: PanelContainer
var _dlg_frame: Panel
var _dlg_icon: TextureRect
var _dlg_name: Label
var _dlg_text: Label
var _dlg_more: Control
var _dlg_queue: Array = []
var _dlg_t := 0.0
var _dlg_len := 0.0
var _dlg_chars := 0
var _chat_box: VBoxContainer
var _chat_input: LineEdit
var _t := 0.0
# crosshair feedback
var _seen_hits := 0
var _seen_breaks := 0
var _seen_blocks := 0
var _hit_t := 0.0
var _break_t := 0.0
var _block_t := 0.0
var _streak := 0
var _streak_t := 0.0
var _streak_l: Label
var _fps_l: Label
var _gauge_t := 0.0
var _seen_crits := 0
var _crit_l: Label


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiKit.theme()
	_build()
	Events.bag_changed.connect(_refresh)
	Events.yuzu_changed.connect(_refresh)
	Events.stamina_changed.connect(_refresh)
	Events.riders_changed.connect(_refresh)
	Events.upgrade_bought.connect(func(_k: StringName, _l: int) -> void: _refresh())
	Events.depth_changed.connect(_on_depth)
	Events.toast.connect(show_toast)
	Events.layer_entered.connect(_on_layer)
	Events.dialogue.connect(_on_dialogue)
	Events.chapter_changed.connect(_on_chapter)
	Events.language_changed.connect(_refresh_objective)
	Net.peers_changed.connect(_refresh_players)
	Net.chat_received.connect(_on_chat)
	_yuzu_shown = GameState.yuzu
	_yuzu.text = UiKit.num(GameState.yuzu)
	_refresh()
	_refresh_objective()
	_refresh_players()
	if world:
		_seen_hits = world.get("hits")
		_seen_breaks = world.get("breaks")
		_seen_blocks = world.get("blocks")


# =====================================================================
# build
# =====================================================================

func _build() -> void:
	_build_status()
	_build_vitals()
	_build_belt()
	_build_objective()
	_build_gauge()
	_build_center()
	_build_dialogue()
	_build_chat()


func _build_status() -> void:
	var back := UiKit.fade_rect(Color(0, 0, 0, 0.4), Color(0, 0, 0, 0))
	back.size = Vector2(230, 100)
	add_child(back)
	var v := UiKit.vbox(0)
	v.position = Vector2(14, 8)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(v)
	var row := UiKit.hbox(2)
	_depth = UiKit.outlined(UiKit.heading("0", 26, UiKit.INK), 5)
	_depth_unit = UiKit.outlined(UiKit.heading("m", 13, UiKit.MUTED), 4)
	_depth_unit.custom_minimum_size.y = 30
	_depth_unit.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	row.add_child(_depth)
	row.add_child(_depth_unit)
	v.add_child(row)
	_layer = UiKit.outlined(UiKit.caps("", 8, UiKit.GOLD), 3)
	v.add_child(_layer)
	_record = UiKit.outlined(UiKit.caps("", 7, UiKit.MUTED), 3)
	v.add_child(_record)
	v.add_child(UiKit.gap(5))
	var pill := PanelContainer.new()
	pill.theme_type_variation = "Chip"
	pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ph := UiKit.hbox(4)
	pill.add_child(ph)
	ph.add_child(UiKit.icon(Art.yuzu_tex(), 1.5))
	_yuzu = UiKit.heading("0", 12, UiKit.GOLD)
	ph.add_child(_yuzu)
	v.add_child(pill)
	_yuzu_box = pill
	v.add_child(UiKit.gap(6))
	_players = UiKit.vbox(1)
	v.add_child(_players)


func _build_vitals() -> void:
	var p := PanelContainer.new()
	_vitals_panel = p
	p.theme_type_variation = "Hud"
	p.position = Vector2(10, 360 - 10 - 58)
	p.custom_minimum_size = Vector2(158, 0)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(p)
	var v := UiKit.vbox(3)
	p.add_child(v)
	var sv := _vital_row(v, "bolt", Color("a6e07a"), "HUD_STAMINA")
	_stam = sv[0]
	_stam_val = sv[1]
	_stam_fill = sv[2]
	var bv := _vital_row(v, "bag", Color("e3b768"), "HUD_BAG_LABEL")
	_bag = bv[0]
	_bag_val = bv[1]
	_bag_fill = bv[2]


func _vital_row(parent: Control, glyph: String, col: Color, key: String) -> Array:
	var head := UiKit.hbox(4)
	head.add_child(Glyph.make(glyph, col, 9))
	var cap := UiKit.caps(tr(key), 7, UiKit.MUTED)
	cap.name = "Cap"
	cap.set_meta("key", key)
	head.add_child(cap)
	head.add_child(UiKit.spacer())
	var val := UiKit.heading("", 9, UiKit.INK)
	head.add_child(val)
	parent.add_child(head)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(140, 6)
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_theme_stylebox_override("background", UiKit.box(Color(0, 0, 0, 0.55), Color(1, 1, 1, 0.06), 1, 3))
	var fill := UiKit.box(col, Color(1, 1, 1, 0.25), 0, 3)
	fill.border_width_top = 1
	bar.add_theme_stylebox_override("fill", fill)
	parent.add_child(bar)
	return [bar, val, fill]


func _build_belt() -> void:
	var belt := UiKit.hbox(6)
	belt.position = Vector2(0, 360 - 10 - 34)
	belt.size = Vector2(640, 34)
	belt.alignment = BoxContainer.ALIGNMENT_CENTER
	belt.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(belt)
	var rope := _slot(Art.rope_tex(), "rope")
	_rope_n = rope[1]
	_rope_key = rope[2]
	belt.add_child(rope[0])
	var plug := _slot(Art.plug_tex(), "plug")
	_plug_n = plug[1]
	_plug_key = plug[2]
	belt.add_child(plug[0])
	_riders = UiKit.hbox(4)
	belt.add_child(_riders)


func _slot(tex: Texture2D, action: String) -> Array:
	var p := PanelContainer.new()
	p.theme_type_variation = "Hud"
	p.custom_minimum_size = Vector2(34, 34)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(c)
	var ic := UiKit.icon(tex, 2.0)
	ic.position = Vector2(-1, -2)
	ic.size = Vector2(18, 18)
	c.add_child(ic)
	var n := UiKit.outlined(UiKit.heading("0", 9, UiKit.INK), 3)
	n.position = Vector2(2, 8)
	n.size = Vector2(16, 12)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	c.add_child(n)
	var key := UiKit.key_badge(Settings.key_name(StringName(action)), 7)
	key.position = Vector2(-13, -11)
	c.add_child(key)
	return [p, n, key]


func _build_objective() -> void:
	_obj_panel = PanelContainer.new()
	_obj_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiKit.box(Color(0.06, 0.045, 0.035, 0.6), Color(1, 0.9, 0.7, 0.1), 1, 9)
	sb.border_width_left = 3
	sb.border_color = UiKit.GOLD
	sb.content_margin_left = 10
	sb.content_margin_right = 9
	sb.content_margin_top = 6
	sb.content_margin_bottom = 7
	_obj_panel.add_theme_stylebox_override("panel", sb)
	_obj_panel.position = Vector2(640 - 22 - 192, 10)
	_obj_panel.custom_minimum_size.x = 192
	add_child(_obj_panel)
	var v := UiKit.vbox(1)
	_obj_panel.add_child(v)
	_obj_caps = UiKit.caps("", 7, UiKit.GOLD)
	_obj_title = UiKit.heading("", 12, UiKit.INK)
	var row := UiKit.hbox(5)
	var dia := Glyph.make("diamond", UiKit.GOLD, 7)
	dia.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(dia)
	_obj_text = UiKit.label("", 9, UiKit.MUTED)
	_obj_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_obj_text.custom_minimum_size.x = 160
	row.add_child(_obj_text)
	v.add_child(_obj_caps)
	v.add_child(_obj_title)
	v.add_child(UiKit.gap(2))
	v.add_child(row)
	var prow := UiKit.hbox(6)
	prow.name = "Progress"
	_obj_bar = ProgressBar.new()
	_obj_bar.show_percentage = false
	_obj_bar.custom_minimum_size = Vector2(120, 4)
	_obj_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_obj_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_obj_bar.add_theme_stylebox_override("background", UiKit.box(Color(0, 0, 0, 0.5), Color(0, 0, 0, 0), 0, 2))
	_obj_bar.add_theme_stylebox_override("fill", UiKit.box(UiKit.GOLD, Color(0, 0, 0, 0), 0, 2))
	prow.add_child(_obj_bar)
	_obj_num = UiKit.heading("", 8, UiKit.GOLD)
	prow.add_child(_obj_num)
	v.add_child(UiKit.gap(2))
	v.add_child(prow)


func _build_gauge() -> void:
	_gauge = Control.new()
	_gauge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gauge.position = Vector2(626, 100)
	_gauge.size = Vector2(6, 190)
	_gauge.draw.connect(_draw_gauge)
	add_child(_gauge)


func _build_center() -> void:
	_toasts = UiKit.vbox(4)
	_toasts.position = Vector2(170, 10)
	_toasts.size = Vector2(300, 0)
	_toasts.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toasts)

	_card = Control.new()
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.position = Vector2(0, 112)
	_card.size = Vector2(640, 60)
	_card.modulate.a = 0.0
	add_child(_card)
	_card_caps = UiKit.outlined(UiKit.caps("", 8, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER), 3)
	_card_caps.size = Vector2(640, 14)
	_card.add_child(_card_caps)
	_card_title = UiKit.outlined(UiKit.label("", 24, UiKit.INK, HORIZONTAL_ALIGNMENT_CENTER), 6)
	_card_title.add_theme_font_override("font", UiKit.font("serif"))
	_card_title.position = Vector2(0, 12)
	_card_title.size = Vector2(640, 34)
	_card.add_child(_card_title)
	var lines := Control.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.size = Vector2(640, 60)
	lines.draw.connect(func() -> void:
		var w := UiKit.font("serif").get_string_size(_card_title.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		var y := 30.0
		var x0 := 320.0 - w * 0.5 - 14.0
		var x1 := 320.0 + w * 0.5 + 14.0
		lines.draw_line(Vector2(x0 - 60, y), Vector2(x0, y), Color(UiKit.GOLD, 0.7), 1.0, true)
		lines.draw_line(Vector2(x1, y), Vector2(x1 + 60, y), Color(UiKit.GOLD, 0.7), 1.0, true)
		lines.draw_circle(Vector2(x0 - 63, y), 1.5, UiKit.GOLD)
		lines.draw_circle(Vector2(x1 + 63, y), 1.5, UiKit.GOLD))
	_card.add_child(lines)
	_card.set_meta("lines", lines)

	_cross = Control.new()
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross.position = Vector2(320, 180)
	_cross.draw.connect(_draw_cross)
	add_child(_cross)

	_crit_l = UiKit.outlined(UiKit.heading(tr("HUD_CRIT"), 13, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER), 4)
	_crit_l.position = Vector2(260, 200)
	_crit_l.size = Vector2(120, 20)
	_crit_l.pivot_offset = Vector2(60, 10)
	_crit_l.modulate.a = 0.0
	add_child(_crit_l)

	_fps_l = UiKit.outlined(UiKit.label("", 8, UiKit.GOOD), 3)
	_fps_l.position = Vector2(596, 348)
	_fps_l.size = Vector2(40, 10)
	_fps_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(_fps_l)

	_streak_l = UiKit.outlined(UiKit.heading("", 12, UiKit.GOLD, HORIZONTAL_ALIGNMENT_LEFT), 4)
	_streak_l.position = Vector2(350, 186)
	_streak_l.size = Vector2(120, 18)
	_streak_l.modulate.a = 0.0
	add_child(_streak_l)

	_hint = UiKit.outlined(UiKit.label("", 9, Color("fff0c2"), HORIZONTAL_ALIGNMENT_CENTER), 4)
	_hint.position = Vector2(80, 230)
	_hint.size = Vector2(480, 16)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_hint)

	_prompt_box = UiKit.hbox(5)
	_prompt_box.position = Vector2(0, 206)
	_prompt_box.size = Vector2(640, 18)
	_prompt_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_prompt_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_prompt_box)
	_prompt_key = UiKit.key_badge("E", 9)
	_prompt_key.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_prompt_box.add_child(_prompt_key)
	_prompt = UiKit.outlined(UiKit.heading("", 11, UiKit.INK), 4)
	_prompt_box.add_child(_prompt)
	_prompt_box.visible = false


func _build_dialogue() -> void:
	_dlg_panel = PanelContainer.new()
	_dlg_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := UiKit.box(Color(0.045, 0.035, 0.028, 0.88), Color(1, 0.9, 0.7, 0.14), 1, 12)
	sb.shadow_color = Color(0, 0, 0, 0.4)
	sb.shadow_size = 10
	sb.content_margin_left = 64
	sb.content_margin_right = 16
	sb.content_margin_top = 8
	sb.content_margin_bottom = 12
	_dlg_panel.add_theme_stylebox_override("panel", sb)
	_dlg_panel.position = Vector2(112, 252)
	_dlg_panel.custom_minimum_size = Vector2(416, 56)
	_dlg_panel.visible = false
	add_child(_dlg_panel)
	var v := UiKit.vbox(2)
	_dlg_panel.add_child(v)
	_dlg_name = UiKit.caps("", 8, UiKit.GOLD)
	_dlg_text = UiKit.label("", 10, UiKit.INK)
	_dlg_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dlg_text.custom_minimum_size.x = 330
	v.add_child(_dlg_name)
	v.add_child(_dlg_text)
	# the portrait sits in a round frame that breaks out of the top-left corner
	var anchor := Control.new()
	anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor.top_level = false
	_dlg_panel.add_child(anchor)
	anchor.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_dlg_frame = Panel.new()
	_dlg_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dlg_frame.position = Vector2(-54, -22)
	_dlg_frame.size = Vector2(50, 50)
	anchor.add_child(_dlg_frame)
	_dlg_icon = TextureRect.new()
	_dlg_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_dlg_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_dlg_icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_dlg_icon.position = Vector2(1, -4)
	_dlg_icon.size = Vector2(48, 48)
	_dlg_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dlg_frame.add_child(_dlg_icon)
	_dlg_more = UiKit.key_badge("E", 7)
	_dlg_more.position = Vector2(336, 36)
	anchor.add_child(_dlg_more)


func _build_chat() -> void:
	_chat_box = UiKit.vbox(1)
	_chat_box.position = Vector2(12, 150)
	_chat_box.size = Vector2(230, 116)
	_chat_box.alignment = BoxContainer.ALIGNMENT_END
	_chat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chat_box)
	_chat_input = LineEdit.new()
	_chat_input.position = Vector2(12, 360 - 10 - 58 - 26)
	_chat_input.size = Vector2(230, 20)
	_chat_input.max_length = 120
	_chat_input.add_theme_font_size_override("font_size", 9)
	_chat_input.placeholder_text = tr("NET_CHAT_HINT")
	_chat_input.visible = false
	_chat_input.text_submitted.connect(_on_chat_submit)
	_chat_input.focus_exited.connect(_close_chat)
	add_child(_chat_input)


# =====================================================================
# refresh
# =====================================================================

func _refresh() -> void:
	var cap := GameState.bag_capacity()
	_bag.max_value = cap
	_bag.value = mini(GameState.bag_count(), cap)
	_bag_val.text = "%d/%d" % [GameState.bag_count(), cap]
	_stam.max_value = GameState.max_stamina()
	_stam.value = GameState.stamina
	_stam_val.text = "%d/%d" % [int(GameState.stamina), int(GameState.max_stamina())]
	_rope_n.text = str(GameState.ropes_left)
	_plug_n.text = str(GameState.plugs)
	(_rope_key.get_node("Key") as Label).text = Settings.key_name(&"rope")
	(_plug_key.get_node("Key") as Label).text = Settings.key_name(&"plug")
	for c in _riders.get_children():
		c.queue_free()
	for id: StringName in GameState.riders_seated:
		var p := PanelContainer.new()
		p.theme_type_variation = "Hud"
		p.custom_minimum_size = Vector2(34, 34)
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(UiKit.icon(Art.rider_tex(id), 2.0))
		_riders.add_child(p)
	for cap_l in find_children("Cap", "Label", true, false):
		(cap_l as Label).text = tr(String(cap_l.get_meta("key"))).to_upper()
	# a gain pops up next to the counter
	var gain := GameState.yuzu - int(round(_yuzu_shown))
	if gain > 0 and is_inside_tree() and _yuzu_box.is_inside_tree():
		_float_gain(gain)
	elif gain < 0:
		_yuzu_shown = GameState.yuzu
		_yuzu.text = UiKit.num(GameState.yuzu)


func _float_gain(n: int) -> void:
	var l := UiKit.outlined(UiKit.heading("+" + UiKit.num(n), 11, UiKit.GOLD), 4)
	l.position = _yuzu_box.position + _yuzu_box.get_parent_control().position + Vector2(_yuzu_box.size.x + 6, 0)
	add_child(l)
	var tw := l.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "position:y", l.position.y - 14, 1.1)
	tw.tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.7)
	tw.chain().tween_callback(l.queue_free)
	_yuzu_box.pivot_offset = _yuzu_box.size * 0.5
	var b := _yuzu_box.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	b.tween_property(_yuzu_box, "scale", Vector2.ONE * 1.12, 0.08)
	b.tween_property(_yuzu_box, "scale", Vector2.ONE, 0.25)


func _on_depth(d: int) -> void:
	_depth.text = str(d)
	_record.text = (tr("HUD_RECORD") % GameState.depth_record).to_upper()


func _on_layer(i: int) -> void:
	if i < 0:
		_layer.text = ""
		return
	var nm := tr(Content.LAYERS[i]["key"])
	_layer.text = nm.to_upper()
	_card_caps.text = (tr("HUD_LAYER_N") % [i + 1, int(Content.LAYERS[i]["from"])]).to_upper()
	_card_title.text = nm
	(_card.get_meta("lines") as Control).queue_redraw()
	_card_t = 3.2


func _refresh_players() -> void:
	if _players == null:
		return
	for c in _players.get_children():
		c.queue_free()
	if not Net.online():
		return
	_players.add_child(UiKit.outlined(UiKit.caps(tr("NET_PLAYERS") % Net.player_count(), 7, UiKit.MUTED), 3))
	var ids := Net.players.keys()
	ids.sort()
	for id: int in ids:
		var row := UiKit.hbox(4)
		var dot := Glyph.make("dot", Net.color_of(id), 7)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(dot)
		var me := id == Net.my_id()
		row.add_child(UiKit.outlined(UiKit.label(Net.name_of(id), 9, UiKit.GOLD if me else UiKit.INK), 3))
		var dep := UiKit.outlined(UiKit.label("", 8, UiKit.MUTED), 3)
		dep.set_meta("peer", id)
		row.add_child(dep)
		_players.add_child(row)


func set_prompt(text: String) -> void:
	var t := text.strip_edges()
	if t == "":
		_prompt_box.visible = false
		return
	# prompts arrive as "[E] Talk to Celestina": draw the key as a keycap
	var key := ""
	if t.begins_with("["):
		var close := t.find("]")
		if close > 0:
			key = t.substr(1, close - 1)
			t = t.substr(close + 1).strip_edges()
	(_prompt_key.get_node("Key") as Label).text = key
	_prompt_key.visible = key != ""
	_prompt.text = t
	if not _prompt_box.visible:
		_prompt_box.visible = true
		_prompt_box.modulate.a = 0.0
		_prompt_box.create_tween().tween_property(_prompt_box, "modulate:a", 1.0, 0.15)


func set_hint(text: String) -> void:
	_hint.text = text


## kind: 0 info, 1 warning, 2 good news, 3 achievement
func show_toast(text: String, kind: int = 0) -> void:
	while _toasts.get_child_count() >= 2:
		var old := _toasts.get_child(0)
		_toasts.remove_child(old)
		old.queue_free()
	var row := CenterContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.custom_minimum_size.x = 300
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var accent: Color = [Color("e8dccb"), UiKit.BAD, UiKit.GOLD, UiKit.GOLD][clampi(kind, 0, 3)]
	var sb := UiKit.box(Color(0.05, 0.04, 0.03, 0.84), Color(accent, 0.35), 1, 14)
	sb.content_margin_left = 10
	sb.content_margin_right = 12
	sb.content_margin_top = 3
	sb.content_margin_bottom = 4
	if kind == 3:
		sb.bg_color = Color(0.16, 0.11, 0.03, 0.92)
		sb.border_color = Color(UiKit.GOLD, 0.8)
		sb.set_corner_radius_all(10)
		sb.content_margin_top = 5
		sb.content_margin_bottom = 6
		sb.shadow_color = Color(UiKit.GOLD, 0.25)
		sb.shadow_size = 10
	p.add_theme_stylebox_override("panel", sb)
	var h := UiKit.hbox(6)
	p.add_child(h)
	var glyph: String = ["dot", "warn", "star", "star"][clampi(kind, 0, 3)]
	var g := Glyph.make(glyph, accent, 9 if kind < 3 else 14)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(g)
	if kind == 3:
		var v := UiKit.vbox(0)
		v.add_child(UiKit.caps(tr("HUD_ACH"), 7, UiKit.GOLD))
		v.add_child(UiKit.heading(text, 12, UiKit.INK))
		h.add_child(v)
	else:
		var l := UiKit.label(text, 9, UiKit.INK)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var w := UiKit.font("body").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 9).x
		l.custom_minimum_size.x = minf(w + 2.0, 250.0)
		h.add_child(l)
	row.add_child(p)
	_toasts.add_child(row)
	p.modulate.a = 0.0
	var tw := p.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(p, "modulate:a", 1.0, 0.18)
	tw.tween_interval(2.6 if kind == 0 else 4.0)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(row.queue_free)


# =====================================================================
# frame
# =====================================================================

func _process(delta: float) -> void:
	_t += delta
	# layer title card
	if _card_t > 0.0:
		_card_t -= delta
		_card.modulate.a = clampf(minf(_card_t, 3.2 - _card_t) * 2.2, 0.0, 1.0)
	else:
		_card.modulate.a = 0.0
	_tick_dialogue(delta)
	# yuzu counter rolls toward the real value
	if absf(_yuzu_shown - GameState.yuzu) > 0.5:
		_yuzu_shown = lerpf(_yuzu_shown, GameState.yuzu, minf(delta * 8.0, 1.0))
		if absf(_yuzu_shown - GameState.yuzu) < 1.0:
			_yuzu_shown = GameState.yuzu
		_yuzu.text = UiKit.num(int(round(_yuzu_shown)))
	# crosshair feedback
	if world:
		var h: int = world.get("hits")
		var b: int = world.get("breaks")
		var k: int = world.get("blocks")
		if h != _seen_hits:
			_seen_hits = h
			_hit_t = 1.0
		if b != _seen_breaks:
			_seen_breaks = b
			_break_t = 1.0
			_hit_t = 1.0
			# digging streak: blocks broken without stopping for long
			_streak = _streak + 1 if _streak_t > 0.0 else 1
			_streak_t = 2.2
			if _streak >= 3:
				_streak_l.text = tr("HUD_STREAK") % _streak
				_streak_l.pivot_offset = Vector2(0, 9)
				_streak_l.scale = Vector2.ONE * 1.35
				_streak_l.create_tween().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT).tween_property(_streak_l, "scale", Vector2.ONE, 0.25)
				var hot := clampf((_streak - 3) / 20.0, 0.0, 1.0)
				_streak_l.add_theme_color_override("font_color", UiKit.GOLD.lerp(Color("ff8a4c"), hot))
				if _streak % 10 == 0:
					Audio.play("buy", 1.0 + minf(_streak / 100.0, 0.5), -10.0)
		var cr: int = world.get("crits")
		if cr != _seen_crits:
			_seen_crits = cr
			_crit_l.text = tr("HUD_CRIT")
			_crit_l.modulate.a = 1.0
			_crit_l.scale = Vector2.ONE * 1.6
			_crit_l.rotation = randf_range(-0.12, 0.12)
			var tw := _crit_l.create_tween().set_parallel(true)
			tw.tween_property(_crit_l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			tw.tween_property(_crit_l, "position:y", 192.0, 0.6).from(200.0)
			tw.tween_property(_crit_l, "modulate:a", 0.0, 0.35).set_delay(0.35)
		if k != _seen_blocks:
			_seen_blocks = k
			_block_t = 1.0
	_fps_l.visible = Settings.show_fps
	if Settings.show_fps:
		_fps_l.text = "%d FPS" % Engine.get_frames_per_second()
	_streak_t = maxf(_streak_t - delta, 0.0)
	if _streak_t <= 0.0:
		_streak = 0
	_streak_l.modulate.a = clampf(_streak_t * 2.0, 0.0, 1.0) if _streak >= 3 else move_toward(_streak_l.modulate.a, 0.0, delta * 4.0)
	_hit_t = maxf(_hit_t - delta * 6.0, 0.0)
	_break_t = maxf(_break_t - delta * 3.2, 0.0)
	_block_t = maxf(_block_t - delta * 4.0, 0.0)
	_cross.queue_redraw()
	_gauge_t += delta
	if _gauge_t > 0.1:      # the depth gauge moves slowly: 10 redraws a second are plenty
		_gauge_t = 0.0
		_gauge.queue_redraw()
	_obj_refresh_t += delta
	if _obj_refresh_t > 0.5:
		_obj_refresh_t = 0.0
		_refresh_objective()
		if Net.online():
			for dl in _players.find_children("*", "Label", true, false):
				if dl.has_meta("peer"):
					var pid: int = dl.get_meta("peer")
					if Net.players.has(pid):
						(dl as Label).text = "%d m" % (GameState.depth_record if pid == Net.my_id() else int(Net.players[pid].get("depth", 0)))
	if _obj_flash > 0.0:
		_obj_flash = maxf(_obj_flash - delta, 0.0)
		_obj_panel.modulate = Color(1, 1, 1).lerp(Color(1.5, 1.35, 0.85), _obj_flash / 1.2)
	if GameState.playing:
		_stam.value = GameState.stamina
		_stam_val.text = "%d/%d" % [int(GameState.stamina), int(GameState.max_stamina())]
		# only touch the styles when they change (each change redraws the bar)
		var low := GameState.stamina < GameState.max_stamina() * 0.2
		var sc := Color("a6e07a").lerp(UiKit.BAD, (0.6 + 0.4 * sin(_t * 8.0)) if low else 0.0)
		if _stam_fill.bg_color != sc:
			_stam_fill.bg_color = sc
		var full := GameState.bag_full()
		var bc := Color("e3b768").lerp(UiKit.BAD, (0.6 + 0.4 * sin(_t * 6.0)) if full else 0.0)
		if _bag_fill.bg_color != bc:
			_bag_fill.bg_color = bc
			_bag_val.add_theme_color_override("font_color", UiKit.BAD if full else UiKit.INK)
		if _vitals_panel:
			var calm_surface: bool = (world != null and world.player != null and world.player.position.y > -0.4) \
				and GameState.stamina >= GameState.max_stamina() * 0.98 and GameState.bag_count() == 0
			var target_a: float = 0.68 if calm_surface else 1.0
			_vitals_panel.modulate.a = lerpf(_vitals_panel.modulate.a, target_a, minf(delta * 5.0, 1.0))
	# chat lines fade out after a while
	for c in _chat_box.get_children():
		var age: float = float(c.get_meta("age", 0.0)) + delta
		c.set_meta("age", age)
		(c as CanvasItem).modulate.a = 1.0 if _chat_input.visible else clampf(10.0 - age, 0.0, 1.0)
	if _dlg_more.visible:
		_dlg_more.modulate.a = 0.55 + 0.45 * sin(_t * 5.0)


# ---------------- crosshair ----------------

func _draw_cross() -> void:
	var state: int = world.target_state if world else 0
	var dmg: float = world.target_damage if world else 0.0
	var col := Color(1, 1, 1, 0.9)
	if state == 2:
		col = Color(1.0, 0.5, 0.42, 0.95)
	elif state == 0:
		col = Color(1, 1, 1, 0.45)
	var shadow := Color(0, 0, 0, 0.35)
	# ticks breathe softly on diggable ground, spread on each hit, and shudder when blocked
	var breath: float = sin(_t * 3.5) * 0.35 if state == 1 else 0.0
	var gap: float = (2.4 + breath if state == 1 else 3.6) + _hit_t * 3.2 + _block_t * 2.0
	var shake := Vector2(sin(_t * 90.0), 0.0) * _block_t * 1.5
	for d: Vector2 in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		_cross.draw_line(shake + d * gap, shake + d * (gap + 3.5), shadow, 2.4, true)
		_cross.draw_line(shake + d * gap, shake + d * (gap + 3.5), col, 1.1, true)
	_cross.draw_circle(shake, 0.9, col)
	if _hit_t > 0.0:
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var n := d.normalized()
			_cross.draw_line(n * 6.0, n * (9.5 + _hit_t), Color(0, 0, 0, 0.3 * _hit_t), 2.4, true)
			_cross.draw_line(n * 6.0, n * (9.5 + _hit_t), Color(1, 1, 1, _hit_t), 1.2, true)
	if dmg > 0.0:
		_cross.draw_arc(Vector2.ZERO, 12.0, 0.0, TAU, 40, Color(0, 0, 0, 0.35), 3.0, true)
		_cross.draw_arc(Vector2.ZERO, 12.0, -PI / 2.0, -PI / 2.0 + TAU * dmg, 40, UiKit.GOLD, 1.8, true)
	if _break_t > 0.0:
		var r := 12.0 + (1.0 - _break_t) * 14.0
		_cross.draw_arc(Vector2.ZERO, r, 0.0, TAU, 48, Color(UiKit.GOLD, _break_t * 0.9), 2.0 * _break_t + 0.5, true)


# ---------------- objective ----------------

func _refresh_objective() -> void:
	if _obj_title == null:
		return
	var i := mini(GameState.chapter, Content.STORY.size() - 1)
	var caps := tr("HUD_CHAPTER_N") % (i + 1)
	if GameState.season > 0:
		caps = tr(String(Content.season_def(GameState.season)["key"])) + "  ·  " + caps
	_obj_caps.text = caps.to_upper()
	_obj_title.text = tr(String(Content.STORY[i]["key"]))
	_obj_text.text = GameState.objective_text()
	var pr := GameState.objective_progress()
	var prow := _obj_panel.find_child("Progress", true, false) as Control
	prow.visible = pr.y > 0
	if pr.y > 0:
		_obj_bar.max_value = pr.y
		_obj_bar.value = pr.x
		_obj_num.text = "%s/%s" % [UiKit.num(pr.x), UiKit.num(pr.y)]
	_obj_panel.size = Vector2.ZERO


func _on_chapter() -> void:
	# lines of a chapter that is already over are no longer relevant
	_dlg_queue.clear()
	if _dlg_panel.visible:
		_dlg_t = maxf(_dlg_t, 2.6 + _dlg_len * 0.045 - 0.6)
	_obj_flash = 1.2
	_refresh_objective()
	Audio.play("buy", 1.2, -8.0)


# ---------------- depth gauge ----------------

func _draw_gauge() -> void:
	var h := _gauge.size.y
	var total := float(Content.DEPTH)
	_gauge.draw_rect(Rect2(-2, -2, 10, h + 4), Color(0, 0, 0, 0.45))
	for l: Dictionary in Content.LAYERS:
		var y0 := float(l["from"]) / total * h
		var y1 := float(l["to"]) / total * h
		_gauge.draw_rect(Rect2(0, y0, 6, y1 - y0), (l["back"] as Color).lightened(0.3))
		_gauge.draw_line(Vector2(0, y0), Vector2(6, y0), Color(0, 0, 0, 0.35), 1.0)
	var rec := float(GameState.depth_record) / total * h
	_gauge.draw_line(Vector2(-3, rec), Vector2(9, rec), Color(1, 1, 1, 0.8), 1.0, true)
	var sy := float(Content.CRUST_DEPTH) / total * h
	_gauge.draw_circle(Vector2(3, sy), 3.5, Color("7fd0ff"))
	_gauge.draw_circle(Vector2(3, sy), 5.5 + sin(_t * 3.0), Color(0.5, 0.82, 1.0, 0.25))
	if Net.online() and world:
		var rem: Dictionary = world.get("remotes")
		for id: int in rem:
			var rp: Node3D = rem[id]
			if is_instance_valid(rp):
				var ry := clampf(-rp.position.y, 0.0, total) / total * h
				_gauge.draw_circle(Vector2(-4, ry), 2.2, Net.color_of(id))
	var cur := 0.0
	if world and world.player:
		cur = clampf(-world.player.position.y, 0.0, total) / total * h
	var tri := PackedVector2Array([Vector2(-1, cur), Vector2(-8, cur - 4), Vector2(-8, cur + 4)])
	_gauge.draw_colored_polygon(tri, UiKit.GOLD)
	_gauge.draw_polyline(PackedVector2Array([tri[0], tri[1], tri[2], tri[0]]), Color(0, 0, 0, 0.5), 1.0, true)


# ---------------- dialogue ----------------

func _on_dialogue(speaker: StringName, key: String) -> void:
	_dlg_queue.append([speaker, key])
	if not _dlg_panel.visible:
		_next_line()


func _next_line() -> void:
	if _dlg_queue.is_empty():
		_dlg_panel.visible = false
		_hint.visible = true
		return
	var line: Array = _dlg_queue.pop_front()
	var spk: StringName = line[0]
	var info: Dictionary = Content.SPEAKERS.get(spk, {})
	var col: Color = info.get("col", UiKit.GOLD)
	_dlg_name.text = tr("SPK_" + String(spk)).to_upper()
	_dlg_name.add_theme_color_override("font_color", col)
	_dlg_text.text = tr(String(line[1]))
	_dlg_text.visible_ratio = 0.0
	var icon: StringName = info.get("icon", &"")
	_dlg_icon.texture = Art.rider_tex(icon) if icon != &"" else null
	_dlg_frame.visible = icon != &""
	var fs := UiKit.box(col.darkened(0.72), col, 2, 25)
	fs.shadow_color = Color(0, 0, 0, 0.45)
	fs.shadow_size = 6
	_dlg_frame.add_theme_stylebox_override("panel", fs)
	(_dlg_panel.get_theme_stylebox("panel") as StyleBoxFlat).border_color = Color(col, 0.4)
	_dlg_len = float(_dlg_text.text.length())
	_dlg_chars = 0
	_dlg_t = 0.0
	_dlg_more.visible = false
	_dlg_panel.size = Vector2.ZERO
	_dlg_panel.visible = true
	_dlg_panel.modulate.a = 0.0
	_hint.visible = false
	Audio.play("ui", 0.8, -10.0)


func _tick_dialogue(delta: float) -> void:
	if not _dlg_panel.visible or get_tree().paused:
		return
	_dlg_t += delta
	var rise := minf(_dlg_t * 5.0, 1.0)
	_dlg_panel.modulate.a = rise
	_dlg_panel.position.y = 252.0 + (1.0 - rise) * 8.0
	_dlg_text.visible_ratio = clampf(_dlg_t * 38.0 / maxf(_dlg_len, 1.0), 0.0, 1.0)
	# a soft blip every few letters while the line types out
	var shown := int(_dlg_text.visible_ratio * _dlg_len)
	if shown - _dlg_chars >= 3 and _dlg_text.visible_ratio < 1.0:
		_dlg_chars = shown
		Audio.play("ui", randf_range(1.5, 1.8), -26.0)
	_dlg_more.visible = _dlg_text.visible_ratio >= 1.0
	var hold := 2.6 + _dlg_len * 0.045
	if _dlg_t > hold:
		_dlg_panel.modulate.a = clampf(1.0 - (_dlg_t - hold) * 4.0, 0.0, 1.0)
		if _dlg_t > hold + 0.25:
			_next_line()


## Skips to the end of the line, or to the next line (interact key).
func advance_dialogue() -> bool:
	if not _dlg_panel.visible:
		return false
	if _dlg_text.visible_ratio < 1.0:
		_dlg_t = _dlg_len / 38.0
	else:
		_next_line()
	return true


# ---------------- chat ----------------

func chat_open() -> bool:
	return _chat_input.visible


func open_chat() -> void:
	if not Net.online():
		return
	_chat_input.visible = true
	_chat_input.text = ""
	_chat_input.grab_focus()
	if world and world.player:
		world.player.controls_enabled = false


func _close_chat() -> void:
	if not _chat_input.visible:
		return
	_chat_input.visible = false
	_chat_input.release_focus()
	if world and world.player and not get_tree().paused:
		world.player.controls_enabled = true


func _on_chat_submit(text: String) -> void:
	Net.send_chat(text)
	_close_chat()


func _input(event: InputEvent) -> void:
	if _chat_input.visible and event is InputEventKey and event.is_pressed() and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close_chat()


func _on_chat(from_name: String, text: String, col: Color) -> void:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 230
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("normal_font_size", 9)
	l.add_theme_font_size_override("bold_font_size", 9)
	l.add_theme_constant_override("outline_size", 3)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	l.text = "[b][color=#%s]%s[/color][/b]  %s" % [col.to_html(false), from_name.replace("[", "[lb]"), text.replace("[", "[lb]")]
	l.set_meta("age", 0.0)
	_chat_box.add_child(l)
	while _chat_box.get_child_count() > 7:
		var old := _chat_box.get_child(0)
		_chat_box.remove_child(old)
		old.queue_free()


# =====================================================================
# small vector icons, so the HUD needs no bitmap art for them
# =====================================================================

class Glyph:
	extends Control
	var kind := "dot"
	var col := Color.WHITE

	static func make(p_kind: String, p_col: Color, s: float) -> Glyph:
		var g := Glyph.new()
		g.kind = p_kind
		g.col = p_col
		g.custom_minimum_size = Vector2(s, s)
		g.size = Vector2(s, s)
		g.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return g

	func _draw() -> void:
		var k := size.x / 10.0
		var sh := Color(0, 0, 0, 0.45)
		match kind:
			"bolt":
				var pts := PackedVector2Array([Vector2(6, 0), Vector2(1, 6), Vector2(4.6, 6), Vector2(3.4, 10), Vector2(9, 3.6), Vector2(5.4, 3.6), Vector2(7, 0)])
				for i in pts.size():
					pts[i] *= k
				draw_colored_polygon(pts, col)
			"bag":
				draw_circle(Vector2(5, 6.2) * k, 3.7 * k, col)
				draw_colored_polygon(PackedVector2Array([Vector2(3.2, 3) * k, Vector2(6.8, 3) * k, Vector2(5, 0.6) * k]), col)
				draw_line(Vector2(3.2, 3.3) * k, Vector2(6.8, 3.3) * k, sh, 1.0)
			"diamond":
				draw_colored_polygon(PackedVector2Array([Vector2(5, 0.5) * k, Vector2(9.5, 5) * k, Vector2(5, 9.5) * k, Vector2(0.5, 5) * k]), col)
			"star":
				var pts := PackedVector2Array()
				for i in 10:
					var a := -PI / 2.0 + i * PI / 5.0
					var r := (4.8 if i % 2 == 0 else 2.1) * k
					pts.append(Vector2(5, 5.3) * k + Vector2(cos(a), sin(a)) * r)
				draw_colored_polygon(pts, col)
			"warn":
				draw_colored_polygon(PackedVector2Array([Vector2(5, 0.5) * k, Vector2(9.7, 9.2) * k, Vector2(0.3, 9.2) * k]), col)
				draw_line(Vector2(5, 3.4) * k, Vector2(5, 6.4) * k, Color(0, 0, 0, 0.8), 1.2 * k)
				draw_circle(Vector2(5, 7.8) * k, 0.65 * k, Color(0, 0, 0, 0.8))
			_:
				draw_circle(Vector2(5, 5) * k, 3.2 * k, col)
				draw_arc(Vector2(5, 5) * k, 3.2 * k, 0, TAU, 16, sh, 0.8, true)

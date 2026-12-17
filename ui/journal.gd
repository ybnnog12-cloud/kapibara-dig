extends Control
## S09 Field journal: every find by layer; undiscovered ones show as silhouettes.

var main: Node
var _selected: StringName = &""
var _tab := 0   # 0 finds, 1 notes, 2 achievements


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	var v := UiKit.modal(self, Vector2(580, 0))
	var head := UiKit.hbox(8)
	head.add_child(UiKit.label(tr("JOURNAL_TITLE"), 16, UiKit.GOLD))
	head.add_child(UiKit.spacer())
	for i in 3:
		var tb := UiKit.button(tr(["JOURNAL_TAB_FINDS", "JOURNAL_TAB_NOTES", "JOURNAL_TAB_ACH"][i]), func() -> void:
			if _tab != i:
				_tab = i
				Audio.play("ui")
				build(), 10)
		tb.name = "Tab%d" % i
		tb.disabled = _tab == i
		head.add_child(tb)
	head.add_child(UiKit.spacer())
	if _tab == 1:
		_build_notes(v, head)
		return
	if _tab == 2:
		_build_achievements(v, head)
		return
	head.add_child(UiKit.label(tr("JOURNAL_COUNT") % [GameState.journal.size(), Content.FINDS.size()], 11, UiKit.INK))
	v.add_child(head)
	var cols := UiKit.hbox(10)
	v.add_child(cols)
	var left := UiKit.vbox(2)
	cols.add_child(left)
	for li in Content.LAYERS.size():
		var row := UiKit.hbox(4)
		var reached := GameState.depth_record >= int(Content.LAYERS[li]["from"])
		var ln := UiKit.label(tr(Content.LAYERS[li]["key"]) if reached else "???", 10, UiKit.INK if reached else UiKit.MUTED)
		ln.custom_minimum_size.x = 130
		row.add_child(ln)
		for r in 3:
			var id := Content.layer_find(li, r)
			row.add_child(_slot(id))
		left.add_child(row)
	var detail := PanelContainer.new()
	detail.theme_type_variation = "Card"
	detail.custom_minimum_size = Vector2(250, 220)
	cols.add_child(detail)
	var dv := UiKit.vbox(4)
	detail.add_child(dv)
	if _selected == &"":
		_selected = GameState.journal[GameState.journal.size() - 1] if not GameState.journal.is_empty() else Content.layer_find(0, 0)
	var f := Content.find(_selected)
	var known := GameState.journal.has(_selected)
	var pic := UiKit.icon(Art.find_icon(_selected), 6.0)
	if not known:
		pic.modulate = Color(0, 0, 0, 0.7)
	dv.add_child(pic)
	if known:
		dv.add_child(UiKit.label(tr("FIND_" + String(_selected)), 14, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
		dv.add_child(UiKit.wrap(tr("FIND_" + String(_selected) + "_D"), 10, UiKit.INK, 230))
		dv.add_child(UiKit.label(tr("JOURNAL_VALUE") % GameState.find_price(_selected), 10, UiKit.GOLD))
	else:
		dv.add_child(UiKit.label(tr("JOURNAL_UNKNOWN"), 14, UiKit.MUTED, HORIZONTAL_ALIGNMENT_CENTER))
		var reached := GameState.depth_record >= int(Content.LAYERS[int(f["layer"])]["from"])
		var where: String = tr(Content.LAYERS[int(f["layer"])]["key"]) if reached else "???"
		dv.add_child(UiKit.wrap(tr("JOURNAL_HINT") % where, 10, UiKit.MUTED, 230))
	var bottom := UiKit.hbox(6)
	bottom.add_child(UiKit.spacer())
	bottom.add_child(UiKit.button(tr("CLOSE"), func() -> void: main.close_overlay()))
	v.add_child(bottom)


func _bottom(v: Control) -> void:
	var bottom := UiKit.hbox(6)
	bottom.add_child(UiKit.spacer())
	bottom.add_child(UiKit.button(tr("CLOSE"), func() -> void: main.close_overlay()))
	v.add_child(bottom)


func _build_notes(v: Control, head: Control) -> void:
	var total := Content.LAYERS.size() * Content.CHAMBERS_PER_LAYER
	head.add_child(UiKit.label(tr("JOURNAL_COUNT") % [GameState.chests.size(), total], 11, UiKit.INK))
	v.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 230)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var list := UiKit.vbox(4)
	scroll.add_child(list)
	for i in total:
		var layer := i / Content.CHAMBERS_PER_LAYER
		if GameState.chests.has(i):
			list.add_child(UiKit.wrap("• " + tr("NOTE_%d" % i), 10, UiKit.INK, 540))
		else:
			var reached := GameState.depth_record >= int(Content.LAYERS[layer]["from"])
			var where: String = tr(Content.LAYERS[layer]["key"]) if reached else "???"
			list.add_child(UiKit.wrap("• " + tr("JOURNAL_NOTE_LOCKED") % where, 10, UiKit.MUTED, 540))
	_bottom(v)
	UiKit.focus_first(self)


func _build_achievements(v: Control, head: Control) -> void:
	head.add_child(UiKit.label(tr("JOURNAL_ACH_COUNT") % [GameState.achievements.size(), Content.ACHIEVEMENTS.size()], 11, UiKit.INK))
	v.add_child(head)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 3)
	v.add_child(grid)
	for a: Dictionary in Content.ACHIEVEMENTS:
		var got := GameState.achievements.has(a["id"])
		var row := UiKit.hbox(3)
		row.custom_minimum_size.x = 180
		row.add_child(UiKit.label("★" if got else "☆", 11, UiKit.GOLD if got else UiKit.MUTED))
		var txt := tr("ACH_" + String(a["id"]))
		if not got:
			txt += "  %d/%d" % [mini(GameState.achievement_progress(a), int(a["n"])), int(a["n"])]
		row.add_child(UiKit.label(txt, 9, UiKit.INK if got else UiKit.MUTED))
		grid.add_child(row)
	_bottom(v)
	UiKit.focus_first(self)


func _slot(id: StringName) -> Button:
	var b := Button.new()
	b.icon = Art.find_icon(id)
	b.expand_icon = true
	b.custom_minimum_size = Vector2(28, 24)
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var known := GameState.journal.has(id)
	b.modulate = Color.WHITE if known else Color(0.05, 0.05, 0.05, 0.8)
	b.tooltip_text = tr("FIND_" + String(id)) if known else "???"
	b.focus_entered.connect(func() -> void: _select(id))
	b.pressed.connect(func() -> void: _select(id))
	if id == _selected:
		b.grab_focus.call_deferred()
	return b


func _select(id: StringName) -> void:
	if _selected == id:
		return
	_selected = id
	Audio.play("ui")
	build()

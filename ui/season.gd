extends Control
## Bruno's workshop by the bath: spend spring amber on talents that last forever, and,
## once the spring of this season has been reached, start the next (harder) season.

var main: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	var v := UiKit.modal(self, Vector2(600, 0))
	var head := UiKit.hbox(8)
	head.add_child(UiKit.icon(Art.rider_tex(&"mole"), 3.0))
	var hv := UiKit.vbox(0)
	hv.add_child(UiKit.label(tr("SEASON_TITLE"), 16, UiKit.GOLD))
	hv.add_child(UiKit.label(tr("SEASON_NOW") % tr(String(Content.season_def(GameState.season)["key"])), 10, UiKit.MUTED))
	head.add_child(hv)
	head.add_child(UiKit.spacer())
	head.add_child(UiKit.label(tr("AMBER_N") % GameState.amber, 14, Color("f0a040")))
	v.add_child(head)
	v.add_child(UiKit.label(tr("TAL_HELP"), 9, UiKit.MUTED))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 4)
	v.add_child(grid)
	for id: StringName in Content.TALENT_ORDER:
		grid.add_child(_card(id))
	# relics found so far
	var rel := UiKit.hbox(4)
	rel.add_child(UiKit.label(tr("RELICS_LABEL") % [GameState.relics.size(), Content.RELICS.size()], 10, UiKit.INK))
	for rl: Dictionary in Content.RELICS:
		var got := GameState.relics.has(rl["id"])
		var l := UiKit.label(tr("RELIC_" + String(rl["id"])) if got else "???", 9, UiKit.GOLD if got else UiKit.MUTED)
		rel.add_child(l)
	v.add_child(rel)
	var bottom := UiKit.hbox(6)
	if GameState.finished:
		var nxt := tr(String(Content.season_def(GameState.season + 1)["key"]))
		var go := UiKit.button(tr("SEASON_START") % [nxt, GameState.amber_for_season()], func() -> void:
			main.next_season(), 11)
		bottom.add_child(go)
		bottom.add_child(UiKit.label(tr("SEASON_KEEP"), 8, UiKit.MUTED))
	bottom.add_child(UiKit.spacer())
	bottom.add_child(UiKit.button(tr("CLOSE"), func() -> void: main.close_overlay()))
	v.add_child(bottom)
	UiKit.focus_first(self)


func _card(id: StringName) -> Control:
	var t: Dictionary = Content.TALENTS[id]
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(280, 0)
	var cv := UiKit.vbox(1)
	p.add_child(cv)
	var top := UiKit.hbox(4)
	top.add_child(UiKit.label(tr(String(t["key"])), 11, UiKit.GOLD))
	top.add_child(UiKit.spacer())
	top.add_child(UiKit.label(tr("LEVEL_N") % [GameState.talent(id), Content.talent_max(id)], 9, UiKit.MUTED))
	cv.add_child(top)
	cv.add_child(UiKit.label(tr(String(t["key"]) + "_D"), 9, UiKit.INK))
	var lv := GameState.talent(id)
	if lv >= Content.talent_max(id):
		cv.add_child(UiKit.label(tr("MAXED"), 9, UiKit.MUTED))
	else:
		var b := UiKit.button(tr("TAL_BUY") % int(t["costs"][lv]), func() -> void:
			if GameState.buy_talent(id):
				Audio.play("buy")
				build()
			else:
				Audio.play("no"), 9)
		b.disabled = not GameState.can_buy_talent(id)
		cv.add_child(b)
	return p

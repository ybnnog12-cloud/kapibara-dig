extends Control
## S08 Friends' perch: invite friends with yuzu and choose who rides on your head.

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
	var hv := UiKit.vbox(0)
	hv.add_child(UiKit.label(tr("PERCH_TITLE"), 16, UiKit.GOLD))
	hv.add_child(UiKit.label(tr("PERCH_HELLO"), 10, UiKit.MUTED))
	head.add_child(hv)
	head.add_child(UiKit.spacer())
	var right := UiKit.vbox(0)
	var yz := UiKit.hbox(3)
	yz.add_child(UiKit.icon(Art.yuzu_tex(), 2.0))
	yz.add_child(UiKit.label(str(GameState.yuzu), 14, UiKit.GOLD))
	right.add_child(yz)
	right.add_child(UiKit.label(tr("PERCH_SEATS") % [GameState.riders_seated.size(), GameState.seats()], 10, UiKit.INK))
	head.add_child(right)
	v.add_child(head)
	var row := UiKit.hbox(6)
	v.add_child(row)
	for r: Dictionary in Content.RIDERS:
		row.add_child(_card(r))
	var bottom := UiKit.hbox(6)
	bottom.add_child(UiKit.spacer())
	bottom.add_child(UiKit.button(tr("CLOSE"), func() -> void: main.close_overlay()))
	v.add_child(bottom)
	UiKit.focus_first(self)


func _card(r: Dictionary) -> Control:
	var id: StringName = r["id"]
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(140, 170)
	var v := UiKit.vbox(3)
	card.add_child(v)
	var unlocked := GameState.rider_unlocked(id)
	var owned := GameState.riders_owned.has(id)
	var pic := UiKit.icon(Art.rider_tex(id), 4.0)
	if not unlocked:
		pic.modulate = Color(0.1, 0.1, 0.1, 0.8)
	v.add_child(pic)
	v.add_child(UiKit.label(tr("RIDER_" + String(id)) if unlocked else "???", 12, UiKit.GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	var desc := UiKit.wrap(tr("RIDER_" + String(id) + "_D") if unlocked else tr("PERCH_LOCKED") % int(r["depth"]), 9, UiKit.MUTED, 126)
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	desc.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(desc)
	if not unlocked:
		return card
	var b: Button
	if not owned:
		b = UiKit.button(tr("PERCH_RECRUIT") % int(r["cost"]), func() -> void:
			if GameState.recruit(id):
				Audio.play("buy")
			else:
				Audio.play("no")
			build())
		b.disabled = not GameState.can_afford(int(r["cost"]))
	elif GameState.riders_seated.has(id):
		b = UiKit.button(tr("PERCH_UNSEAT"), func() -> void:
			GameState.unseat(id)
			build())
	elif GameState.riders_seated.size() >= GameState.seats():
		b = UiKit.button(tr("PERCH_FULL"), func() -> void: pass)
		b.disabled = true
	else:
		b = UiKit.button(tr("PERCH_SEAT"), func() -> void:
			GameState.seat(id)
			Audio.play("buy")
			build())
	b.add_theme_font_size_override("font_size", 10)
	v.add_child(b)
	return card

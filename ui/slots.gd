extends Control
## S02 Save slots: continue, new game, delete (with confirm), restore a damaged save.
## Online, the same screen picks which capybara (save) the player brings along.

var main: Node
var online := false
var _confirm := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	Events.language_changed.connect(build)
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	var bg := ColorRect.new()
	bg.color = Color("140e0a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var glow := UiKit.fade_rect(Color(0.55, 0.38, 0.16, 0.22), Color(0, 0, 0, 0), true)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(glow)
	var title := tr("NET_PICK_SLOT") if online else tr("SLOTS_TITLE")
	var sub := tr("NET_PICK_SLOT_D") if online else tr("SLOTS_SUB")
	var v := UiKit.modal(self, Vector2(460, 0), title, sub)
	for s in range(1, SaveManager.SLOTS + 1):
		var card := _slot_card(s)
		v.add_child(card)
		UiKit.pop_in(card, 0.05 * s)
	var row := UiKit.hbox(6)
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_child(UiKit.button(tr("BACK"), func() -> void:
		if online:
			main.show_online()
		else:
			main.show_title(), 10))
	v.add_child(row)
	UiKit.focus_first(self)


func _slot_card(s: int) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	var h := UiKit.hbox(10)
	card.add_child(h)
	var num := UiKit.heading(str(s), 22, Color(UiKit.GOLD, 0.85))
	num.custom_minimum_size.x = 22
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(num)
	var info := UiKit.vbox(1)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(info)
	var p := SaveManager.peek(s)
	match String(p["state"]):
		"empty":
			info.add_child(UiKit.heading(tr("SLOT_N") % s, 12))
			info.add_child(UiKit.label(tr("SLOT_EMPTY"), 9, UiKit.MUTED))
			_center(h, UiKit.button(tr("SLOT_NEW"), func() -> void: main.start_slot(s, true), 11, "primary"))
		"corrupt":
			info.add_child(UiKit.heading(tr("SLOT_N") % s, 12))
			info.add_child(UiKit.label(tr("SLOT_CORRUPT"), 9, UiKit.BAD))
			if SaveManager.has_backup(s):
				_center(h, UiKit.button(tr("SLOT_RESTORE"), func() -> void:
					SaveManager.restore_backup(s)
					build(), 10))
			_center(h, _delete_button(s))
		_:
			var d: Dictionary = p["data"]
			var season := int(d.get("season", 0))
			var head := UiKit.hbox(6)
			head.add_child(UiKit.heading(tr("SLOT_N") % s, 12))
			var chip := PanelContainer.new()
			chip.theme_type_variation = "Chip"
			chip.add_child(UiKit.caps(tr(String(Content.season_def(season)["key"])), 7, UiKit.GOLD))
			chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			head.add_child(chip)
			if bool(d.get("finished", false)):
				var done := PanelContainer.new()
				done.theme_type_variation = "Chip"
				done.add_child(UiKit.caps(tr("SLOT_DONE"), 7, UiKit.GOOD))
				done.size_flags_vertical = Control.SIZE_SHRINK_CENTER
				head.add_child(done)
			info.add_child(head)
			var ch := mini(int(d.get("chapter", 0)), Content.STORY.size() - 1)
			info.add_child(UiKit.label(tr("HUD_CHAPTER_N") % (ch + 1) + " · " + tr(String(Content.STORY[ch]["key"])), 9, UiKit.INK))
			var line := tr("SLOT_INFO") % [int(d.get("depth_record", 0)), UiKit.num(int(d.get("yuzu", 0))), UiKit.fmt_time(float(d.get("playtime_s", 0.0)))]
			info.add_child(UiKit.label(line, 9, UiKit.MUTED))
			_center(h, UiKit.button(tr("NET_BRING") if online else tr("SLOT_CONTINUE"), func() -> void: main.start_slot(s, false), 11, "primary"))
			if not online:
				_center(h, _delete_button(s))
	return card


func _center(h: HBoxContainer, b: Control) -> void:
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	h.add_child(b)


func _delete_button(s: int) -> Button:
	var txt := tr("SLOT_CONFIRM") if _confirm == s else tr("SLOT_DELETE")
	var on_press := func() -> void:
		if _confirm == s:
			SaveManager.delete_slot(s)
			_confirm = -1
		else:
			_confirm = s
		build()
	return UiKit.button(txt, on_press, 10, "danger" if _confirm == s else "")

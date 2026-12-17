extends Control
## S07 Pause: resume, field journal, settings, online play, save and quit.
## Online the world keeps running; the card says so.

var main: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	Net.peers_changed.connect(build)
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	var sub := tr("PAUSE_SUB") % [UiKit.fmt_time(GameState.playtime), GameState.depth_record, UiKit.num(GameState.yuzu)]
	var v := UiKit.modal(self, Vector2(280, 0), tr("PAUSE_TITLE"), sub)
	var resume := UiKit.button(tr("PAUSE_RESUME"), func() -> void: main.close_overlay(), 12, "primary")
	v.add_child(resume)
	v.add_child(UiKit.button(tr("JOURNAL_TITLE"), func() -> void: main.open_overlay("journal"), 11))
	v.add_child(UiKit.button(tr("TITLE_SETTINGS"), func() -> void: main.open_overlay("settings"), 11))
	# online
	v.add_child(UiKit.divider())
	if Net.online():
		var head := UiKit.hbox(6)
		head.add_child(UiKit.caps(tr("NET_PLAYERS") % Net.player_count(), 7, UiKit.TEAL))
		head.add_child(UiKit.spacer())
		head.add_child(UiKit.caps(tr("NET_LIVE"), 7, UiKit.GOOD))
		v.add_child(head)
		var ids := Net.players.keys()
		ids.sort()
		for id: int in ids:
			var row := UiKit.hbox(6)
			var dot := ColorRect.new()
			dot.color = Net.color_of(id)
			dot.custom_minimum_size = Vector2(6, 6)
			dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			row.add_child(dot)
			row.add_child(UiKit.label(Net.name_of(id) + ("  (%s)" % tr("NET_HOST_TAG") if id == 1 else ""), 10))
			v.add_child(row)
		if Net.is_host():
			var ips := Net.local_addresses()
			v.add_child(UiKit.wrap(tr("NET_YOUR_ADDR") % [", ".join(ips) if not ips.is_empty() else "127.0.0.1", Net.port], 9, UiKit.MUTED, 250))
		v.add_child(UiKit.button(tr("NET_DISCONNECT"), func() -> void:
			if Net.is_guest():
				main.save_and_quit_to_title()
			else:
				Net.leave()
				main.close_overlay(), 10, "danger"))
	else:
		v.add_child(UiKit.button(tr("NET_OPEN"), func() -> void:
			main.host_current()
			build(), 11))
	v.add_child(UiKit.divider())
	v.add_child(UiKit.button(tr("PAUSE_SAVE_QUIT"), func() -> void: main.save_and_quit_to_title(), 10))
	resume.grab_focus.call_deferred()

extends Control
## Online play: pick a name, then host your own world or join a friend's by address.
## With `connecting` set it shows a waiting card while the guest connects.

var main: Node
var connecting := ""
var _name: LineEdit
var _ip: LineEdit
var _spin: Control
var _t := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	Events.language_changed.connect(build)
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	_backdrop()
	if connecting != "":
		_build_waiting()
		return
	var v := UiKit.modal(self, Vector2(470, 0), tr("NET_TITLE"), tr("NET_SUB"), Art.rider_tex(&"capybara"))
	var nrow := UiKit.hbox(8)
	var nl := UiKit.caps(tr("NET_NAME"), 8, UiKit.MUTED)
	nl.custom_minimum_size.x = 70
	nl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	nrow.add_child(nl)
	_name = LineEdit.new()
	_name.text = Settings.player_name
	_name.max_length = 16
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.add_theme_font_size_override("font_size", 11)
	nrow.add_child(_name)
	v.add_child(nrow)
	var cards := UiKit.hbox(8)
	v.add_child(cards)
	# host
	var hc := PanelContainer.new()
	hc.theme_type_variation = "Card"
	hc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_child(hc)
	var hv := UiKit.vbox(4)
	hc.add_child(hv)
	hv.add_child(UiKit.caps(tr("NET_HOST_CAPS"), 7, UiKit.GOLD))
	hv.add_child(UiKit.heading(tr("NET_HOST"), 13))
	hv.add_child(UiKit.wrap(tr("NET_HOST_D"), 9, UiKit.MUTED, 190))
	var ips := Net.local_addresses()
	var addr := ", ".join(ips) if not ips.is_empty() else "127.0.0.1"
	hv.add_child(UiKit.wrap(tr("NET_YOUR_ADDR") % [addr, Net.PORT], 9, UiKit.INK, 190))
	hv.add_child(UiKit.gap(2))
	var hb := UiKit.button(tr("NET_HOST"), _host, 11, "primary")
	hv.add_child(hb)
	# join
	var jc := PanelContainer.new()
	jc.theme_type_variation = "Card"
	jc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cards.add_child(jc)
	var jv := UiKit.vbox(4)
	jc.add_child(jv)
	jv.add_child(UiKit.caps(tr("NET_JOIN_CAPS"), 7, UiKit.TEAL))
	jv.add_child(UiKit.heading(tr("NET_JOIN"), 13))
	jv.add_child(UiKit.wrap(tr("NET_JOIN_D"), 9, UiKit.MUTED, 190))
	_ip = LineEdit.new()
	_ip.text = Settings.last_ip
	_ip.placeholder_text = "192.168.1.20"
	_ip.add_theme_font_size_override("font_size", 11)
	_ip.text_submitted.connect(func(_t: String) -> void: _join())
	jv.add_child(_ip)
	var jb := UiKit.button(tr("NET_JOIN"), _join, 11)
	jv.add_child(jb)
	if main and main.get("title_message") != "":
		var err := UiKit.wrap(str(main.get("title_message")), 9, UiKit.BAD, 400)
		v.add_child(err)
		main.set("title_message", "")
	v.add_child(UiKit.wrap(tr("NET_TIP"), 8, UiKit.DIM, 440))
	var back := UiKit.hbox(6)
	back.alignment = BoxContainer.ALIGNMENT_END
	back.add_child(UiKit.button(tr("BACK"), func() -> void: main.show_title(), 10))
	v.add_child(back)
	hb.grab_focus.call_deferred()


func _backdrop() -> void:
	var bg := ColorRect.new()
	bg.color = Color("140e0a")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var glow := UiKit.fade_rect(Color(0.55, 0.38, 0.16, 0.22), Color(0, 0, 0, 0), true)
	glow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(glow)


func _save_fields() -> void:
	var n := _name.text.strip_edges().left(16)
	if n != "":
		Settings.player_name = n
	if _ip:
		Settings.last_ip = _ip.text.strip_edges()
	Settings.save()


func _host() -> void:
	_save_fields()
	main.plan_online({"mode": "host"})


func _join() -> void:
	_save_fields()
	var ip := _ip.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	main.plan_online({"mode": "join", "ip": ip})


func _build_waiting() -> void:
	var v := UiKit.modal(self, Vector2(300, 0), tr("NET_CONNECTING"), connecting)
	_spin = Control.new()
	_spin.custom_minimum_size = Vector2(0, 40)
	_spin.draw.connect(func() -> void:
		var c := Vector2(_spin.size.x * 0.5, 20)
		_spin.draw_arc(c, 13, 0, TAU, 40, Color(1, 1, 1, 0.1), 3.0, true)
		_spin.draw_arc(c, 13, _t * 5.0, _t * 5.0 + 1.8, 24, UiKit.GOLD, 3.0, true))
	v.add_child(_spin)
	var b := UiKit.button(tr("CANCEL"), func() -> void:
		Net.leave()
		main.show_online(), 10)
	v.add_child(b)


func _process(delta: float) -> void:
	_t += delta
	if _spin:
		_spin.queue_redraw()

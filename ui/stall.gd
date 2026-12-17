extends Control
## S06 The Heron's stall: sell everything, buy upgrades and clay plugs.

var main: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	process_mode = Node.PROCESS_MODE_ALWAYS
	build()


func build() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	var focus_name: String = String(focused.name) if focused and is_ancestor_of(focused) else ""
	for c in get_children():
		c.queue_free()
	var v := UiKit.modal(self, Vector2(600, 320))
	var head := UiKit.hbox(8)
	head.add_child(UiKit.icon(Art.heron_tex(), 2.0))
	var hv := UiKit.vbox(0)
	hv.add_child(UiKit.label(tr("STALL_TITLE"), 16, UiKit.GOLD))
	hv.add_child(UiKit.label(tr("STALL_HELLO"), 10, UiKit.MUTED))
	head.add_child(hv)
	head.add_child(UiKit.spacer())
	var yz := UiKit.hbox(3)
	yz.add_child(UiKit.icon(Art.yuzu_tex(), 2.0))
	yz.add_child(UiKit.label(tr("STALL_YUZU") % GameState.yuzu, 14, UiKit.GOLD))
	head.add_child(yz)
	v.add_child(head)

	var cols := UiKit.hbox(10)
	v.add_child(cols)
	# left: the bag
	var left := UiKit.vbox(3)
	left.custom_minimum_size.x = 190
	cols.add_child(left)
	left.add_child(UiKit.label(tr("STALL_BAG"), 12, UiKit.INK))
	var bag_scroll := ScrollContainer.new()
	bag_scroll.custom_minimum_size = Vector2(190, 175)
	bag_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(bag_scroll)
	var list := UiKit.vbox(2)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_scroll.add_child(list)
	if GameState.bag.is_empty():
		list.add_child(UiKit.label(tr("STALL_EMPTY"), 10, UiKit.MUTED))
	for id: StringName in GameState.bag:
		var row := UiKit.hbox(4)
		row.add_child(UiKit.icon(Art.find_icon(id), 1.5))
		var nl := UiKit.label(tr("FIND_" + String(id)), 10)
		nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nl.clip_text = true
		row.add_child(nl)
		var n := int(GameState.bag[id])
		row.add_child(UiKit.label("×%d" % n, 10, UiKit.MUTED))
		row.add_child(UiKit.label(str(n * GameState.find_price(id)), 10, UiKit.GOLD))
		list.add_child(row)
	var sell := UiKit.button(tr("STALL_SELL_ALL") % GameState.bag_value(), func() -> void:
		if GameState.bag_count() > 0:
			GameState.sell_all()
			Audio.play("sell")
			build())
	sell.name = "Sell"
	sell.disabled = GameState.bag_count() == 0
	left.add_child(sell)

	# right: upgrades
	var right := UiKit.vbox(3)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	right.add_child(UiKit.label(tr("STALL_UPGRADES"), 12, UiKit.INK))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(380, 196)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(grid)
	for kind: StringName in Content.UPGRADE_ORDER:
		grid.add_child(_upgrade_card(kind))
	grid.add_child(_plug_card())
	var dh := UiKit.label(tr("STALL_DECOR"), 12, UiKit.GOLD)
	grid.add_child(dh)
	grid.add_child(Control.new())
	if GameState.bath_stage < 1:
		grid.add_child(UiKit.wrap(tr("STALL_DECOR_LOCKED"), 9, UiKit.MUTED, 170))
	else:
		for d: Dictionary in Content.DECOR:
			grid.add_child(_decor_card(d))

	var bottom := UiKit.hbox(6)
	bottom.add_child(UiKit.spacer())
	bottom.add_child(UiKit.button(tr("CLOSE"), func() -> void: main.close_overlay()))
	v.add_child(bottom)
	var refocus: Node = find_child(focus_name, true, false) if focus_name != "" else null
	if refocus is Button and not (refocus as Button).disabled:
		(refocus as Button).grab_focus.call_deferred()
	else:
		UiKit.focus_first(self)


func _desc(kind: StringName) -> String:
	var lv := GameState.level(kind)
	var mx := Content.upgrade_max(kind)
	var cur: Variant = Content.upgrade_value(kind, lv)
	var nxt: Variant = Content.upgrade_value(kind, mini(lv + 1, mx))
	var key: String = Content.UPGRADES[kind]["key"] + "_D"
	if kind == &"dig":
		if lv >= mx:
			return tr("UP_DIG_MAXED")
		var names: Array[String] = []
		for t in Content.TILE_COUNT:
			var d: Dictionary = Content.TILES[t]
			if bool(d["breakable"]) and int(d["tier"]) == lv + 1:
				names.append(tr(d["key"]))
		return tr(key) % [_num(cur), _num(nxt), ", ".join(names)]
	if kind == &"basket":
		return tr(key) % _num(nxt)
	if lv >= mx:
		return tr(key) % [_num(cur), _num(cur)]
	return tr(key) % [_num(cur), _num(nxt)]


func _num(v: Variant) -> String:
	if v is float and is_equal_approx(v, round(v)):
		return str(int(v))
	return str(v)


func _upgrade_card(kind: StringName) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(184, 0)
	var v := UiKit.vbox(1)
	card.add_child(v)
	var lv := GameState.level(kind)
	var mx := Content.upgrade_max(kind)
	var top := UiKit.hbox(4)
	top.add_child(UiKit.label(tr(Content.UPGRADES[kind]["key"]), 11, UiKit.GOLD))
	top.add_child(UiKit.spacer())
	top.add_child(UiKit.label(tr("STALL_LEVEL") % [lv, mx], 9, UiKit.MUTED))
	v.add_child(top)
	v.add_child(UiKit.wrap(_desc(kind), 9, UiKit.MUTED, 170))
	var cost := GameState.next_upgrade_cost(kind)
	var b: Button
	if cost < 0:
		b = UiKit.button(tr("STALL_MAX"), func() -> void: pass, 10)
		b.disabled = true
	else:
		var buy := func() -> void:
			if GameState.buy_upgrade(kind):
				Audio.play("buy")
				main.on_upgrade_bought()
			else:
				Audio.play("no")
			build()
		b = UiKit.button(tr("STALL_BUY") % cost, buy, 10)
		b.disabled = not GameState.can_afford(cost)
	b.name = "Buy_" + String(kind)
	v.add_child(b)
	return card


func _decor_card(d: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(184, 0)
	var v := UiKit.vbox(1)
	card.add_child(v)
	v.add_child(UiKit.label(tr(d["key"]), 11, UiKit.GOLD))
	var id: StringName = d["id"]
	var b: Button
	if GameState.decor.has(id):
		b = UiKit.button(tr("STALL_OWNED"), func() -> void: pass, 10)
		b.disabled = true
	else:
		var buy := func() -> void:
			if GameState.buy_decor(id):
				Audio.play("buy")
			else:
				Audio.play("no")
			build()
		b = UiKit.button(tr("STALL_BUY") % int(d["cost"]), buy, 10)
		b.disabled = not GameState.can_afford(int(d["cost"]))
	b.name = "Decor_" + String(id)
	v.add_child(b)
	return card


func _plug_card() -> Control:
	var card := PanelContainer.new()
	card.theme_type_variation = "Card"
	card.custom_minimum_size = Vector2(184, 0)
	var v := UiKit.vbox(1)
	card.add_child(v)
	var top := UiKit.hbox(4)
	top.add_child(UiKit.icon(Art.plug_tex(), 1.5))
	top.add_child(UiKit.label(tr("STALL_PLUG"), 11, UiKit.GOLD))
	v.add_child(top)
	v.add_child(UiKit.wrap(tr("STALL_PLUG_DESC") % [GameState.plugs, Content.PLUG_MAX], 9, UiKit.MUTED, 170))
	var buy := func() -> void:
		if GameState.buy_plug():
			Audio.play("buy")
		build()
	var b := UiKit.button(tr("STALL_BUY") % Content.PLUG_COST, buy, 10)
	b.name = "Buy_plug"
	b.disabled = GameState.plugs >= Content.PLUG_MAX or not GameState.can_afford(Content.PLUG_COST)
	v.add_child(b)
	return card

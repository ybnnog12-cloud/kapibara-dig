class_name UiKit
extends RefCounted
## Shared look for the code-built UI: fonts, colours, the theme and small builders.
##
## Style: warm dark glass. Panels are translucent espresso with a hairline light border and a
## soft drop shadow; primary actions are solid yuzu gold; text is set in Noto Sans, headings in
## Noto Sans Display and the logo in Noto Serif Display. Everything is vector (StyleBoxFlat and
## fonts), so it stays crisp at any window size.

const INK := Color("f6efe4")
const MUTED := Color("c2b199")
const DIM := Color("8f806c")
const GOLD := Color("f2c14e")
const GOLD_DEEP := Color("c98a1e")
const TEAL := Color("5fc7c2")
const BAD := Color("ee7f63")
const GOOD := Color("9bd27a")
const PANEL := Color(0.085, 0.064, 0.05, 0.94)
const PANEL_EDGE := Color(1.0, 0.86, 0.62, 0.18)
const DARK_TEXT := Color("2a1a0c")

static var _theme: Theme
static var _fonts: Dictionary = {}


static func font(kind: String) -> Font:
	if _fonts.has(kind):
		return _fonts[kind]
	var f: Font
	if kind == "caps":
		var fv := FontVariation.new()
		fv.base_font = font("bold")
		fv.spacing_glyph = 1
		f = fv
	else:
		var path: String = {
			"body": "res://assets/fonts/NotoSans-Regular.ttf",
			"bold": "res://assets/fonts/NotoSans-Bold.ttf",
			"display": "res://assets/fonts/NotoSansDisplay-Bold.ttf",
			"serif": "res://assets/fonts/NotoSerifDisplay-Bold.ttf",
		}.get(kind, "res://assets/fonts/NotoSans-Regular.ttf")
		f = load(path)
	_fonts[kind] = f
	return f


static func theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font = font("body")
	t.default_font_size = 11
	# panels
	var panel := box(PANEL, PANEL_EDGE, 1, 10)
	panel.shadow_color = Color(0, 0, 0, 0.45)
	panel.shadow_size = 12
	panel.shadow_offset = Vector2(0, 4)
	_pad(panel, 14, 12)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_stylebox("panel", "Panel", panel)
	var card := box(Color(1.0, 0.94, 0.84, 0.045), Color(1.0, 0.9, 0.7, 0.09), 1, 8)
	_pad(card, 9, 7)
	t.set_type_variation("Card", "PanelContainer")
	t.set_stylebox("panel", "Card", card)
	var card_hi := box(Color(0.95, 0.76, 0.31, 0.12), Color(GOLD, 0.55), 1, 8)
	_pad(card_hi, 9, 7)
	t.set_type_variation("CardHi", "PanelContainer")
	t.set_stylebox("panel", "CardHi", card_hi)
	var chip := box(Color(0, 0, 0, 0.42), Color(1, 1, 1, 0.1), 1, 6)
	_pad(chip, 6, 2)
	t.set_type_variation("Chip", "PanelContainer")
	t.set_stylebox("panel", "Chip", chip)
	var hud := box(Color(0.06, 0.045, 0.035, 0.62), Color(1, 0.9, 0.7, 0.1), 1, 9)
	_pad(hud, 9, 6)
	t.set_type_variation("Hud", "PanelContainer")
	t.set_stylebox("panel", "Hud", hud)
	# text
	t.set_color("font_color", "Label", INK)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.55))
	t.set_constant("shadow_offset_x", "Label", 0)
	t.set_constant("shadow_offset_y", "Label", 1)
	t.set_color("default_color", "RichTextLabel", INK)
	t.set_font("normal_font", "RichTextLabel", font("body"))
	t.set_font("bold_font", "RichTextLabel", font("bold"))
	# buttons: quiet glass by default
	var bn := box(Color(1.0, 0.95, 0.86, 0.075), Color(1.0, 0.9, 0.72, 0.17), 1, 8)
	var bh := box(Color(0.95, 0.76, 0.31, 0.2), Color(GOLD, 0.85), 1, 8)
	var bp := box(Color(0, 0, 0, 0.3), Color(GOLD, 0.9), 1, 8)
	var bd := box(Color(1, 1, 1, 0.025), Color(1, 1, 1, 0.06), 1, 8)
	var bf := box(Color(0, 0, 0, 0), GOLD, 2, 9)
	bf.expand_margin_left = 2
	bf.expand_margin_right = 2
	bf.expand_margin_top = 2
	bf.expand_margin_bottom = 2
	for s: StyleBoxFlat in [bn, bh, bp, bd]:
		_pad(s, 12, 5)
	bp.content_margin_top = 6
	bp.content_margin_bottom = 4
	t.set_stylebox("normal", "Button", bn)
	t.set_stylebox("hover", "Button", bh)
	t.set_stylebox("pressed", "Button", bp)
	t.set_stylebox("hover_pressed", "Button", bp)
	t.set_stylebox("disabled", "Button", bd)
	t.set_stylebox("focus", "Button", bf)
	t.set_font("font", "Button", font("display"))
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_focus_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", GOLD)
	t.set_color("font_hover_pressed_color", "Button", GOLD)
	t.set_color("font_disabled_color", "Button", DIM)
	# primary: solid gold with a darker lip
	t.set_type_variation("Primary", "Button")
	var pn := box(GOLD, GOLD_DEEP, 0, 8)
	pn.border_width_bottom = 3
	var ph := box(Color("ffd56e"), GOLD_DEEP, 0, 8)
	ph.border_width_bottom = 3
	var pp := box(GOLD_DEEP, GOLD_DEEP, 0, 8)
	var pd := box(Color(GOLD, 0.25), Color(GOLD_DEEP, 0.25), 0, 8)
	pd.border_width_bottom = 3
	for s: StyleBoxFlat in [pn, ph, pp, pd]:
		_pad(s, 14, 5)
	pn.content_margin_bottom = 4
	ph.content_margin_bottom = 4
	pp.content_margin_top = 7
	pp.content_margin_bottom = 5
	pd.content_margin_bottom = 4
	t.set_stylebox("normal", "Primary", pn)
	t.set_stylebox("hover", "Primary", ph)
	t.set_stylebox("pressed", "Primary", pp)
	t.set_stylebox("hover_pressed", "Primary", pp)
	t.set_stylebox("disabled", "Primary", pd)
	for c in ["font_color", "font_hover_color", "font_focus_color", "font_pressed_color", "font_hover_pressed_color"]:
		t.set_color(c, "Primary", DARK_TEXT)
	t.set_color("font_disabled_color", "Primary", Color(DARK_TEXT, 0.5))
	t.set_color("font_shadow_color", "Primary", Color(0, 0, 0, 0))
	# danger
	t.set_type_variation("Danger", "Button")
	var dn := box(Color(BAD, 0.16), Color(BAD, 0.6), 1, 8)
	var dh := box(Color(BAD, 0.32), BAD, 1, 8)
	_pad(dn, 12, 5)
	_pad(dh, 12, 5)
	t.set_stylebox("normal", "Danger", dn)
	t.set_stylebox("hover", "Danger", dh)
	t.set_stylebox("pressed", "Danger", dh)
	t.set_color("font_color", "Danger", Color("ffd2c6"))
	t.set_color("font_hover_color", "Danger", Color.WHITE)
	# tabs (flat buttons used as tabs)
	t.set_type_variation("Tab", "Button")
	var tn := box(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0, 6)
	var ta := box(Color(1, 0.95, 0.86, 0.08), GOLD, 0, 6)
	ta.border_width_bottom = 2
	for s: StyleBoxFlat in [tn, ta]:
		_pad(s, 10, 4)
	t.set_stylebox("normal", "Tab", tn)
	t.set_stylebox("hover", "Tab", ta)
	t.set_stylebox("pressed", "Tab", ta)
	t.set_color("font_color", "Tab", MUTED)
	t.set_color("font_pressed_color", "Tab", GOLD)
	# bars
	var bar_bg := box(Color(0, 0, 0, 0.5), Color(1, 1, 1, 0.08), 1, 5)
	t.set_stylebox("background", "ProgressBar", bar_bg)
	t.set_stylebox("fill", "ProgressBar", box(GOOD, Color(0, 0, 0, 0), 0, 5))
	t.set_color("font_color", "ProgressBar", INK)
	t.set_font_size("font_size", "ProgressBar", 9)
	# sliders
	var sb := box(Color(0, 0, 0, 0.45), Color(1, 1, 1, 0.08), 1, 4)
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	t.set_stylebox("slider", "HSlider", sb)
	t.set_stylebox("grabber_area", "HSlider", box(Color(GOLD, 0.75), Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(GOLD, Color(0, 0, 0, 0), 0, 4))
	t.set_icon("grabber", "HSlider", _circle_tex(14, Color.WHITE, GOLD_DEEP))
	t.set_icon("grabber_highlight", "HSlider", _circle_tex(14, Color("fff4d6"), GOLD))
	t.set_color("font_color", "CheckButton", INK)
	t.set_color("font_hover_color", "CheckButton", Color.WHITE)
	t.set_stylebox("focus", "CheckButton", bf)
	t.set_stylebox("focus", "HSlider", bf)
	# text input
	var le := box(Color(0, 0, 0, 0.4), Color(1, 1, 1, 0.14), 1, 7)
	_pad(le, 9, 5)
	var lf := box(Color(0, 0, 0, 0.5), GOLD, 1, 7)
	_pad(lf, 9, 5)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", lf)
	t.set_stylebox("read_only", "LineEdit", le)
	t.set_color("font_color", "LineEdit", INK)
	t.set_color("font_placeholder_color", "LineEdit", DIM)
	t.set_color("caret_color", "LineEdit", GOLD)
	t.set_color("selection_color", "LineEdit", Color(GOLD, 0.35))
	# scrollbars
	var sc := box(Color(0, 0, 0, 0.2), Color(0, 0, 0, 0), 0, 3)
	sc.content_margin_left = 3
	sc.content_margin_right = 3
	t.set_stylebox("scroll", "VScrollBar", sc)
	t.set_stylebox("grabber", "VScrollBar", box(Color(1, 1, 1, 0.2), Color(0, 0, 0, 0), 0, 3))
	t.set_stylebox("grabber_highlight", "VScrollBar", box(Color(GOLD, 0.6), Color(0, 0, 0, 0), 0, 3))
	t.set_stylebox("grabber_pressed", "VScrollBar", box(GOLD, Color(0, 0, 0, 0), 0, 3))
	var line := StyleBoxLine.new()
	line.color = Color(1, 0.9, 0.7, 0.12)
	line.thickness = 1
	t.set_stylebox("separator", "HSeparator", line)
	t.set_constant("separation", "HSeparator", 6)
	_theme = t
	return t


static func box(bg: Color, edge: Color, bw: int, radius: int) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = edge
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.anti_aliasing = true
	s.corner_detail = 10
	return s


## Kept for older callers.
static func _box(bg: Color, edge: Color, bw: int, radius: int) -> StyleBoxFlat:
	return box(bg, edge, bw, radius)


static func _pad(s: StyleBox, h: float, v: float) -> void:
	s.content_margin_left = h
	s.content_margin_right = h
	s.content_margin_top = v
	s.content_margin_bottom = v


static func _circle_tex(d: int, fill: Color, edge: Color) -> ImageTexture:
	var img := Image.create(d, d, false, Image.FORMAT_RGBA8)
	var r := d * 0.5
	for y in d:
		for x in d:
			var dist := Vector2(x + 0.5 - r, y + 0.5 - r).length()
			var a := clampf(r - dist, 0.0, 1.0)
			var c := fill.lerp(edge, clampf(dist - (r - 2.5), 0.0, 1.0))
			img.set_pixel(x, y, Color(c, a))
	return ImageTexture.create_from_image(img)


# ---------------- builders ----------------

static func label(text: String, size: int = 11, color: Color = INK, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.horizontal_alignment = align
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


## Bold display face for titles and numbers.
static func heading(text: String, size: int = 16, color: Color = INK, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := label(text, size, color, align)
	l.add_theme_font_override("font", font("display"))
	return l


## Small spaced capitals for section labels ("CAPÍTULO 3", "MEJORAS").
static func caps(text: String, size: int = 8, color: Color = GOLD, align: int = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := label(text.to_upper(), size, color, align)
	l.add_theme_font_override("font", font("caps"))
	return l


## HUD text drawn over the 3D view: a soft outline keeps it readable on any background.
static func outlined(l: Label, size: int = 4) -> Label:
	l.add_theme_constant_override("outline_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.5))
	return l


static func wrap(text: String, size: int = 10, color: Color = MUTED, min_w: float = 100.0) -> Label:
	var l := label(text, size, color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = min_w
	return l


## kind: "" quiet glass, "primary" gold, "danger" red, "tab".
static func button(text: String, cb: Callable, size: int = 11, kind: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	match kind:
		"primary": b.theme_type_variation = "Primary"
		"danger": b.theme_type_variation = "Danger"
		"tab": b.theme_type_variation = "Tab"
	b.pressed.connect(func() -> void:
		Audio.play("ui")
		cb.call())
	hover_motion(b)
	return b


## A light lift on hover/focus and a tick of sound, so buttons feel alive.
static func hover_motion(b: Control) -> void:
	b.resized.connect(func() -> void: b.pivot_offset = b.size * 0.5)
	var lift := func(on: bool) -> void:
		if not b.is_inside_tree() or (b is Button and (b as Button).disabled):
			return
		var tw := b.create_tween()
		tw.set_trans(Tween.TRANS_BACK if on else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(b, "scale", Vector2.ONE * (1.035 if on else 1.0), 0.14 if on else 0.1)
		if on:
			Audio.play("ui", 1.7, -22.0)
	b.mouse_entered.connect(lift.bind(true))
	b.mouse_exited.connect(lift.bind(false))
	b.focus_entered.connect(lift.bind(true))
	b.focus_exited.connect(lift.bind(false))


## A keyboard key drawn as a small keycap.
static func key_badge(text: String, size: int = 9) -> PanelContainer:
	var p := PanelContainer.new()
	var s := box(Color(0.96, 0.93, 0.86, 0.95), Color(0, 0, 0, 0.35), 0, 4)
	s.border_width_bottom = 2
	s.content_margin_left = 4
	s.content_margin_right = 4
	s.content_margin_top = 0
	s.content_margin_bottom = 0
	p.add_theme_stylebox_override("panel", s)
	var l := label(text, size, DARK_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	l.add_theme_font_override("font", font("display"))
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0))
	l.custom_minimum_size.x = 8
	l.name = "Key"
	p.add_child(l)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


static func icon(tex: Texture2D, scale: float = 2.0) -> TextureRect:
	var r := TextureRect.new()
	r.texture = tex
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	# rendered icons are 128 px; size them like the old 8 px art so layouts keep their rhythm
	var small := tex != null and tex.get_width() <= 32
	r.custom_minimum_size = (tex.get_size() if small else Vector2(9, 9)) * scale
	r.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if small else CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


static func vbox(sep: int = 4) -> VBoxContainer:
	var b := VBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func hbox(sep: int = 4) -> HBoxContainer:
	var b := HBoxContainer.new()
	b.add_theme_constant_override("separation", sep)
	return b


static func divider() -> HSeparator:
	return HSeparator.new()


## A soft radial dimmer: darker at the edges, so the panel reads as lit from the centre.
static func dimmer(alpha: float = 0.62) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, Color(0.02, 0.015, 0.01, alpha * 0.5))
	g.set_color(1, Color(0.02, 0.015, 0.01, alpha))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.05, 1.05)
	gt.width = 128
	gt.height = 72
	var r := TextureRect.new()
	r.texture = gt
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


## A linear fade (title screens, HUD backdrops).
static func fade_rect(from: Color, to: Color, vertical: bool = false) -> TextureRect:
	var g := Gradient.new()
	g.set_color(0, from)
	g.set_color(1, to)
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1) if vertical else Vector2(1, 0)
	gt.width = 64
	gt.height = 64
	var r := TextureRect.new()
	r.texture = gt
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r


## Full-screen dimmer with a centred panel that pops in. With a title, a header is drawn:
## optional icon, title, subtitle and a hairline. Returns the panel's content box.
static func modal(parent: Control, min_size: Vector2, title: String = "", subtitle: String = "", icon_tex: Texture2D = null) -> VBoxContainer:
	# screens are plain Controls: make sure the one hosting the modal spans the whole view
	if parent.size.x < 2.0 and parent.anchor_right == 0.0:
		parent.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	parent.add_child(dimmer())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(center)
	var panel := PanelContainer.new()
	panel.custom_minimum_size = min_size
	center.add_child(panel)
	var v := vbox(7)
	panel.add_child(v)
	if title != "":
		var head := hbox(8)
		if icon_tex:
			head.add_child(icon(icon_tex, 2.6))
		var hv := vbox(0)
		hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hv.add_child(heading(title, 17, GOLD))
		if subtitle != "":
			hv.add_child(UiKit.wrap(subtitle, 9, MUTED, 120))
		head.add_child(hv)
		v.add_child(head)
		v.add_child(divider())
	pop_in(panel)
	return v


## Fades and scales a control in (menus, cards).
static func pop_in(c: Control, delay: float = 0.0) -> void:
	c.modulate.a = 0.0
	var go := func() -> void:
		if not is_instance_valid(c) or not c.is_inside_tree():
			return
		c.pivot_offset = c.size * 0.5
		c.scale = Vector2.ONE * 0.965
		var tw := c.create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(c, "modulate:a", 1.0, 0.2).set_delay(delay)
		tw.tween_property(c, "scale", Vector2.ONE, 0.26).set_delay(delay)
	go.call_deferred()


static func spacer() -> Control:
	var c := Control.new()
	c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func gap(h: float) -> Control:
	var c := Control.new()
	c.custom_minimum_size.y = h
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


static func fmt_time(seconds: float) -> String:
	var s := int(seconds)
	return "%d:%02d" % [s / 3600, (s / 60) % 60] if s >= 3600 else "%d min" % (s / 60)


## 1234567 -> "1.234.567" (es) / "1,234,567" (en)
static func num(n: int) -> String:
	var s := str(absi(n))
	var sep := "." if TranslationServer.get_locale().begins_with("es") else ","
	var out := ""
	while s.length() > 3:
		out = sep + s.right(3) + out
		s = s.left(s.length() - 3)
	return ("-" if n < 0 else "") + s + out


static func focus_first(root: Node) -> void:
	var b := _first_button(root)
	if b:
		b.grab_focus.call_deferred()


static func _first_button(root: Node) -> Button:
	for c in root.get_children():
		if c is Button and not (c as Button).disabled and (c as Button).visible:
			return c
		var found := _first_button(c)
		if found:
			return found
	return null

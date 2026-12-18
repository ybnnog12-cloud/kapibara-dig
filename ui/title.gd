extends Control
## S01 Title: the riverbank at golden hour behind a serif logo, the main menu and drifting pollen.

var main: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme = UiKit.theme()
	Events.language_changed.connect(build)
	build()


func build() -> void:
	for c in get_children():
		c.queue_free()
	var stage := SubViewportContainer.new()
	stage.set_script(preload("res://scripts/showcase3d.gd"))
	stage.set("mode", "title")
	add_child(stage)
	# fade the 3D stage in once its first frames (and shader compiles) are done
	stage.modulate = Color(1, 1, 1, 0)
	var fade := func() -> void:
		for i in 3:
			await RenderingServer.frame_post_draw
		if is_instance_valid(stage):
			create_tween().tween_property(stage, "modulate:a", 1.0, 1.2)
	fade.call()
	var left := UiKit.fade_rect(Color(0.035, 0.025, 0.018, 0.9), Color(0.035, 0.025, 0.018, 0.0))
	left.position = Vector2.ZERO
	left.size = Vector2(400, 360)
	add_child(left)
	var bottom := UiKit.fade_rect(Color(0, 0, 0, 0), Color(0.02, 0.015, 0.01, 0.65), true)
	bottom.position = Vector2(0, 270)
	bottom.size = Vector2(640, 90)
	add_child(bottom)
	add_child(_pollen())

	var v := UiKit.vbox(0)
	v.position = Vector2(40, 40)
	add_child(v)
	var kicker := UiKit.caps(tr("TITLE_KICKER"), 8, Color(UiKit.GOLD, 0.9))
	v.add_child(kicker)
	var logo := UiKit.label(tr("GAME_TITLE_A"), 46, Color("fbe9c6"))
	logo.add_theme_font_override("font", UiKit.font("serif"))
	logo.add_theme_constant_override("outline_size", 8)
	logo.add_theme_color_override("font_outline_color", Color(0.1, 0.06, 0.02, 0.55))
	logo.add_theme_constant_override("shadow_offset_y", 3)
	logo.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.45))
	v.add_child(logo)
	var dig := UiKit.hbox(8)
	var line_l := ColorRect.new()
	line_l.color = Color(UiKit.GOLD, 0.8)
	line_l.custom_minimum_size = Vector2(26, 1)
	line_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dig.add_child(line_l)
	var dl := UiKit.label(tr("GAME_TITLE_B"), 15, UiKit.GOLD)
	var fv := FontVariation.new()
	fv.base_font = UiKit.font("display")
	fv.spacing_glyph = 7
	dl.add_theme_font_override("font", fv)
	dig.add_child(dl)
	var line_r := ColorRect.new()
	line_r.color = Color(UiKit.GOLD, 0.8)
	line_r.custom_minimum_size = Vector2(26, 1)
	line_r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dig.add_child(line_r)
	v.add_child(dig)
	v.add_child(UiKit.gap(8))
	var tag := UiKit.wrap(tr("TITLE_SUB"), 10, Color(UiKit.INK, 0.85), 250)
	v.add_child(tag)
	v.add_child(UiKit.gap(22))
	var buttons := UiKit.vbox(7)
	buttons.custom_minimum_size.x = 196
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	v.add_child(buttons)
	var items := [
		[tr("TITLE_PLAY"), func() -> void: main.show_slots(), "primary"],
		[tr("TITLE_ONLINE"), func() -> void: main.show_online(), ""],
		[tr("TITLE_SETTINGS"), func() -> void: main.show_settings(main.show_title), ""],
		[tr("TITLE_QUIT"), func() -> void: main.quit_game(), ""],
	]
	var i := 0
	for it: Array in items:
		var b := UiKit.button(it[0], it[1], 12, it[2])
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		buttons.add_child(b)
		UiKit.pop_in(b, 0.35 + i * 0.07)
		i += 1
	for c: Control in [kicker, logo, dig, tag]:
		UiKit.pop_in(c, 0.1)
	var ver := UiKit.label("v3.0  ·  Godot + Blender", 8, UiKit.DIM)
	ver.position = Vector2(40, 340)
	add_child(ver)
	var hint := UiKit.label(tr("TITLE_HINT"), 8, Color(UiKit.INK, 0.6), HORIZONTAL_ALIGNMENT_RIGHT)
	hint.position = Vector2(340, 340)
	hint.size = Vector2(280, 12)
	add_child(hint)
	UiKit.focus_first(buttons)


## Pollen and fireflies drifting through the light.
func _pollen() -> CPUParticles2D:
	var p := CPUParticles2D.new()
	p.amount = 40
	p.lifetime = 9.0
	p.preprocess = 9.0
	p.position = Vector2(320, 200)
	p.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	p.emission_rect_extents = Vector2(340, 200)
	p.direction = Vector2(0.4, -1)
	p.spread = 60.0
	p.gravity = Vector2(3, -2)
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 7.0
	p.scale_amount_min = 0.25
	p.scale_amount_max = 0.8
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	for y in 16:
		for x in 16:
			var d := Vector2(x - 7.5, y - 7.5).length() / 7.5
			img.set_pixel(x, y, Color(1, 0.9, 0.6, clampf(1.0 - d, 0.0, 1.0) ** 2))
	p.texture = ImageTexture.create_from_image(img)
	p.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var g := Gradient.new()
	g.set_color(0, Color(1, 0.85, 0.5, 0.0))
	g.add_point(0.2, Color(1, 0.9, 0.55, 0.75))
	g.add_point(0.8, Color(1, 0.9, 0.55, 0.6))
	g.set_color(g.get_point_count() - 1, Color(1, 0.85, 0.5, 0.0))
	p.color_ramp = g
	var mat := CanvasItemMaterial.new()
	mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	p.material = mat
	return p

class_name Art
extends RefCounted
## Procedural pixel art: every texture in the game is drawn here, in code.

const T := preload("res://autoload/content.gd").T
const VARIANTS := 4

static var _cache: Dictionary = {}


static func _tex(img: Image) -> ImageTexture:
	return ImageTexture.create_from_image(img)


## Pixel-string sprite: each char maps to a colour in the palette, '.' is transparent.
static func from_rows(rows: Array, pal: Dictionary, scale: int = 1) -> Image:
	var hgt := rows.size()
	var wid := 0
	for r: String in rows:
		wid = maxi(wid, r.length())
	var img := Image.create(wid * scale, hgt * scale, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in hgt:
		var row: String = rows[y]
		for x in row.length():
			var ch := row[x]
			if ch == "." or not pal.has(ch):
				continue
			for sy in scale:
				for sx in scale:
					img.set_pixel(x * scale + sx, y * scale + sy, pal[ch])
	return img


# ---------------- terrain ----------------

## Atlas: column = tile id, rows 0..3 = variants, rows 4..7 = back-wall variants.
static func tile_atlas() -> ImageTexture:
	if _cache.has("atlas"):
		return _cache["atlas"]
	var img := Image.create(Content.TILE_COUNT * 16, VARIANTS * 2 * 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for t in Content.TILE_COUNT:
		if t == T.AIR:
			continue
		for v in VARIANTS:
			_draw_tile(img, t * 16, v * 16, t, v, false)
			_draw_tile(img, t * 16, (v + VARIANTS) * 16, t, v, true)
	var tex := _tex(img)
	_cache["atlas"] = tex
	return tex


## Baked terrain textures (tools/textures/bake_textures.py) as texture arrays.
## Layer = tile * VARIANTS + variant. Returns [albedo, normal].
static func terrain_arrays() -> Array:
	if _cache.has("terrain_arrays"):
		return _cache["terrain_arrays"]
	var out := []
	for path: String in ["res://assets/textures/terrain_albedo.png", "res://assets/textures/terrain_normal.png"]:
		# imported as a plain Image: no needless copy of the whole atlas on the GPU
		var res: Resource = load(path)
		var src: Image = res as Image if res is Image else (res as Texture2D).get_image()
		src = src.duplicate() as Image
		src.decompress()
		src.convert(Image.FORMAT_RGBA8)
		var size := src.get_height() / VARIANTS
		# low quality (weak integrated GPUs): half-size tiles, a quarter of the memory
		var want := size if Settings.quality >= 1 or size <= 256 else size / 2
		var layers: Array[Image] = []
		for t in Content.TILE_COUNT:
			for v in VARIANTS:
				var img := src.get_region(Rect2i(t * size, v * size, size, size))
				if want != size:
					img.resize(want, want, Image.INTERPOLATE_LANCZOS)
				img.generate_mipmaps()
				layers.append(img)
		var arr := Texture2DArray.new()
		arr.create_from_images(layers)
		out.append(arr)
	_cache["terrain_arrays"] = out
	return out


static func terrain_layer(t: int, v: int) -> int:
	return t * VARIANTS + v


static func lawn_textures() -> Array:
	if not _cache.has("lawn"):
		_cache["lawn"] = [load("res://assets/textures/lawn_albedo.png"), load("res://assets/textures/lawn_normal.png")]
	return _cache["lawn"]


static func _draw_tile(img: Image, ox: int, oy: int, t: int, v: int, back: bool) -> void:
	var def: Dictionary = Content.TILES[t]
	var c1: Color = def["col"]
	var c2: Color = def["col2"]
	if back:
		c1 = c1.darkened(0.62)
		c2 = c2.darkened(0.62)
	var rng := RandomNumberGenerator.new()
	rng.seed = t * 1000 + v * 17 + (99 if back else 0)
	for y in 16:
		for x in 16:
			var n := rng.randf()
			var c := c1.lerp(c2, n * 0.6)
			if n > 0.94:
				c = c2.lightened(0.08)
			elif n < 0.05:
				c = c1.darkened(0.18)
			if not back and (x == 15 or y == 15):
				c = c.darkened(0.12)
			img.set_pixel(ox + x, oy + y, c)
	if back:
		return
	match t:
		T.GRASS:
			var g1 := Color("5f9e45")
			var g2 := Color("7cc35a")
			for x in 16:
				var gh := 3 + rng.randi_range(0, 1)
				for y in gh:
					img.set_pixel(ox + x, oy + y, g2 if y == 0 or rng.randf() < 0.3 else g1)
				if rng.randf() < 0.35:
					img.set_pixel(ox + x, oy + gh, g1.darkened(0.2))
		T.PACKED:
			# full grass: used as the top face of grass blocks and for the garden lawn
			_grass_fill(img, ox, oy, rng)
		T.ROOTS:
			for i in 2 + v % 2:
				var y := rng.randi_range(2, 13)
				var col := Color("c9a36b") if i == 0 else Color("a8844f")
				for x in 16:
					img.set_pixel(ox + x, oy + clampi(y, 0, 15), col)
					if rng.randf() < 0.25:
						y += rng.randi_range(-1, 1)
		T.GRAVEL:
			for i in 7:
				var col := Color("a29d94") if rng.randf() < 0.5 else Color("57534d")
				_blob(img, ox + rng.randi_range(1, 13), oy + rng.randi_range(1, 13), rng.randi_range(2, 3), 2, col)
		T.SANDSTONE:
			for y in range(2 + v, 16, 5):
				for x in 16:
					img.set_pixel(ox + x, oy + y, c1.darkened(0.12))
		T.LIMESTONE:
			if v == 1:
				_spiral(img, ox + 8, oy + 8, Color("8c8470"))
			for i in 4:
				img.set_pixel(ox + rng.randi_range(0, 15), oy + rng.randi_range(0, 15), Color("e8e2d2"))
		T.WETROCK:
			for i in 5:
				var x := ox + rng.randi_range(1, 14)
				var y := oy + rng.randi_range(1, 13)
				img.set_pixel(x, y, Color("8fb4d0"))
				img.set_pixel(x, y + 1, Color("5d7f99"))
		T.BASALT:
			for i in 2:
				var x := rng.randi_range(2, 13)
				for y in 16:
					img.set_pixel(ox + clampi(x, 0, 15), oy + y, Color("1a1617"))
					if rng.randf() < 0.3:
						x += rng.randi_range(-1, 1)
			if v % 2 == 0:
				img.set_pixel(ox + rng.randi_range(2, 13), oy + rng.randi_range(2, 13), Color("ff8a3a"))
		T.CRUST:
			for i in 3:
				var x := rng.randi_range(1, 14)
				for y in 16:
					img.set_pixel(ox + clampi(x, 0, 15), oy + y, Color("ffc04a") if rng.randf() < 0.5 else Color("ff7a2a"))
					if rng.randf() < 0.35:
						x += rng.randi_range(-1, 1)
		T.POCKET:
			for i in 6:
				var x := ox + rng.randi_range(2, 13)
				var y := oy + rng.randi_range(2, 13)
				img.set_pixel(x, y, Color("6fa8dc"))
				img.set_pixel(x, y - 1, Color("a9d2f5"))
		T.PLUG:
			for y in 16:
				for x in 16:
					var dx := x - 7.5
					var dy := y - 7.5
					var r := sqrt(dx * dx + dy * dy)
					if r > 5.5 and r < 6.7:
						img.set_pixel(ox + x, oy + y, Color("7e4a30"))
			_blob(img, ox + 6, oy + 5, 2, 1, Color("d9946c"))
		T.PEBBLE:
			_blob(img, ox + 3 + v, oy + 4, 9, 7, Color("8d877d"))
			_blob(img, ox + 5 + v, oy + 5, 4, 2, Color("aaa398"))
		T.BORDER, T.DEEP:
			for i in 3:
				_blob(img, ox + rng.randi_range(0, 12), oy + rng.randi_range(0, 12), 3, 2, c2.lightened(0.05))
			if t == T.DEEP:
				for i in 2:
					img.set_pixel(ox + rng.randi_range(1, 14), oy + rng.randi_range(1, 14), Color("ff7a2a"))


static func _grass_fill(img: Image, ox: int, oy: int, rng: RandomNumberGenerator) -> void:
	var g1 := Color("4f8a3a")
	var g2 := Color("5c9a44")
	var g3 := Color("6aa84e")
	for y in 16:
		for x in 16:
			var n := rng.randf()
			img.set_pixel(ox + x, oy + y, g3 if n > 0.9 else (g2 if n > 0.45 else g1))
	for i in 3:
		if i == 0:
			img.set_pixel(ox + rng.randi_range(0, 15), oy + rng.randi_range(0, 15), Color("e8d04a"))


static func grass_texture() -> ImageTexture:
	if _cache.has("grass"):
		return _cache["grass"]
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	_grass_fill(img, 0, 0, rng)
	var tex := _tex(img)
	_cache["grass"] = tex
	return tex


static func sparkle_texture() -> ImageTexture:
	if _cache.has("sparkle"):
		return _cache["sparkle"]
	var rows := ["...y...", "...y...", "..yWy..", "yyWWWyy", "..yWy..", "...y...", "...y..."]
	var tex := _tex(from_rows(rows, {"y": Color(1.0, 0.85, 0.3, 0.9), "W": Color(1, 1, 0.9, 1)}))
	_cache["sparkle"] = tex
	return tex


static func _blob(img: Image, x: int, y: int, bw: int, bh: int, col: Color) -> void:
	for yy in bh:
		for xx in bw:
			var px := x + xx
			var py := y + yy
			if (xx == 0 or xx == bw - 1) and (yy == 0 or yy == bh - 1) and bw > 2 and bh > 1:
				continue
			if px >= 0 and py >= 0 and px < img.get_width() and py < img.get_height():
				var c := col
				if yy == 0:
					c = col.lightened(0.15)
				elif yy == bh - 1:
					c = col.darkened(0.2)
				img.set_pixel(px, py, c)


static func _spiral(img: Image, cx: int, cy: int, col: Color) -> void:
	for i in 40:
		var a := i * 0.45
		var r := 0.3 + i * 0.13
		img.set_pixel(cx + int(cos(a) * r), cy + int(sin(a) * r), col)


static func water_atlas() -> ImageTexture:
	if _cache.has("water"):
		return _cache["water"]
	var img := Image.create(32, 16, false, Image.FORMAT_RGBA8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for tile in 2:
		for y in 16:
			for x in 16:
				var c := Color(0.22, 0.48, 0.82, 0.62)
				if rng.randf() < 0.06:
					c = Color(0.45, 0.7, 0.95, 0.7)
				if tile == 1 and y < 2:
					c = Color(0.7, 0.88, 1.0, 0.85)
				img.set_pixel(tile * 16 + x, y, c)
	var tex := _tex(img)
	_cache["water"] = tex
	return tex


## Crack overlay frames 0..3 (16x16 each, in a strip).
static func cracks() -> ImageTexture:
	if _cache.has("cracks"):
		return _cache["cracks"]
	var img := Image.create(64, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var paths: Array = []
	for i in 6:
		var p := [Vector2i(8, 8)]
		var dir := Vector2(cos(i * 1.05 + 0.3), sin(i * 1.05 + 0.3))
		var pos := Vector2(8, 8)
		for s in 8:
			pos += dir + Vector2(rng.randf_range(-0.5, 0.5), rng.randf_range(-0.5, 0.5))
			p.append(Vector2i(int(pos.x), int(pos.y)))
		paths.append(p)
	for f in 4:
		var length := 2 + f * 2
		for p: Array in paths.slice(0, 2 + f):
			for s in mini(length, p.size()):
				var c: Vector2i = p[s]
				if c.x >= 0 and c.x < 16 and c.y >= 0 and c.y < 16:
					img.set_pixel(f * 16 + c.x, c.y, Color(0.05, 0.03, 0.02, 0.85))
	var tex := _tex(img)
	_cache["cracks"] = tex
	return tex


# ---------------- creatures ----------------

const CAPY_PAL := {
	"b": Color("9a6b3f"), "d": Color("6e4a2a"), "l": Color("b98a5a"), "k": Color("20140c"),
	"n": Color("3a2414"), "w": Color("f4efe6"),
}

const CAPY_BODY := [
	"............dd....",
	".......lllllbbl...",
	".....lbbbbbbbbbbb.",
	"....bbbbbbbbbbbkbb",
	"...bbbbbbbbbbbbbbb",
	"..bbbbbbbbbbbbbbbn",
	"..dbbbbbbbbbbbbbbn",
	".ddbbbbbbbbbbbbbb.",
	".ddbbbbbbbbbbbbd..",
	"..ddbbbbbbbbbddd..",
	"...dddddddddddd...",
]
const LEGS := {
	"idle": ["...dd.dd...dd.dd..", "...dd.dd...dd.dd.."],
	"walk1": ["..dd...dd.dd...dd.", "..dd...dd..dd..dd."],
	"walk2": ["....dddd....dddd..", "....dd.dd...dd.dd."],
	"swim": ["..................", ".................."],
	"climb": ["....dd.......dd...", "...dd........dd..."],
}


## Capybara frames facing right, 18x13. Keys: idle, walk1, walk2, swim, climb, dig, sleep
static func capy_frames() -> Dictionary:
	if _cache.has("capy"):
		return _cache["capy"]
	var out := {}
	for k: String in LEGS:
		var rows: Array = CAPY_BODY.duplicate()
		rows.append_array(LEGS[k])
		out[k] = _tex(from_rows(rows, CAPY_PAL))
	# dig: head lowered one pixel
	var dig_rows: Array = CAPY_BODY.duplicate()
	dig_rows[3] = "....bbbbbbbbbbbbb."
	dig_rows[4] = "...bbbbbbbbbbbbkbb"
	dig_rows[5] = "..bbbbbbbbbbbbbbbb"
	dig_rows[6] = "..dbbbbbbbbbbbbbbn"
	dig_rows[7] = ".ddbbbbbbbbbbbbbbn"
	dig_rows.append_array(LEGS["idle"])
	out["dig"] = _tex(from_rows(dig_rows, CAPY_PAL))
	# sleep (ending): eyes closed
	var sleep_rows: Array = CAPY_BODY.duplicate()
	sleep_rows[3] = "....bbbbbbbbbbbddb"
	sleep_rows.append_array(LEGS["swim"])
	out["sleep"] = _tex(from_rows(sleep_rows, CAPY_PAL))
	_cache["capy"] = out
	return out


const RIDER_ART := {
	&"kingfisher": [
		["..cc....", ".cccck..", ".cooooo>", "..oocc..", "...cc...", "...oo..."],
		{"c": Color("2a8fd6"), "o": Color("f08a2a"), "k": Color("101010"), ">": Color("202020")},
	],
	&"orange_monkey": [
		[".oooo...", "oofffo..", "ofkfkf..", ".offfo.t", "..oooo.t", "..o..o.t"],
		{"o": Color("e07a22"), "f": Color("f6c48a"), "k": Color("201008"), "t": Color("c0621a")},
	],
	&"turtle": [
		["..ssss..", ".sSsSss.", "ssssssshh", ".l....lhk", "........."],
		{"s": Color("4f8a3c"), "S": Color("6fae54"), "h": Color("9bc26a"), "l": Color("7aa45a"), "k": Color("101010")},
	],
	&"duckling": [
		["..yyy...", ".yykyy..", ".yyyyyoo", "yyyyyy..", ".yyyyy..", "..o.o..."],
		{"y": Color("f6d84a"), "k": Color("201808"), "o": Color("f08a2a")},
	],
}


## Rendered icon from assets/icons (Blender, tools/blender/build_finds.py), or null.
static func rendered(name: String) -> Texture2D:
	var key := "icon_" + name
	if _cache.has(key):
		return _cache[key]
	var path := "res://assets/icons/%s.png" % name
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_cache[key] = t
	return t


static func rider_tex(id: StringName) -> Texture2D:
	var r := rendered(String(id))
	if r:
		return r
	var key := "rider_" + String(id)
	if _cache.has(key):
		return _cache[key]
	var spec: Array = RIDER_ART.get(id, RIDER_ART[&"duckling"])
	var tex := _tex(from_rows(spec[0], spec[1]))
	_cache[key] = tex
	return tex


static func heron_tex() -> Texture2D:
	if rendered("heron"):
		return rendered("heron")
	if _cache.has("heron"):
		return _cache["heron"]
	var rows := [
		"....gg......",
		"...gggk>>>>.",
		"....gg......",
		"....g.......",
		"...ggg......",
		"..gggggg....",
		".gggwwggg...",
		".ggwwwwgg...",
		"..gwwwwg....",
		"...gggg.....",
		"....l.l.....",
		"....l.l.....",
		"....l.l.....",
		"...ll.ll....",
	]
	var pal := {"g": Color("9aa6b4"), "w": Color("e6ebf0"), "k": Color("101418"), ">": Color("e0b040"), "l": Color("6c6050")}
	var tex := _tex(from_rows(rows, pal))
	_cache["heron"] = tex
	return tex


# ---------------- items ----------------

static func find_icon(id: StringName) -> Texture2D:
	if rendered(String(id)):
		return rendered(String(id))
	var key := "find_" + String(id)
	if _cache.has(key):
		return _cache[key]
	var f: Dictionary = Content.find(id)
	var col: Color = f.get("col", Color.WHITE)
	var shape: String = f.get("shape", "stone")
	var shapes := {
		"stone": ["..xxx...", ".xHxxx..", "xxxxxxx.", "xxxxxxxS", ".xxxxxS.", "..SSS..."],
		"coin": ["..xxxx..", ".xHHxxx.", "xx.xx.xS", "xxxxxxxS", ".xx.x.S.", "..SSSS.."],
		"shell": ["...xx...", "..xHxx..", ".xxSxxx.", "xxSxSxxx", "xxxSSxxS", ".xxxxxS."],
		"shard": ["xx......", "xHxx....", ".xxxxx..", ".xxxxxxS", "..xxxSS.", "...SS..."],
		"bead": ["..xxxx..", ".xHHxxx.", "xxHxxxxS", "xxxx.xxS", ".xxxxxS.", "..SSSS.."],
		"bone": ["xx....xx", "xHx..xxS", ".xxxxxS.", ".xxxxxS.", "xxS..xxS", "xS....SS"],
		"gem": ["..xxxx..", ".xHHxxx.", "xHxxxxxS", ".xxxxxS.", "..xxxS..", "...xS..."],
		"star": ["...x....", "..xHx...", "xxxxxxx.", ".xxxxS..", ".xS.xS..", "xS...xS."],
		"bug": [".xxxxx..", "xHxSxxx.", "xxxSxxxx", "xxxSxxxS", "xxxSxxS.", ".x.x.x.."],
		"bell": ["...x....", "..xxx...", ".xHxxx..", ".xHxxx..", "xxxxxxxS", "...SS..."],
	}
	var pal := {"x": col, "H": col.lightened(0.45), "S": col.darkened(0.4)}
	var tex := _tex(from_rows(shapes.get(shape, shapes["stone"]), pal))
	_cache[key] = tex
	return tex


static func yuzu_tex() -> Texture2D:
	if rendered("yuzu"):
		return rendered("yuzu")
	if _cache.has("yuzu"):
		return _cache["yuzu"]
	var rows := ["....gg..", "..yyyg..", ".yHyyyy.", "yHyyyyyo", "yyyyyyyo", ".yyyyyo.", "..oooo.."]
	var pal := {"y": Color("f6c330"), "H": Color("fff0a0"), "o": Color("d09018"), "g": Color("5fa04a")}
	var tex := _tex(from_rows(rows, pal))
	_cache["yuzu"] = tex
	return tex


static func plug_tex() -> Texture2D:
	if rendered("plug"):
		return rendered("plug")
	if _cache.has("plug"):
		return _cache["plug"]
	var rows := ["..xxxx..", ".xHHxxx.", "xxHxxxxS", "xxxxxxxS", ".xxxxxS.", "..SSSS.."]
	var c := Color("b0704e")
	var tex := _tex(from_rows(rows, {"x": c, "H": c.lightened(0.3), "S": c.darkened(0.35)}))
	_cache["plug"] = tex
	return tex


static func rope_tex() -> Texture2D:
	if rendered("rope"):
		return rendered("rope")
	if _cache.has("rope"):
		return _cache["rope"]
	var rows := ["..xxxx..", ".x....x.", "x..xx..x", "x.x..x.x", "x..xx..x", ".x....x.", "..xxxx.."]
	var tex := _tex(from_rows(rows, {"x": Color("c9a36b")}))
	_cache["rope"] = tex
	return tex


static func light_texture() -> Texture2D:
	if _cache.has("light"):
		return _cache["light"]
	var g := Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	g.add_point(0.55, Color(1, 1, 1, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 256
	gt.height = 256
	_cache["light"] = gt
	return gt


## Soft four-point star with a glow (linear filtered), for find glints.
static func soft_sparkle() -> ImageTexture:
	if _cache.has("soft_sparkle"):
		return _cache["soft_sparkle"]
	var n := 64
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0) / (n / 2.0)
			var r := d.length()
			var glow := pow(clampf(1.0 - r, 0.0, 1.0), 2.2) * 0.55
			var star := pow(clampf(1.0 - absf(d.x) * 9.0, 0.0, 1.0), 2.0) * clampf(1.0 - absf(d.y), 0.0, 1.0)
			star = maxf(star, pow(clampf(1.0 - absf(d.y) * 9.0, 0.0, 1.0), 2.0) * clampf(1.0 - absf(d.x), 0.0, 1.0))
			var a := clampf(glow + star, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 0.93, 0.7, a))
	var t := ImageTexture.create_from_image(img)
	_cache["soft_sparkle"] = t
	return t


## Soft round puff for dust clouds.
static func soft_puff() -> ImageTexture:
	if _cache.has("soft_puff"):
		return _cache["soft_puff"]
	var n := 32
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var r := Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0).length() / (n / 2.0)
			img.set_pixel(x, y, Color(1, 1, 1, pow(clampf(1.0 - r, 0.0, 1.0), 1.6)))
	var t := ImageTexture.create_from_image(img)
	_cache["soft_puff"] = t
	return t

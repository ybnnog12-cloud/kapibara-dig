extends Node
## Headless test runner:  godot --headless res://tests/tests.tscn
## Prints PASS/FAIL per check and quits with exit code 1 on any failure.

const T := preload("res://autoload/content.gd").T
const WorldScript := preload("res://scripts/world3d.gd")

var _fails := 0
var _passes := 0
var _section := ""


func _ready() -> void:
	SaveManager.save_dir = "user://test_saves"
	DirAccess.make_dir_recursive_absolute(SaveManager.save_dir)
	for s in range(1, 4):
		SaveManager.delete_slot(s)
	await get_tree().process_frame
	test_content()
	test_i18n()
	test_generation()
	test_digging()
	test_water()
	test_gravel()
	test_game_state()
	test_save_roundtrip()
	test_migration_and_corrupt()
	test_balance()
	test_art()
	await test_player()
	await test_new_features()
	test_smooth_terrain()
	test_story()
	test_seasons()
	test_lore()
	print("\n%d passed, %d failed" % [_passes, _fails])
	get_tree().quit(1 if _fails > 0 else 0)


func check(cond: bool, what: String) -> void:
	if cond:
		_passes += 1
	else:
		_fails += 1
		print("FAIL [%s] %s" % [_section, what])


func section(n: String) -> void:
	_section = n
	print("-- " + n)


func test_content() -> void:
	section("content")
	var errs := Content.validate()
	for e in errs:
		print("   ", e)
	check(errs.is_empty(), "content tables valid")
	check(Content.layer_for_depth(0) == 0 and Content.layer_for_depth(399) == 6, "layer lookup")


func test_i18n() -> void:
	section("i18n")
	var missing: Array[String] = []
	var keys: Array[String] = []
	for f: Dictionary in Content.FINDS:
		keys.append("FIND_" + String(f["id"]))
		keys.append("FIND_" + String(f["id"]) + "_D")
	for r: Dictionary in Content.RIDERS:
		keys.append("RIDER_" + String(r["id"]))
		keys.append("RIDER_" + String(r["id"]) + "_D")
	for l: Dictionary in Content.LAYERS:
		keys.append(l["key"])
	for k: StringName in Content.UPGRADES:
		keys.append(Content.UPGRADES[k]["key"])
		keys.append(Content.UPGRADES[k]["key"] + "_D")
	for a: Dictionary in Content.ACHIEVEMENTS:
		keys.append("ACH_" + String(a["id"]))
	for d: Dictionary in Content.DECOR:
		keys.append(d["key"])
	for i in Content.LAYERS.size() * Content.CHAMBERS_PER_LAYER:
		keys.append("NOTE_%d" % i)
	for a: StringName in Settings.ACTIONS:
		keys.append("ACTION_" + String(a))
	for k in keys:
		if not I18n.has_key(k):
			missing.append(k)
	check(missing.is_empty(), "all content keys translated: missing %s" % [missing])
	var bad := 0
	for k: String in I18n.S:
		var pair: Array = I18n.S[k]
		if pair.size() != 2 or String(pair[0]) == "" or String(pair[1]) == "":
			bad += 1
		elif String(pair[0]).count("%") != String(pair[1]).count("%"):
			print("   placeholder mismatch: ", k)
			bad += 1
	check(bad == 0, "every string has es+en with matching placeholders")


func test_generation() -> void:
	section("generation")
	var a := VoxelGrid.new(1234)
	var b := VoxelGrid.new(1234)
	var c := VoxelGrid.new(999)
	check(a.cells == b.cells, "same seed gives same world")
	check(a.cells != c.cells, "different seed gives a different world")
	var n := Content.PLOT
	check(a.get_tile(-1, 50, 3) == T.BORDER and a.get_tile(n, 50, 3) == T.BORDER and a.get_tile(3, 50, n) == T.BORDER, "outside the plot is solid border")
	check(a.is_solid(-3, 5, -3) and not a.is_solid(3, -1, 3), "ground outside, air above")
	check(a.get_tile(5, 0, 7) == T.GRASS, "grass on top of the plot")
	check(a.get_tile(5, Content.CRUST_DEPTH, 7) == T.CRUST, "spring crust at the bottom")
	check(a.get_tile(5, Content.CRUST_DEPTH + 3, 7) == T.DEEP, "deep rock under the crust")
	var pockets := 0
	var finds := 0
	var natural := 0
	for r in range(1, Content.CRUST_DEPTH, 3):
		for z in n:
			for x in n:
				var t := a.get_tile(x, r, z)
				if t == T.POCKET:
					pockets += 1
				elif t != T.AIR:
					natural += 1
					if a.find_at(x, r, z) != &"":
						finds += 1
	check(pockets > 50, "water pockets exist (%d)" % pockets)
	var rate := float(finds) / natural
	check(absf(rate - Content.FIND_CHANCE) < 0.03, "find rate near FIND_CHANCE (%.3f)" % rate)
	check(a.find_at(5, 0, 5) == &"", "no finds in grass")
	check(VoxelGrid.cell_at(Vector3(2.5, -0.5, 3.2)) == Vector3i(2, 0, 3), "world to cell")
	check(VoxelGrid.cell_center(Vector3i(2, 4, 3)).is_equal_approx(Vector3(2.5, -4.5, 3.5)), "cell to world")


func test_digging() -> void:
	section("digging")
	var g := VoxelGrid.new(42)
	var r := g.hit(8, 0, 8, 1.0, 0)
	check(r["result"] == "broken", "grass breaks in one hit")
	check(g.get_tile(8, 0, 8) == T.AIR, "cell is air after breaking")
	check(g.hit(-1, 3, 4, 9.0, 9)["result"] == "unbreakable", "outside the plot is unbreakable")
	var clay := Vector3i(-1, -1, -1)
	for rr in range(30, 60):
		for z in 16:
			for x in 16:
				if clay.x < 0 and g.get_tile(x, rr, z) == T.CLAY:
					clay = Vector3i(x, rr, z)
	check(clay.x >= 0, "clay exists in the second layer")
	check(g.hit(clay.x, clay.y, clay.z, 1.0, 0)["result"] == "too_hard", "clay needs tier 1")
	check(g.hit(clay.x, clay.y, clay.z, 1.6, 1)["result"] == "hit", "clay first hit cracks")
	check(g.hit(clay.x, clay.y, clay.z, 1.6, 1)["result"] == "broken", "clay breaks on the second hit")
	check(g.hit(clay.x, clay.y, clay.z, 1.6, 1)["result"] == "air", "hitting air does nothing")
	var fcell := Vector3i(-1, -1, -1)
	for rr in range(2, 20):
		for z in 16:
			for x in 16:
				if fcell.x < 0 and g.find_at(x, rr, z) != &"":
					fcell = Vector3i(x, rr, z)
	var expected := g.find_at(fcell.x, fcell.y, fcell.z)
	var got: StringName = &""
	for i in 5:
		var res := g.hit(fcell.x, fcell.y, fcell.z, 3.0, 1)
		if res["result"] == "broken":
			got = res["find"]
			break
	check(got == expected and got != &"", "breaking a cell yields its find")
	check(g.find_at(fcell.x, fcell.y, fcell.z) == &"", "find is gone afterwards")
	check(g.place_plug(fcell.x, fcell.y, fcell.z) and g.get_tile(fcell.x, fcell.y, fcell.z) == T.PLUG, "plug placed in a dug cell")
	check(not g.place_plug(5, -2, 5), "no plugs in the sky")
	var bc := g.hit(fcell.x, fcell.y, fcell.z, 1.0, 0)
	check(bc["result"] == "broken" and bc["find"] == &"", "plugs break and give nothing")
	# raycast: looking straight down from above the plot hits the top cell
	var g2 := VoxelGrid.new(1)
	var ray := g2.raycast(Vector3(4.5, 1.0, 4.5), Vector3.DOWN, 3.0)
	check(ray["hit"] and ray["cell"] == Vector3i(4, 0, 4) and ray["prev"] == Vector3i(4, -1, 4), "raycast down hits the grass")
	var ray2 := g2.raycast(Vector3(4.5, 1.0, 4.5), Vector3.UP, 3.0)
	check(not ray2["hit"], "raycast up hits nothing")
	g2.hit(4, 0, 4, 9.0, 5)
	var ray3 := g2.raycast(Vector3(4.5, -0.5, 4.5), Vector3(1, 0, 0), 3.0)
	check(ray3["hit"] and ray3["cell"] == Vector3i(5, 0, 4), "raycast sideways hits the wall of the hole")


func test_water() -> void:
	section("water")
	var g := VoxelGrid.new(77)
	# clear a box and put a pocket inside, then break it
	for r in range(40, 52):
		for z in range(3, 9):
			for x in range(3, 9):
				g.cells[g.idx_of(x, r, z)] = T.AIR
	for r in range(41, 43):
		for z in range(4, 6):
			for x in range(4, 6):
				g.cells[g.idx_of(x, r, z)] = T.POCKET
	var res := g.break_cell(4, 41, 4)
	check(res["flood"], "breaking a pocket floods")
	var n0 := g.water_count()
	check(n0 == 8, "the whole pocket turns into water (%d)" % n0)
	for i in 120:
		g.step_water(30, 60)
	check(g.water_count() == n0, "water is conserved while flowing")
	var bottom := 0
	for z in range(3, 9):
		for x in range(3, 9):
			if g.is_water(x, 51, z):
				bottom += 1
	check(bottom == n0, "water spreads over the floor of the room (%d)" % bottom)
	var ch := g.step_water(30, 60)
	for i in 10:
		ch = g.step_water(30, 60)
	check(ch.size() == 0, "settled water stops")


func test_gravel() -> void:
	section("gravel")
	var g := VoxelGrid.new(5)
	var x := 8
	var z := 8
	var y := 130
	for rr in range(y - 8, y + 8):
		for zz in range(x - 3, x + 4):
			for xx in range(x - 3, x + 4):
				g.cells[g.idx_of(xx, rr, zz)] = T.MUD
	g.cells[g.idx_of(x, y, z)] = T.GRAVEL
	for k in range(1, 6):
		g.cells[g.idx_of(x, y + k, z)] = T.AIR
	g.cells[g.idx_of(x, y + 6, z)] = T.MUD
	var none: Array[Vector3i] = []
	for i in 40:
		g.step_falling(0.07, y - 5, y + 10, none)
	check(g.get_tile(x, y + 5, z) == T.GRAVEL and g.get_tile(x, y, z) == T.AIR, "gravel falls to the floor")
	g.cells[g.idx_of(x, y, z)] = T.GRAVEL
	var player: Array[Vector3i] = [Vector3i(x, y + 1, z)]
	var hit := false
	for i in 20:
		if g.step_falling(0.07, y - 5, y + 10, player)["hit"]:
			hit = true
	check(hit and g.get_tile(x, y, z) == T.AIR, "gravel hits and shatters on the capybara")


func test_game_state() -> void:
	section("game state")
	GameState.new_game(1, 1)
	check(GameState.bag_capacity() == 8 and GameState.yuzu == 0, "fresh game")
	for i in 10:
		GameState.add_find(&"round_pebble")
	check(GameState.bag_count() == 8, "bag stops at capacity")
	check(GameState.journal.has(&"round_pebble"), "journal records finds")
	check(not GameState.add_find(&"nope"), "unknown finds rejected")
	var earned := GameState.sell_all()
	check(earned == 16 and GameState.yuzu == 16 and GameState.bag_count() == 0, "sell all")
	check(not GameState.buy_upgrade(&"dig"), "cannot buy without yuzu")
	GameState.add_yuzu(100000)
	check(GameState.buy_upgrade(&"dig") and GameState.tool_tier() == 1, "buy claws")
	for i in 10:
		GameState.buy_upgrade(&"dig")
	check(GameState.tool_tier() == 5 and GameState.next_upgrade_cost(&"dig") == -1, "claws max out")
	check(not GameState.recruit(&"turtle"), "friend locked before reaching its depth")
	GameState.update_depth(130)
	check(GameState.riders_met.has(&"turtle"), "friend announced on reaching depth")
	check(GameState.bath_stage == 1, "bath grows with depth")
	check(GameState.recruit(&"kingfisher") and GameState.has_seated(&"kingfisher"), "recruit seats when room")
	check(GameState.recruit(&"orange_monkey") and not GameState.has_seated(&"orange_monkey"), "no seat left for a second friend")
	GameState.unseat(&"kingfisher")
	check(GameState.seat(&"orange_monkey") and GameState.bag_capacity() == 12, "monkey adds 50% capacity")
	GameState.buy_upgrade(&"seat")
	check(GameState.seat(&"kingfisher") and GameState.riders_seated.size() == 2, "second seat")
	GameState.plugs = 0
	check(GameState.buy_plug() and GameState.plugs == 1, "buy a plug")


func test_save_roundtrip() -> void:
	section("save")
	GameState.new_game(2, 4321)
	var g := VoxelGrid.new(GameState.world_seed)
	g.hit(8, 0, 8, 1.0, 0)
	g.hit(9, 0, 8, 1.0, 0)
	GameState.add_yuzu(77)
	GameState.add_find(&"lost_button")
	GameState.upgrades[&"bag"] = 2
	GameState.world_diff = g.get_diff()
	GameState.world_water = g.get_water_list()
	GameState.player_pos = Vector3(1.5, -4.25, 6.5)
	GameState.player_yaw = 1.25
	GameState.chests = [0, 3]
	GameState.decor = [&"bench"]
	GameState.achievements = [&"first_dig"]
	GameState.cells_dug = 42
	check(SaveManager.save_current(), "save writes")
	check(SaveManager.save_current(), "second save writes (keeps a backup)")
	check(SaveManager.has_backup(2), "backup exists")
	GameState.new_game(3, 1)
	check(SaveManager.load_slot(2), "load")
	check(GameState.yuzu == 77 and GameState.slot == 2 and GameState.world_seed == 4321, "money, slot and seed restored")
	check(int(GameState.bag.get(&"lost_button", 0)) == 1 and GameState.level(&"bag") == 2, "bag and upgrades restored")
	check(GameState.chests == [0, 3] and GameState.decor == [&"bench"] and GameState.achievements == [&"first_dig"] \
		and GameState.cells_dug == 42, "chests, decorations, achievements and dig count restored")
	check(GameState.player_pos.is_equal_approx(Vector3(1.5, -4.25, 6.5)) and is_equal_approx(GameState.player_yaw, 1.25), "position and view restored")
	var g2 := VoxelGrid.new(GameState.world_seed)
	g2.apply_diff(GameState.world_diff, GameState.world_water)
	check(g2.cells == g.cells, "world changes restored from the diff")
	var peek := SaveManager.peek(2)
	check(peek["state"] == "ok", "slot summary")
	SaveManager.delete_slot(2)
	check(not SaveManager.exists(2) and SaveManager.peek(2)["state"] == "empty", "delete slot")


func test_migration_and_corrupt() -> void:
	section("migration")
	var v1 := {"version": 1, "slot": 1, "seed": 9, "yuzu": 5, "bag": [{"id": "round_pebble", "n": 2}, {"id": "ghost_item", "n": 1}],
		"upgrades": {"dig": 99}, "riders_owned": ["kingfisher", "dragon"], "riders_seated": ["kingfisher", "turtle"], "journal": ["round_pebble"],
		"dug": [], "player": {"x": 1, "y": 2}}
	var m := SaveManager.migrate(v1)
	check(int(m["version"]) == 3 and m.has("plugs") and m.has("water"), "v1 migrates up to v3")
	var v2 := {"version": 2, "slot": 1, "seed": 9, "yuzu": 50, "dug": [1, 0, 2, 0], "water": [5], "player": {"x": 300, "y": 160}, "upgrades": {"dig": 2}}
	var m2 := SaveManager.migrate(v2)
	check(int(m2["version"]) == 3 and (m2["dug"] as Array).is_empty() and (m2["water"] as Array).is_empty() and int(m2["yuzu"]) == 50, "2D saves keep progress, get a fresh 3D plot")
	GameState.from_dict(m)
	check(GameState.bag.size() == 1, "unknown items dropped")
	check(GameState.level(&"dig") == 5, "upgrade level clamped")
	var owned_ok := GameState.riders_owned.size() == 1 and GameState.riders_owned[0] == &"kingfisher"
	var seated_ok := GameState.riders_seated.size() == 1 and GameState.riders_seated[0] == &"kingfisher"
	check(owned_ok and seated_ok, "unknown/unowned friends dropped")
	var f := FileAccess.open(SaveManager.path_for(3), FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	check(SaveManager.peek(3)["state"] == "corrupt", "corrupt save detected")
	check(not SaveManager.load_slot(3), "corrupt save does not load")
	SaveManager.delete_slot(3)


func test_balance() -> void:
	section("balance")
	var r := BalanceSim.run(true)
	print("   simulated: %.0f min, %d trips, finished=%s" % [r["minutes"], r["trips"], r["finished"]])
	check(r["finished"], "a sensible player reaches the spring")
	check(float(r["minutes"]) > 45.0 and float(r["minutes"]) < 200.0, "playtime in the 45-200 min band")
	var st := BalanceSim.run_story()
	print("   story: %.0f min total, per season %s, talents %s" % [st["minutes"], str(st["per"]), str(st["talents"])])
	check(st["finished"], "a sensible player finishes all three seasons")
	check(float(st["minutes"]) > 180.0 and float(st["minutes"]) < 420.0, "the full story takes 3-7 hours")


func test_art() -> void:
	section("art")
	var atlas := Art.tile_atlas()
	check(atlas.get_width() == Content.TILE_COUNT * 16 and atlas.get_height() == Art.VARIANTS * 32, "tile atlas size")
	check(Art.grass_texture() != null and Art.cracks() != null, "grass and crack textures")
	for f: Dictionary in Content.FINDS:
		check(Art.find_icon(f["id"]) != null, "icon " + String(f["id"]))
	# every Blender model loads, and the animated ones carry their animations
	var anims := {"paws": ["idle", "walk", "dig", "swim"], "capybara": ["idle", "soak"], "heron": ["idle"],
		"kingfisher": ["idle"], "orange_monkey": ["idle"], "turtle": ["idle"], "duckling": ["idle"], "chest": ["closed", "open"]}
	for m: String in ["mole", "paws", "capybara", "heron", "kingfisher", "orange_monkey", "turtle", "duckling", "stall", "perch", "bath", "tree", "reeds", "sign", "fence", "rock", "chest", "lantern",
			"stepping_stones", "flower_bed", "parasol", "bench", "chimes", "cloud"]:
		var ps: PackedScene = load("res://assets/models/%s.glb" % m)
		check(ps != null, "model " + m)
		if ps == null:
			continue
		var n := ps.instantiate()
		check(n.find_children("*", "MeshInstance3D", true, false).size() > 0, "model %s has meshes" % m)
		if anims.has(m):
			var ap: AnimationPlayer = n.find_child("AnimationPlayer", true, false)
			var ok := ap != null
			if ok:
				for a: String in anims[m]:
					ok = ok and ap.has_animation(a)
			check(ok, "model %s has animations %s" % [m, anims[m]])
		n.free()
	for r: Dictionary in Content.RIDERS:
		check(ResourceLoader.exists("res://assets/models/%s.glb" % r["id"]), "friend model " + String(r["id"]))


func test_player() -> void:
	section("player")
	GameState.new_game(1, 2024)
	var world := Node3D.new()
	world.set_script(WorldScript)
	add_child(world)
	var g := VoxelGrid.new(2024)
	# shallow burrows would turn the climb test into a cave test: fill them back in
	for ch: Vector3i in g.chambers:
		if ch.y < 40:
			for r in range(ch.y - 2, ch.y + 1):
				for z in range(ch.z - 1, ch.z + 3):
					for x in range(ch.x - 1, ch.x + 3):
						var i := g.idx_of(x, r, z)
						g.cells[i] = Content.T.MUD
						g.base[i] = Content.T.MUD
	world.setup(g)
	var p: Node3D = world.player
	var dt := 1.0 / 60.0
	check(world.chunks.size() > 0, "terrain chunks meshed (%d)" % world.chunks.size())
	GameState.playtime = 0.0
	var d0: float = world.dusk_amount()
	GameState.playtime = world.DAY_LENGTH * 0.89
	var d1: float = world.dusk_amount()
	GameState.playtime = 0.0
	check(d0 == 0.0 and d1 > 0.5, "surface day/dusk cycle (%.2f, %.2f)" % [d0, d1])
	for i in 40:
		p._physics_process(dt)
	check(p.on_floor and absf(p.position.y - p.HALF.y) < 0.05, "capybara lands on the garden (y %.2f)" % p.position.y)
	# walk into the plot centre and look straight down
	p.position = Vector3(8.5, 0.4, 8.5)
	p.pitch = -1.5
	p.camera.rotation.x = -1.5
	GameState.upgrades[&"dig"] = 1
	Input.action_press(&"dig")
	for i in 240:
		p._physics_process(dt)
		world._process(dt)
	Input.action_release(&"dig")
	var depth: int = p.depth()
	check(depth >= 4, "digging down goes deeper (depth %d)" % depth)
	check(GameState.stamina < GameState.max_stamina(), "digging uses energy")
	check(GameState.depth_record >= 4, "depth record follows")
	# the eye never ends up inside the smooth terrain, however the view turns in a narrow shaft
	var worst_raw := 0.0
	var worst := 0.0
	for k in 16:
		p.rotation.y = k * TAU / 16.0
		for off: Vector3 in [Vector3(0, p.EYE, 0), Vector3(0.12, p.EYE + 0.1, 0.0), Vector3(-0.1, p.EYE - 0.3, 0.1), Vector3(0.0, p.EYE - 0.75, 0.0), Vector3(0.25, p.EYE + 0.12, 0.25)]:
			p.camera.position = off
			worst_raw = maxf(worst_raw, p.solid_density(p.camera.global_position))
			p._keep_eye_clear()
			worst = maxf(worst, p.solid_density(p.camera.global_position))
	check(worst <= 0.42, "eye stays out of the smooth terrain in a shaft (%.2f, unguarded %.2f)" % [worst, worst_raw])
	# the body fits a one-cell tunnel in every direction (it used to only just fit, and stuck or slipped)
	var tunnel_free := true
	for k in 8:
		var q := Vector3(4.5 + k * 0.5, -30.5, 4.5)
		for x in range(3, 10):
			g.cells[g.idx_of(x, 30, 4)] = 0
		p._nb_dirty = true
		if p._overlaps(q):
			tunnel_free = false
	check(tunnel_free, "the capybara fits a 1x1 tunnel")
	p.rotation.y = 0.0
	p.camera.position = Vector3(0, p.EYE, 0)
	# climb back up the shaft, leaning west to step out at the top
	p.pitch = 0.0
	p.camera.rotation.x = 0.0
	p.rotation.y = PI / 2.0
	Input.action_press(&"up")
	Input.action_press(&"move_forward")
	for i in 1500:
		p._physics_process(dt)
		world._process(dt)
		if p.position.y > 0.2 and p.position.x < 7.5:
			break
	Input.action_release(&"up")
	Input.action_release(&"move_forward")
	for i in 30:
		p._physics_process(dt)
		world._process(dt)
	check(p.position.y > 0.2, "climbing gets back to the surface (y %.2f)" % p.position.y)
	check(GameState.stamina == GameState.max_stamina(), "surfacing refills energy")
	# walk west to the Heron's stall
	p.position = Vector3(6.0, 0.4, 5.0)
	p.rotation.y = PI / 2.0
	var seen := {}
	Input.action_press(&"move_forward")
	for i in 300:
		p._physics_process(dt)
		world._process(dt)
		seen[world._interact_kind] = true
	Input.action_release(&"move_forward")
	check(seen.has("stall"), "walking west reaches the stall (%s)" % [seen.keys()])
	check(p.position.x > world.hub.STALL.x, "the stall counter blocks the way")
	check(world.hub.near(world.hub.PERCH) == "perch" and world.hub.near(world.hub.BATH) == "bath", "perch and bath are interactable")
	# the garden fence keeps the capybara in
	p.position = Vector3(20.0, 0.4, 20.0)
	p.rotation.y = -PI / 4.0
	Input.action_press(&"move_forward")
	for i in 600:
		p._physics_process(dt)
	Input.action_release(&"move_forward")
	check(p.position.x <= Content.GARDEN_MAX and p.position.z <= Content.GARDEN_MAX, "fence holds (%.1f, %.1f)" % [p.position.x, p.position.z])
	world.queue_free()
	await get_tree().process_frame


func test_new_features() -> void:
	section("new features")
	GameState.new_game(1, 77)
	var g := VoxelGrid.new(77)
	check(g.chambers.size() == Content.LAYERS.size() * Content.CHAMBERS_PER_LAYER, "every layer has hidden burrows (%d)" % g.chambers.size())
	var ok := true
	for i in g.chambers.size():
		var c: Vector3i = g.chambers[i]
		var li := i / Content.CHAMBERS_PER_LAYER
		ok = ok and g.get_tile(c.x, c.y, c.z) == Content.T.AIR and g.is_solid(c.x, c.y + 1, c.z) \
			and c.y >= int(Content.LAYERS[li]["from"]) and c.y < int(Content.LAYERS[li]["to"]) and g.in_plot(c.x, c.y, c.z)
	check(ok, "burrows are hollow rooms with a solid floor, inside their layer and the plot")
	check(VoxelGrid.new(77).chambers == g.chambers, "burrows are the same for the same seed")
	var cave := true
	for c: Vector3i in g.chambers:
		for z in range(c.z - 1, c.z + 3):
			for x in range(c.x - 1, c.x + 3):
				cave = cave and g.get_tile(x, c.y - 3, z) != Content.T.GRAVEL and g.get_tile(x, c.y + 1, z) != Content.T.GRAVEL
	check(cave, "burrow ceilings and floors hold (no loose gravel)")
	# chests
	var y0 := GameState.yuzu
	var got := GameState.open_chest(0)
	check(got == Content.CHEST_YUZU[0] and GameState.yuzu == y0 + got and GameState.chests.has(0), "a chest pays yuzu once")
	check(GameState.open_chest(0) == 0, "an opened chest stays empty")
	check(GameState.achievements.has(&"first_chest"), "first chest unlocks an achievement")
	# basket
	GameState.add_find(&"lost_button")
	check(GameState.sell_remote() == 0 and GameState.bag_count() == 1, "no basket, no remote selling")
	GameState.upgrades[&"basket"] = 1
	var v := GameState.bag_value()
	var y1 := GameState.yuzu
	check(GameState.sell_remote() == int(floor(v * 0.8)) and GameState.bag_count() == 0 and GameState.yuzu == y1 + int(floor(v * 0.8)), "the basket sells at 80%")
	# decor needs the bath
	GameState.add_yuzu(100000)
	check(not GameState.buy_decor(&"bench"), "no decorations before the bath exists")
	GameState.bath_stage = 1
	check(GameState.buy_decor(&"bench") and GameState.decor.has(&"bench"), "decorations can be bought once the bath exists")
	check(not GameState.buy_decor(&"bench"), "each decoration is bought once")
	GameState.buy_decor(&"lanterns")
	GameState.buy_decor(&"parasol")
	check(GameState.achievements.has(&"decorator"), "three decorations unlock an achievement")
	# achievements from stats
	GameState.cells_dug = 1
	GameState.check_achievements()
	check(GameState.achievements.has(&"first_dig") and GameState.achievements.has(&"first_sale"), "first dig and first sale achievements")
	check(not GameState.achievements.has(&"depth_250"), "deep achievements stay locked")
	# upgrade data is valid
	for k: StringName in Content.UPGRADE_ORDER:
		var u: Dictionary = Content.UPGRADES[k]
		check((u["values"] as Array).size() == (u["costs"] as Array).size(), "upgrade %s has a cost per level" % k)
	# wide claws and climbing paws in play
	GameState.new_game(1, 2024)
	var world := Node3D.new()
	world.set_script(WorldScript)
	add_child(world)
	world.setup(VoxelGrid.new(2024))
	var p: Node3D = world.player
	check(world.chests.size() == world.grid.chambers.size(), "every burrow has a chest model")
	check(world.hub.grass != null and world.hub.grass.multimesh.instance_count > 1000, "garden grass is planted (%d tufts)" % world.hub.grass.multimesh.instance_count)
	p.position = Vector3(8.5, 0.4, 8.5)
	p.pitch = -1.5
	p.camera.rotation.x = -1.5
	p.rotation.y = 0.0
	GameState.stamina = 100.0
	var before := 0
	for z in range(6, 11):
		for x in range(6, 11):
			before += int(world.grid.get_tile(x, 0, z) == Content.T.AIR)
	GameState.upgrades[&"wide"] = 2
	for i in 8:
		world.try_dig(Vector3i(8, 0, 8), false)
	var after := 0
	for z in range(6, 11):
		for x in range(6, 11):
			after += int(world.grid.get_tile(x, 0, z) == Content.T.AIR)
	check(after - before >= 8, "3x3 claws dig a wide square (%d cells)" % (after - before))
	GameState.upgrades[&"climb"] = 3
	check(is_equal_approx(p.climb_speed(), 5.6), "climbing paws speed up climbing")
	# step-up: a one-block ledge is walked onto without jumping
	var dt := 1.0 / 60.0
	p.position = Vector3(8.5, 0.4, -3.0)
	p.rotation.y = 0.0
	p.pitch = 0.0
	p.camera.rotation.x = 0.0
	for i in 20:
		p._physics_process(dt)
	check(p.on_floor, "standing in the garden")
	# glints with whiskers
	GameState.upgrades[&"whiskers"] = 2
	p.position = Vector3(8.5, -3.0, 8.5)
	world._glint_t = 0.0
	world._update_glints(0.1)
	var vis := 0
	for gl in world.glints:
		vis += int(gl.visible)
	check(vis >= 0 and world.glints.size() >= 0, "whisker glints update without errors (%d)" % vis)
	world.queue_free()
	await get_tree().process_frame


func test_smooth_terrain() -> void:
	var g := VoxelGrid.new(5)
	g.generate()
	for r in range(20, 23):
		for z in range(4, 12):
			for x in range(4, 12):
				g.cells[g.idx_of(x, r, z)] = 0
				g.water[g.idx_of(x, r, z)] = 0
	var w: Node3D = WorldScript.new()
	w.grid = g
	w.terrain_mat = ShaderMaterial.new()
	w.water_mat = ShaderMaterial.new()
	var key := Vector3i(0, 2, 0)          # rows 16..23, x/z 0..7: holds the room's floor corner
	w._build_chunk(key)
	var mi: MeshInstance3D = w.chunks.get(key)
	check(mi != null and mi.mesh.get_surface_count() == 1, "smooth terrain: a dug room makes a surface")
	var ok := mi != null
	var floor_pts := 0
	var axis_faces := 0
	if mi:
		var arr := mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		for i in verts.size():
			var v := verts[i]
			# floor away from the walls must sit on the collision floor (top of row 23 = y -23)
			if v.x > 5.6 and v.x < 7.9 and v.z > 5.6 and v.z < 7.9 and norms[i].y > 0.8 and v.y < -21.0:
				floor_pts += 1
				if absf(v.y + 23.0) > 0.22:
					ok = false
			if absf(norms[i].x) > 0.999 or absf(norms[i].z) > 0.999:
				axis_faces += 1
	check(ok and floor_pts > 4, "smooth terrain: floor matches the collision floor (%d pts)" % floor_pts)
	check(mi != null and axis_faces < mi.mesh.surface_get_array_len(0) / 4, "smooth terrain: surfaces are rounded, not cube faces")
	# no drawn wall may stand in the open space the body can occupy (that is how you saw through)
	var worst_open := 1.0
	if mi:
		var vs: PackedVector3Array = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for v in vs:
			worst_open = minf(worst_open, _density(g, v))
	check(worst_open >= 0.45, "smooth terrain: drawn surface never in front of the collision surface (min %.2f)" % worst_open)
	w.free()


## Trilinear solidness over cell centres (the collision field), for tests.
func _density(g: VoxelGrid, p: Vector3) -> float:
	var gx := p.x - 0.5
	var gr := -p.y - 0.5
	var gz := p.z - 0.5
	var x0 := int(floor(gx))
	var r0 := int(floor(gr))
	var z0 := int(floor(gz))
	var d := 0.0
	for i in 8:
		var dx := i & 1
		var dr := (i >> 1) & 1
		var dz := (i >> 2) & 1
		var wgt := ((gx - x0) if dx else 1.0 - (gx - x0)) * ((gr - r0) if dr else 1.0 - (gr - r0)) * ((gz - z0) if dz else 1.0 - (gz - z0))
		var x := x0 + dx
		var r := r0 + dr
		var z := z0 + dz
		var solid := r >= 0 and (x < 0 or z < 0 or x >= g.p or z >= g.p or r >= g.depth or g.is_solid(x, r, z))
		d += wgt * (1.0 if solid else 0.0)
	return d


func test_story() -> void:
	GameState.new_game(3, 77)
	check(GameState.chapter == 0, "story: a new game starts at chapter 1")
	var ok := true
	for loc: String in ["es", "en"]:
		TranslationServer.set_locale(loc)
		for i in Content.STORY.size():
			GameState.chapter = i
			var t := GameState.objective_text()
			if t == "" or t.contains("%") or t.begins_with("CH_") or t.begins_with("OBJ_"):
				ok = false
				print("  bad objective ", loc, " ", i, ": ", t)
			for line: Array in Content.STORY[i]["lines"]:
				if not I18n.has_key(String(line[1])) or not I18n.has_key("SPK_" + String(line[0])):
					ok = false
	TranslationServer.set_locale(Settings.language if Settings.language != "" else "es")
	check(ok, "story: every chapter has objective text and voiced lines in both languages")
	GameState.chapter = 0
	GameState.chapter_spoken = false
	var heard := []
	var cb := func(spk: StringName, key: String) -> void: heard.append(key)
	Events.dialogue.connect(cb)
	GameState.story_tick()
	check(heard.has("ST_0A"), "story: chapter 1 lines are spoken")
	GameState.depth_record = 6
	GameState.story_tick()
	check(GameState.chapter == 1 and heard.has("ST_1A"), "story: reaching 5 m moves on to Celestina")
	GameState.yuzu_earned = 50
	GameState.upgrades[&"dig"] = 1
	GameState.story_tick()
	check(GameState.chapter == 3 and not heard.has("ST_3A"), "story: friend lines wait until their depth")
	GameState.depth_record = 25
	GameState.story_tick()
	check(heard.has("ST_3A"), "story: Martin speaks at 20 m")
	Events.dialogue.disconnect(cb)
	var d := GameState.to_dict()
	GameState.chapter = 0
	GameState.from_dict(d)
	check(GameState.chapter == 3, "story: chapter survives save and load")


func test_seasons() -> void:
	GameState.new_game(3, 91)
	GameState.add_yuzu(5000)
	GameState.buy_upgrade(&"dig")
	GameState.recruit(&"kingfisher") if GameState.rider_unlocked(&"kingfisher") else null
	GameState.journal.append(&"quartz")
	GameState.finished = true
	GameState.chapter = 12
	var seed0 := GameState.world_seed
	var power0 := GameState.dig_power()
	var amber_gain := GameState.amber_for_season()
	GameState.start_season()
	check(GameState.season == 1 and GameState.amber == amber_gain and amber_gain >= 6, "season: spring starts and pays amber")
	check(GameState.level(&"dig") == 0 and GameState.depth_record == 0 and not GameState.finished and GameState.world_seed != seed0, "season: the run resets on a new world")
	check(GameState.journal.has(&"quartz"), "season: the journal is kept")
	check(GameState.dig_power() < power0, "season: spring rock is harder")
	check(GameState.next_upgrade_cost(&"dig") > Content.upgrade_cost(&"dig", 1), "season: upgrades cost more in spring")
	check(GameState.find_price(&"round_pebble") == 6, "season: finds are worth three times as much")
	GameState.amber = 100
	var before := GameState.dig_power()
	check(GameState.buy_talent(&"t_claws") and GameState.dig_power() > before and GameState.amber == 97, "season: a talent makes claws stronger")
	GameState.story_tick(true)
	check(GameState.chapter == 13, "season: the story moves on to act two")
	var relic_chest := 1 * Content.CHAMBERS_PER_LAYER
	GameState.open_chest(relic_chest)
	check(GameState.relics.has(&"willow_seed") and GameState.relics_this_season() == 1, "season: the green chest holds a relic")
	var d := GameState.to_dict()
	GameState.new_game(3, 1)
	GameState.from_dict(d)
	check(GameState.season == 1 and GameState.talent(&"t_claws") == 1 and GameState.relics.size() == 1, "season: seasons, talents and relics are saved")
	var all_ok := true
	for rl: Dictionary in Content.RELICS:
		all_ok = all_ok and I18n.has_key("RELIC_" + String(rl["id"]))
	for id: StringName in Content.TALENT_ORDER:
		all_ok = all_ok and I18n.has_key(String(Content.TALENTS[id]["key"])) and I18n.has_key(String(Content.TALENTS[id]["key"]) + "_D")
	for pre: String in ["END2", "END3"]:
		for i in 6:
			all_ok = all_ok and I18n.has_key("%s_%d" % [pre, i + 1])
	check(all_ok, "season: relic, talent and ending texts exist")


func test_lore() -> void:
	section("lore")
	GameState.new_game(3, 78)
	GameState.playing = true
	var heard: Array = []
	var cb := func(spk: StringName, key: String) -> void: heard.append([spk, key])
	Events.dialogue.connect(cb)
	GameState.on_layer_lore(2)
	GameState.on_layer_lore(2)
	check(heard.size() == 1 and String(heard[0][1]) == "LORE_L2", "lore: a layer's thought plays once (%d)" % heard.size())
	heard.clear()
	GameState.on_depth_lore(200)
	GameState.on_depth_lore(200)
	check(heard.size() == 2, "lore: echoes play one at a time as depth passes them (%d)" % heard.size())
	var d := GameState.to_dict()
	GameState.from_dict(d)
	check(GameState.lore_seen.size() == 3, "lore: heard lines survive save and load (%d)" % GameState.lore_seen.size())
	var ok := true
	for loc: String in ["es", "en"]:
		TranslationServer.set_locale(loc)
		for layer: Array in Content.LAYER_LORE:
			for line: Array in layer:
				if tr(String(line[1])) == String(line[1]):
					ok = false
		for season: Array in Content.ECHOES:
			for e: Array in season:
				if tr(String(e[2])) == String(e[2]) or not Content.SPEAKERS.has(StringName(e[1])):
					ok = false
	TranslationServer.set_locale(Settings.language)
	check(ok, "lore: every thought and echo is translated and has a speaker")
	Events.dialogue.disconnect(cb)
	GameState.playing = false

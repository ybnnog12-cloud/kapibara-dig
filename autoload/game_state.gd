extends Node
## The live run: money, bag, upgrades, friends, journal. No scene references.

const SAVE_VERSION := 3

var slot := 1
var world_seed := 0
var created_at := ""
var playtime := 0.0
var yuzu := 0
var yuzu_earned := 0
var bag: Dictionary = {}          # StringName -> int
var upgrades: Dictionary = {}     # StringName -> int level
var riders_owned: Array[StringName] = []
var riders_seated: Array[StringName] = []
var riders_met: Array[StringName] = []   # announced at the perch
var journal: Array[StringName] = []
var depth_record := 0
var plugs := 0
var ropes_left := 0
var stamina := 0.0
var finished := false
var tutorial: Dictionary = {}
var bath_stage := 0
var player_pos := Vector3.ZERO
var player_yaw := PI
var world_diff: Array = []
var world_water: Array = []
var playing := false
var chests: Array[int] = []           # opened chamber indices
var achievements: Array[StringName] = []
var decor: Array[StringName] = []
var cells_dug := 0
var chapter := 0
var chapter_spoken := false
var lore_seen: Array[String] = []   # layer thoughts and ground echoes already heard
# seasons (prestige): kept across seasons
var season := 0
var amber := 0
var talents: Dictionary = {}          # StringName -> level
var relics: Array[StringName] = []
var season_earned := 0
var guest_home: Dictionary = {}       # while visiting someone else's world: our own world, kept safe


func new_game(p_slot: int, p_seed: int) -> void:
	guest_home = {}
	slot = p_slot
	world_seed = p_seed
	created_at = Time.get_datetime_string_from_system(true)
	playtime = 0.0
	yuzu = 0
	yuzu_earned = 0
	bag = {}
	upgrades = {}
	for k: StringName in Content.UPGRADE_ORDER:
		upgrades[k] = 0
	riders_owned = []
	riders_seated = []
	riders_met = []
	journal = []
	depth_record = 0
	plugs = 2
	finished = false
	tutorial = {}
	bath_stage = 0
	chests = []
	achievements = []
	decor = []
	cells_dug = 0
	chapter = 0
	lore_seen.clear()
	chapter_spoken = false
	season = 0
	amber = 0
	talents = {}
	relics = []
	season_earned = 0
	player_pos = Vector3.ZERO
	player_yaw = PI
	world_diff = []
	world_water = []
	refill()


func _process(delta: float) -> void:
	if playing and not get_tree().paused:
		playtime += delta
		_ach_t += delta
		if _ach_t > 0.5:
			_ach_t = 0.0
			check_achievements()
			story_tick()


var _ach_t := 0.0


# ---------- derived stats ----------

func level(kind: StringName) -> int:
	return int(upgrades.get(kind, 0))


func talent(id: StringName) -> int:
	return int(talents.get(id, 0))


func talent_bonus(id: StringName) -> float:
	return float(Content.TALENTS[id]["per"]) * talent(id)


func season_hard() -> float:
	return float(Content.season_def(season)["hard"])


func season_value() -> float:
	return float(Content.season_def(season)["value"])


func dig_power() -> float:
	return float(Content.upgrade_value(&"dig", level(&"dig"))) * (1.0 + talent_bonus(&"t_claws")) / season_hard()


## What one find sells for this season.
func find_price(id: StringName) -> int:
	return int(round(float(Content.find(id).get("value", 0)) * season_value() * (1.0 + talent_bonus(&"t_trade"))))


func tool_tier() -> int:
	return level(&"dig")


func bag_capacity() -> int:
	var cap := int(Content.upgrade_value(&"bag", level(&"bag"))) + int(talent_bonus(&"t_pack"))
	if has_seated(&"orange_monkey"):
		cap = int(round(cap * float(Content.rider(&"orange_monkey")["value"])))
	return cap


func max_stamina() -> float:
	return float(Content.upgrade_value(&"stamina", level(&"stamina"))) * (1.0 + talent_bonus(&"t_breath"))


func light_radius() -> float:
	return float(Content.upgrade_value(&"light", level(&"light")))


func rope_charges() -> int:
	return int(Content.upgrade_value(&"rope", level(&"rope")))


func seats() -> int:
	return int(Content.upgrade_value(&"seat", level(&"seat")))


func has_seated(id: StringName) -> bool:
	return riders_seated.has(id)


func bag_count() -> int:
	var n := 0
	for k: StringName in bag:
		n += int(bag[k])
	return n


func bag_value() -> int:
	var v := 0
	for k: StringName in bag:
		v += int(bag[k]) * find_price(k)
	return v


func bag_full() -> bool:
	return bag_count() >= bag_capacity()


# ---------- actions ----------

func refill() -> void:
	stamina = max_stamina()
	ropes_left = rope_charges()
	Events.stamina_changed.emit()


## Returns true if the find went into the bag.
func add_find(id: StringName) -> bool:
	if not Content.has_find(id):
		return false
	var first := not journal.has(id)
	if first:
		journal.append(id)
	if bag_full():
		return false
	bag[id] = int(bag.get(id, 0)) + 1
	Events.find_collected.emit(id)
	Events.bag_changed.emit()
	if first and int(Content.find(id)["rarity"]) == 2:
		Events.toast.emit(tr("TOAST_RARE") % tr("FIND_" + String(id)), 2)
	return true


## Sells the whole bag from anywhere at the basket rate (upgrade "basket"). Returns yuzu earned.
func sell_remote() -> int:
	var pct := int(Content.upgrade_value(&"basket", level(&"basket")))
	if pct <= 0 or bag.is_empty():
		return 0
	var total := int(floor(bag_value() * pct / 100.0))
	bag.clear()
	add_yuzu(total)
	Events.bag_changed.emit()
	return total


func open_chest(index: int) -> int:
	if chests.has(index):
		return 0
	chests.append(index)
	var layer := index / Content.CHAMBERS_PER_LAYER
	var reward: int = int(Content.CHEST_YUZU[clampi(layer, 0, Content.CHEST_YUZU.size() - 1)] * season_value())
	add_yuzu(reward)
	var relic := Content.relic_in_chest(season, index)
	if relic != &"" and not relics.has(relic):
		relics.append(relic)
		Events.toast.emit(tr("TOAST_RELIC") % tr("RELIC_" + String(relic)), 2)
	check_achievements()
	return reward


func buy_decor(id: StringName) -> bool:
	var d := Content.decor(id)
	if d.is_empty() or decor.has(id) or bath_stage < 1 or not can_afford(int(d["cost"])):
		return false
	yuzu -= int(d["cost"])
	decor.append(id)
	Events.yuzu_changed.emit()
	Events.riders_changed.emit()   # the hub listens to this to rebuild props
	check_achievements()
	return true


func achievement_progress(a: Dictionary) -> int:
	match String(a["kind"]):
		"dug": return cells_dug
		"earned": return yuzu_earned
		"depth": return depth_record
		"finished": return 1 if finished else 0
		"journal": return journal.size()
		"friends": return riders_owned.size()
		"chests": return chests.size()
		"decor": return decor.size()
		"season": return season
		"relics": return relics.size()
		"talents": return talent_levels()
	return 0


func talent_levels() -> int:
	var n := 0
	for k: StringName in talents:
		n += int(talents[k])
	return n


func check_achievements() -> void:
	for a: Dictionary in Content.ACHIEVEMENTS:
		if not achievements.has(a["id"]) and achievement_progress(a) >= int(a["n"]):
			achievements.append(a["id"])
			Events.toast.emit(tr("ACH_" + String(a["id"])), 3)
			Audio.play("rare", 1.2, -6.0)


func use_stamina(amount: float) -> bool:
	if stamina < amount:
		return false
	stamina -= amount
	Events.stamina_changed.emit()
	return true


func regen_stamina(amount: float) -> void:
	var before := stamina
	stamina = minf(stamina + amount, max_stamina())
	if stamina != before:
		Events.stamina_changed.emit()


func sell_all() -> int:
	var total := bag_value()
	bag.clear()
	add_yuzu(total)
	Events.bag_changed.emit()
	return total


func add_yuzu(n: int) -> void:
	yuzu += n
	if n > 0:
		yuzu_earned += n
		season_earned += n
	Events.yuzu_changed.emit()


func can_afford(n: int) -> bool:
	return yuzu >= n


func next_upgrade_cost(kind: StringName) -> int:
	var lv := level(kind)
	if lv >= Content.upgrade_max(kind):
		return -1
	return int(round(Content.upgrade_cost(kind, lv + 1) * float(Content.season_def(season)["cost"])))


func buy_upgrade(kind: StringName) -> bool:
	var cost := next_upgrade_cost(kind)
	if cost < 0 or not can_afford(cost):
		return false
	yuzu -= cost
	upgrades[kind] = level(kind) + 1
	if kind == &"stamina":
		stamina = max_stamina()
	if kind == &"rope":
		ropes_left = rope_charges()
	Events.yuzu_changed.emit()
	Events.upgrade_bought.emit(kind, level(kind))
	Events.stamina_changed.emit()
	Events.bag_changed.emit()
	return true


func buy_plug() -> bool:
	if plugs >= Content.PLUG_MAX or not can_afford(Content.PLUG_COST):
		return false
	yuzu -= Content.PLUG_COST
	plugs += 1
	Events.yuzu_changed.emit()
	return true


func rider_unlocked(id: StringName) -> bool:
	return depth_record >= int(Content.rider(id).get("depth", 99999))


func recruit(id: StringName) -> bool:
	var r := Content.rider(id)
	if r.is_empty() or riders_owned.has(id) or not rider_unlocked(id):
		return false
	if not can_afford(int(r["cost"])):
		return false
	yuzu -= int(r["cost"])
	riders_owned.append(id)
	if riders_seated.size() < seats():
		riders_seated.append(id)
	Events.yuzu_changed.emit()
	Events.riders_changed.emit()
	Events.bag_changed.emit()
	return true


func seat(id: StringName) -> bool:
	if not riders_owned.has(id) or riders_seated.has(id) or riders_seated.size() >= seats():
		return false
	riders_seated.append(id)
	Events.riders_changed.emit()
	Events.bag_changed.emit()
	return true


func unseat(id: StringName) -> void:
	riders_seated.erase(id)
	# monkey leaving can shrink the bag: extra finds stay (no loss), bag just reads full
	Events.riders_changed.emit()
	Events.bag_changed.emit()


func update_depth(d: int) -> void:
	if d > depth_record:
		var old := depth_record
		depth_record = d
		for r: Dictionary in Content.RIDERS:
			var need := int(r["depth"])
			if old < need and d >= need and not riders_met.has(r["id"]):
				riders_met.append(r["id"])
				Events.toast.emit(tr("TOAST_RIDER_NEW") % tr("RIDER_" + String(r["id"])), 1)
		var stage := compute_bath_stage()
		if stage > bath_stage:
			bath_stage = stage
			Events.toast.emit(tr("TOAST_BATH"), 1)


# ---------- story ----------

func story_goal_done(ch: Dictionary) -> bool:
	match String(ch.get("goal", "none")):
		"depth":
			return depth_record >= int(ch.get("value", 0))
		"earned":
			return yuzu_earned >= int(ch.get("value", 1))
		"upgrade":
			return level(ch["id"]) >= int(ch.get("value", 1))
		"rider":
			return riders_owned.has(ch["id"])
		"chests":
			return chests.size() >= int(ch.get("value", 1))
		"finish":
			return finished
		"season":
			return season >= int(ch.get("value", 1))
		"relic":
			return relics_this_season() >= int(ch.get("value", 1))
		"s_earned":
			return season_earned >= int(ch.get("value", 1))
		"talent":
			return talent_levels() >= int(ch.get("value", 1))
	return false


func relics_this_season() -> int:
	var n := 0
	for rl: Dictionary in Content.RELICS:
		if int(rl["season"]) == season and relics.has(rl["id"]):
			n += 1
	return n


## Where the next relic of this season waits (layer index), or -1.
func next_relic_layer() -> int:
	for rl: Dictionary in Content.RELICS:
		if int(rl["season"]) == season and not relics.has(rl["id"]):
			return int(rl["layer"])
	return -1


# ---------- seasons ----------

## Amber the season just finished is worth.
func amber_for_season() -> int:
	var base := 6 + int(floor(sqrt(float(season_earned) / (150.0 * season_value()))))
	return base + chests.size() + relics_this_season() * 3


func can_buy_talent(id: StringName) -> bool:
	var lv := talent(id)
	return lv < Content.talent_max(id) and amber >= int(Content.TALENTS[id]["costs"][lv])


func buy_talent(id: StringName) -> bool:
	if not can_buy_talent(id):
		return false
	amber -= int(Content.TALENTS[id]["costs"][talent(id)])
	talents[id] = talent(id) + 1
	Events.yuzu_changed.emit()
	Events.bag_changed.emit()
	Events.stamina_changed.emit()
	check_achievements()
	return true


## The spring flood refills the tunnel: a new, harder season. Friends, journal, relics,
## talents, achievements and the spa stay; the run (claws, bag, money, depth) starts over.
func start_season() -> void:
	amber += amber_for_season()
	season += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(world_seed + season * 7919)
	world_seed = rng.randi_range(1, 2000000000)
	season_earned = 0
	yuzu = int(talent_bonus(&"t_start") * season_value())
	bag = {}
	for k: StringName in Content.UPGRADE_ORDER:
		upgrades[k] = 0
	while riders_seated.size() > seats():
		riders_seated.pop_back()
	depth_record = 0
	plugs = 2
	finished = false
	chests = []
	player_pos = Vector3.ZERO
	player_yaw = PI
	world_diff = []
	world_water = []
	var first: int = Content.SEASON_CHAPTER[mini(season, Content.SEASON_CHAPTER.size() - 1)]
	if chapter < first:
		chapter = first
		chapter_spoken = false
		Events.chapter_changed.emit()
	refill()
	check_achievements()
	Events.yuzu_changed.emit()
	Events.bag_changed.emit()
	Events.riders_changed.emit()


## Moves the story on. Silent: skips lines (used when loading old saves and in tests).
func story_tick(silent: bool = false) -> void:
	for guard in Content.STORY.size() + 1:
		if chapter >= Content.STORY.size():
			return
		var ch: Dictionary = Content.STORY[chapter]
		if story_goal_done(ch) and chapter < Content.STORY.size() - 1:
			chapter += 1
			chapter_spoken = false
			Events.chapter_changed.emit()
			continue
		if not chapter_spoken and depth_record >= int(ch.get("at", 0)):
			chapter_spoken = true
			if not silent:
				for line: Array in ch["lines"]:
					Events.dialogue.emit(StringName(line[0]), String(line[1]))
		return


## The current objective in words, with progress.
func objective_text() -> String:
	if chapter >= Content.STORY.size():
		return ""
	var ch: Dictionary = Content.STORY[chapter]
	var key := String(ch["key"])
	match String(ch.get("goal", "none")):
		"depth":
			return tr(key + "_O") % [mini(depth_record, int(ch["value"])), int(ch["value"])]
		"rider":
			var name := tr("RIDER_" + String(ch["id"]))
			var r := Content.rider(ch["id"])
			if depth_record < int(r.get("depth", 0)):
				return tr("OBJ_FIND_RIDER") % [name, int(r.get("depth", 0)), depth_record]
			return tr("OBJ_RECRUIT") % [name, int(r.get("cost", 0))]
		"relic":
			var layer := next_relic_layer()
			var where := tr(String(Content.LAYERS[layer]["key"])) if layer >= 0 else ""
			return tr("OBJ_RELIC") % [where, relics_this_season(), int(ch["value"])]
		"s_earned":
			return tr(key + "_O") % [mini(season_earned, int(ch["value"])), int(ch["value"])]
	return tr(key + "_O")


## Numeric progress of the current objective as (current, target), or (-1, -1) if it has none.
func objective_progress() -> Vector2i:
	if chapter >= Content.STORY.size():
		return Vector2i(-1, -1)
	var ch: Dictionary = Content.STORY[chapter]
	match String(ch.get("goal", "none")):
		"depth":
			return Vector2i(mini(depth_record, int(ch["value"])), int(ch["value"]))
		"relic":
			return Vector2i(relics_this_season(), int(ch["value"]))
		"s_earned":
			return Vector2i(mini(season_earned, int(ch["value"])), int(ch["value"]))
		"rider":
			var r := Content.rider(ch["id"])
			if depth_record < int(r.get("depth", 0)):
				return Vector2i(depth_record, int(r.get("depth", 0)))
			return Vector2i(mini(yuzu, int(r.get("cost", 0))), int(r.get("cost", 0)))
	return Vector2i(-1, -1)


func compute_bath_stage() -> int:
	if finished:
		return 3
	if depth_record >= 250:
		return 2
	if depth_record >= 120:
		return 1
	return 0


# ---------- save data ----------

## Online guest: play in the host's world, but keep our own world for when we come home.
func enter_guest(snap: Dictionary) -> void:
	if guest_home.is_empty():
		guest_home = {"seed": world_seed, "diff": world_diff, "water": world_water,
			"pos": player_pos, "yaw": player_yaw, "chests": chests.duplicate()}
	world_seed = int(snap.get("seed", world_seed))
	world_diff = snap.get("diff", [])
	world_water = snap.get("water", [])
	player_pos = Vector3.ZERO
	player_yaw = PI
	chests = []


func leave_guest() -> void:
	if guest_home.is_empty():
		return
	world_seed = int(guest_home["seed"])
	world_diff = guest_home["diff"]
	world_water = guest_home["water"]
	player_pos = guest_home["pos"]
	player_yaw = float(guest_home["yaw"])
	chests.assign(guest_home["chests"])
	guest_home = {}


func to_dict() -> Dictionary:
	var d := _to_dict_raw()
	if not guest_home.is_empty():
		var hp: Vector3 = guest_home["pos"]
		d["seed"] = guest_home["seed"]
		d["dug"] = guest_home["diff"]
		d["water"] = guest_home["water"]
		d["player"] = {"x": hp.x, "y": hp.y, "z": hp.z, "yaw": guest_home["yaw"]}
		d["chests"] = (guest_home["chests"] as Array).duplicate()
	return d


func _to_dict_raw() -> Dictionary:
	var b := []
	for k: StringName in bag:
		b.append({"id": String(k), "n": int(bag[k])})
	var up := {}
	for k: StringName in upgrades:
		up[String(k)] = int(upgrades[k])
	return {
		"version": SAVE_VERSION,
		"slot": slot,
		"created_at": created_at,
		"updated_at": Time.get_datetime_string_from_system(true),
		"playtime_s": playtime,
		"seed": world_seed,
		"depth_record": depth_record,
		"yuzu": yuzu,
		"yuzu_earned": yuzu_earned,
		"bag": b,
		"upgrades": up,
		"riders_owned": _to_strings(riders_owned),
		"riders_seated": _to_strings(riders_seated),
		"riders_met": _to_strings(riders_met),
		"journal": _to_strings(journal),
		"bath_stage": bath_stage,
		"plugs": plugs,
		"tutorial": tutorial,
		"dug": world_diff,
		"water": world_water,
		"player": {"x": player_pos.x, "y": player_pos.y, "z": player_pos.z, "yaw": player_yaw},
		"finished": finished,
		"chests": chests.duplicate(),
		"achievements": _to_strings(achievements),
		"decor": _to_strings(decor),
		"cells_dug": cells_dug,
		"chapter": chapter,
		"chapter_spoken": chapter_spoken,
		"lore": lore_seen.duplicate(),
		"season": season,
		"amber": amber,
		"talents": _talents_dict(),
		"relics": _to_strings(relics),
		"season_earned": season_earned,
	}


func _talents_dict() -> Dictionary:
	var t := {}
	for k: StringName in talents:
		t[String(k)] = int(talents[k])
	return t


## Loads a (migrated) save dict, dropping anything unknown instead of crashing.
func from_dict(d: Dictionary) -> void:
	guest_home = {}
	new_game(int(d.get("slot", 1)), int(d.get("seed", 0)))
	created_at = str(d.get("created_at", created_at))
	playtime = maxf(0.0, float(d.get("playtime_s", 0.0)))
	depth_record = maxi(0, int(d.get("depth_record", 0)))
	yuzu = maxi(0, int(d.get("yuzu", 0)))
	yuzu_earned = maxi(yuzu, int(d.get("yuzu_earned", 0)))
	var ups: Dictionary = d.get("upgrades", {})
	for k: StringName in Content.UPGRADE_ORDER:
		upgrades[k] = clampi(int(ups.get(String(k), 0)), 0, Content.upgrade_max(k))
	for e: Variant in d.get("bag", []):
		if e is Dictionary and Content.has_find(StringName(str(e.get("id", "")))):
			var id := StringName(str(e["id"]))
			bag[id] = int(bag.get(id, 0)) + maxi(1, int(e.get("n", 1)))
	for s: Variant in d.get("journal", []):
		if Content.has_find(StringName(str(s))) and not journal.has(StringName(str(s))):
			journal.append(StringName(str(s)))
	for s: Variant in d.get("riders_owned", []):
		var id := StringName(str(s))
		if not Content.rider(id).is_empty() and not riders_owned.has(id):
			riders_owned.append(id)
	for s: Variant in d.get("riders_met", []):
		var id := StringName(str(s))
		if not Content.rider(id).is_empty() and not riders_met.has(id):
			riders_met.append(id)
	for s: Variant in d.get("riders_seated", []):
		var id := StringName(str(s))
		if riders_owned.has(id) and not riders_seated.has(id) and riders_seated.size() < seats():
			riders_seated.append(id)
	plugs = clampi(int(d.get("plugs", 0)), 0, Content.PLUG_MAX)
	finished = bool(d.get("finished", false))
	tutorial = d.get("tutorial", {}) if d.get("tutorial", {}) is Dictionary else {}
	bath_stage = maxi(int(d.get("bath_stage", 0)), compute_bath_stage())
	var p: Dictionary = d.get("player", {}) if d.get("player", {}) is Dictionary else {}
	player_pos = Vector3(float(p.get("x", 0.0)), float(p.get("y", 0.0)), float(p.get("z", 0.0)))
	player_yaw = float(p.get("yaw", PI))
	for v: Variant in (d.get("chests", []) if d.get("chests", []) is Array else []):
		var ci := int(v)
		if ci >= 0 and ci < Content.LAYERS.size() * Content.CHAMBERS_PER_LAYER and not chests.has(ci):
			chests.append(ci)
	for v: Variant in (d.get("decor", []) if d.get("decor", []) is Array else []):
		var did := StringName(str(v))
		if not Content.decor(did).is_empty() and not decor.has(did):
			decor.append(did)
	for v: Variant in (d.get("achievements", []) if d.get("achievements", []) is Array else []):
		var aid := StringName(str(v))
		for a: Dictionary in Content.ACHIEVEMENTS:
			if a["id"] == aid and not achievements.has(aid):
				achievements.append(aid)
	cells_dug = maxi(0, int(d.get("cells_dug", 0)))
	season = maxi(0, int(d.get("season", 0)))
	amber = maxi(0, int(d.get("amber", 0)))
	var td: Dictionary = d.get("talents", {}) if d.get("talents", {}) is Dictionary else {}
	for k: StringName in Content.TALENT_ORDER:
		var lv := clampi(int(td.get(String(k), 0)), 0, Content.talent_max(k))
		if lv > 0:
			talents[k] = lv
	for v: Variant in (d.get("relics", []) if d.get("relics", []) is Array else []):
		var rid := StringName(str(v))
		for rl: Dictionary in Content.RELICS:
			if rl["id"] == rid and not relics.has(rid):
				relics.append(rid)
	season_earned = maxi(0, int(d.get("season_earned", yuzu_earned if season == 0 else 0)))
	chapter = clampi(int(d.get("chapter", 0)), 0, Content.STORY.size() - 1)
	chapter_spoken = bool(d.get("chapter_spoken", false))
	lore_seen.clear()
	for v: Variant in (d.get("lore", []) if d.get("lore", []) is Array else []):
		lore_seen.append(str(v))
	story_tick(true)
	world_diff = d.get("dug", []) if d.get("dug", []) is Array else []
	world_water = d.get("water", []) if d.get("water", []) is Array else []
	refill()


func _to_strings(a: Array) -> Array:
	var out := []
	for s: Variant in a:
		out.append(String(s))
	return out


# ---------------- lore: layer thoughts and ground echoes ----------------

func _lore_once(key: String, lines: Array) -> void:
	if lore_seen.has(key):
		return
	lore_seen.append(key)
	for line: Array in lines:
		Events.dialogue.emit(StringName(line[0]), String(line[1]))


func on_layer_lore(layer: int) -> void:
	if not playing or layer < 0 or layer >= Content.LAYER_LORE.size():
		return
	_lore_once("L%d" % layer, Content.LAYER_LORE[layer])


func on_depth_lore(d: int) -> void:
	if not playing or season >= Content.ECHOES.size():
		return
	for e: Array in Content.ECHOES[season]:
		if d >= int(e[0]):
			var key := "E%d_%d" % [season, int(e[0])]
			if not lore_seen.has(key):
				_lore_once(key, [[e[1], e[2]]])
				return

extends Node
## All game content as data tables: tiles, layers, finds, upgrades, riders.
## Numbers here are tuned with tools/balance_sim.gd (run the tests to see it).

const PLOT := 16                 # the dig plot is PLOT x PLOT metres
const DEPTH := 400               # metres of ground below the surface
const CRUST_DEPTH := 388         # depth of the spring crust (2 rows thick)
const GARDEN_MIN := -12          # walkable garden (x and z) around the plot
const GARDEN_MAX := 28
const FIND_CHANCE := 0.10        # chance a natural cell holds a find
const DIG_INTERVAL := 0.2        # seconds between hits
const REACH := 3.2               # how far the claws reach (m)
const PLUG_COST := 3
const PLUG_MAX := 10

enum T { AIR, MUD, CLAY, ROOTS, GRAVEL, SANDSTONE, LIMESTONE, WETROCK, BASALT, CRUST, POCKET, BORDER, PLUG, PACKED, GRASS, PEBBLE, DEEP }
const TILE_COUNT := 17

# key, hardness, min tool tier, colours, flags
var TILES: Array[Dictionary] = [
	{"key": "AIR", "hard": 0.0, "tier": 0, "col": Color(0, 0, 0, 0), "col2": Color(0, 0, 0, 0), "solid": false, "breakable": false},
	{"key": "TILE_MUD", "hard": 1.0, "tier": 0, "col": Color("6b4a2e"), "col2": Color("7d5838"), "solid": true, "breakable": true},
	{"key": "TILE_CLAY", "hard": 2.0, "tier": 1, "col": Color("a5583a"), "col2": Color("b86b4a"), "solid": true, "breakable": true},
	{"key": "TILE_ROOTS", "hard": 3.0, "tier": 2, "col": Color("5a3f2b"), "col2": Color("694a33"), "solid": true, "breakable": true},
	{"key": "TILE_GRAVEL", "hard": 1.5, "tier": 2, "col": Color("6d6a63"), "col2": Color("85817a"), "solid": true, "breakable": true, "loose": true},
	{"key": "TILE_SANDSTONE", "hard": 4.0, "tier": 3, "col": Color("b58d55"), "col2": Color("c9a36a"), "solid": true, "breakable": true},
	{"key": "TILE_LIMESTONE", "hard": 5.0, "tier": 3, "col": Color("b9b2a0"), "col2": Color("cfc8b5"), "solid": true, "breakable": true},
	{"key": "TILE_WETROCK", "hard": 6.0, "tier": 4, "col": Color("3d4d5c"), "col2": Color("4c6070"), "solid": true, "breakable": true},
	{"key": "TILE_BASALT", "hard": 8.0, "tier": 5, "col": Color("2a2628"), "col2": Color("3a3436"), "solid": true, "breakable": true},
	{"key": "TILE_CRUST", "hard": 12.0, "tier": 5, "col": Color("7a3a1c"), "col2": Color("a04c20"), "solid": true, "breakable": true},
	{"key": "TILE_POCKET", "hard": 1.0, "tier": 0, "col": Color("5b5f6e"), "col2": Color("6c7385"), "solid": true, "breakable": true, "pocket": true},
	{"key": "TILE_BORDER", "hard": 0.0, "tier": 99, "col": Color("1c1715"), "col2": Color("26201d"), "solid": true, "breakable": false},
	{"key": "TILE_PLUG", "hard": 1.0, "tier": 0, "col": Color("b0704e"), "col2": Color("c4805c"), "solid": true, "breakable": true},
	{"key": "TILE_PACKED", "hard": 0.0, "tier": 99, "col": Color("5e4129"), "col2": Color("6f4d31"), "solid": true, "breakable": false},
	{"key": "TILE_GRASS", "hard": 1.0, "tier": 0, "col": Color("6b4a2e"), "col2": Color("7d5838"), "solid": true, "breakable": true},
	{"key": "TILE_PEBBLE", "hard": 3.0, "tier": 1, "col": Color("6b4a2e"), "col2": Color("7d5838"), "solid": true, "breakable": true},
	{"key": "TILE_DEEP", "hard": 0.0, "tier": 99, "col": Color("3a1a10"), "col2": Color("4a2214"), "solid": true, "breakable": false},
]

# Depth layers. "tiles" are generation weights. "pockets" = water blobs per 100 rows.
var LAYERS: Array[Dictionary] = [
	{"key": "LAYER_0", "from": 0, "to": 25, "tiles": {T.MUD: 92, T.PEBBLE: 8}, "pockets": 0.0,
		"back": Color("3a2816"), "root": 0, "mood": 0},
	{"key": "LAYER_1", "from": 25, "to": 70, "tiles": {T.CLAY: 94, T.PEBBLE: 6}, "pockets": 4.0,
		"back": Color("4a2418"), "root": 2, "mood": 0},
	{"key": "LAYER_2", "from": 70, "to": 120, "tiles": {T.ROOTS: 90, T.GRAVEL: 10}, "pockets": 4.0,
		"back": Color("2c1e14"), "root": -3, "mood": 1},
	{"key": "LAYER_3", "from": 120, "to": 180, "tiles": {T.GRAVEL: 55, T.SANDSTONE: 45}, "pockets": 3.0,
		"back": Color("3a3024"), "root": 5, "mood": 1},
	{"key": "LAYER_4", "from": 180, "to": 250, "tiles": {T.LIMESTONE: 90, T.GRAVEL: 10}, "pockets": 4.0,
		"back": Color("3c3a32"), "root": 0, "mood": 2},
	{"key": "LAYER_5", "from": 250, "to": 320, "tiles": {T.WETROCK: 92, T.GRAVEL: 8}, "pockets": 9.0,
		"back": Color("1a2430"), "root": -5, "mood": 2},
	{"key": "LAYER_6", "from": 320, "to": 400, "tiles": {T.BASALT: 100}, "pockets": 0.0,
		"back": Color("2a1612"), "root": -2, "mood": 3},
]

# Three finds per layer: common, uncommon, rare. shape drives the icon art.
var FINDS: Array[Dictionary] = [
	{"id": &"round_pebble", "layer": 0, "rarity": 0, "value": 2, "shape": "stone", "col": Color("9c968c")},
	{"id": &"lost_button", "layer": 0, "rarity": 1, "value": 5, "shape": "coin", "col": Color("c8a15a")},
	{"id": &"snail_shell", "layer": 0, "rarity": 2, "value": 12, "shape": "shell", "col": Color("e0c9a0")},
	{"id": &"clay_shard", "layer": 1, "rarity": 0, "value": 6, "shape": "shard", "col": Color("c7704a")},
	{"id": &"red_ochre", "layer": 1, "rarity": 1, "value": 11, "shape": "stone", "col": Color("b03a2a")},
	{"id": &"frog_charm", "layer": 1, "rarity": 2, "value": 30, "shape": "bead", "col": Color("5aa860")},
	{"id": &"root_knot", "layer": 2, "rarity": 0, "value": 14, "shape": "bone", "col": Color("c9a36b")},
	{"id": &"beetle_wing", "layer": 2, "rarity": 1, "value": 24, "shape": "shard", "col": Color("3e8f7a")},
	{"id": &"amber_bead", "layer": 2, "rarity": 2, "value": 60, "shape": "bead", "col": Color("e8a23a")},
	{"id": &"flint", "layer": 3, "rarity": 0, "value": 30, "shape": "shard", "col": Color("55565e")},
	{"id": &"quartz", "layer": 3, "rarity": 1, "value": 52, "shape": "gem", "col": Color("e8e4f0")},
	{"id": &"star_stone", "layer": 3, "rarity": 2, "value": 130, "shape": "star", "col": Color("9fc4ff")},
	{"id": &"ammonite", "layer": 4, "rarity": 0, "value": 70, "shape": "shell", "col": Color("c2b08a")},
	{"id": &"fossil_tooth", "layer": 4, "rarity": 1, "value": 120, "shape": "bone", "col": Color("efe6d0")},
	{"id": &"trilobite", "layer": 4, "rarity": 2, "value": 280, "shape": "bug", "col": Color("8a7a60")},
	{"id": &"river_pearl", "layer": 5, "rarity": 0, "value": 150, "shape": "bead", "col": Color("f4f0ff")},
	{"id": &"jade_pebble", "layer": 5, "rarity": 1, "value": 260, "shape": "stone", "col": Color("4fae7f")},
	{"id": &"sunken_bell", "layer": 5, "rarity": 2, "value": 600, "shape": "bell", "col": Color("d6b04a")},
	{"id": &"obsidian", "layer": 6, "rarity": 0, "value": 300, "shape": "shard", "col": Color("1c1824")},
	{"id": &"sulfur_crystal", "layer": 6, "rarity": 1, "value": 480, "shape": "gem", "col": Color("f2e04a")},
	{"id": &"fire_opal", "layer": 6, "rarity": 2, "value": 1100, "shape": "gem", "col": Color("ff6a3a")},
]

# Upgrades: values[level], costs[level] (cost to reach that level; level 0 is free).
var UPGRADES: Dictionary = {
	&"dig": {"key": "UP_DIG", "values": [1.0, 1.6, 2.4, 3.5, 5.0, 7.0], "costs": [0, 30, 220, 1200, 5200, 16000]},
	&"bag": {"key": "UP_BAG", "values": [8, 14, 22, 32, 45, 60], "costs": [0, 25, 160, 800, 3000, 9500]},
	&"stamina": {"key": "UP_STAMINA", "values": [90, 150, 230, 340, 500], "costs": [0, 45, 260, 1200, 3800]},
	&"light": {"key": "UP_LIGHT", "values": [4.0, 6.0, 8.0, 10.5, 14.0], "costs": [0, 40, 200, 900, 2800]},
	&"rope": {"key": "UP_ROPE", "values": [0, 1, 2, 3], "costs": [0, 90, 700, 3000]},
	&"seat": {"key": "UP_SEAT", "values": [1, 2], "costs": [0, 3500]},
	# upgrades that change how you play, not just numbers
	&"wide": {"key": "UP_WIDE", "values": [1, 5, 9], "costs": [0, 650, 6000]},
	&"whiskers": {"key": "UP_WHISKERS", "values": [0.0, 3.0, 5.0], "costs": [0, 280, 2200]},
	&"climb": {"key": "UP_CLIMB", "values": [2.6, 3.4, 4.4, 5.6], "costs": [0, 120, 900, 3600]},
	&"basket": {"key": "UP_BASKET", "values": [0, 80], "costs": [0, 1800]},
}
const UPGRADE_ORDER: Array[StringName] = [&"dig", &"wide", &"bag", &"basket", &"stamina", &"climb", &"light", &"whiskers", &"rope", &"seat"]

# Hidden burrow chambers: CHAMBERS_PER_LAYER per layer, each with a chest (yuzu + a lore note).
const CHAMBERS_PER_LAYER := 2
const CHEST_YUZU: Array[int] = [40, 120, 300, 700, 1500, 3000, 6000]

# Spa decorations bought at the stall once the bath has started (a yuzu sink with a visible payoff).
var DECOR: Array[Dictionary] = [
	{"id": &"lanterns", "key": "DECOR_LANTERNS", "cost": 400},
	{"id": &"stones", "key": "DECOR_STONES", "cost": 900},
	{"id": &"flowers", "key": "DECOR_FLOWERS", "cost": 1600},
	{"id": &"parasol", "key": "DECOR_PARASOL", "cost": 2600},
	{"id": &"bench", "key": "DECOR_BENCH", "cost": 4000},
	{"id": &"chimes", "key": "DECOR_CHIMES", "cost": 6500},
]

# Achievements unlock in the very first run. kind: what GameState stat is compared with "n".
var ACHIEVEMENTS: Array[Dictionary] = [
	{"id": &"first_dig", "kind": "dug", "n": 1},
	{"id": &"dig_1000", "kind": "dug", "n": 1000},
	{"id": &"first_sale", "kind": "earned", "n": 1},
	{"id": &"rich", "kind": "earned", "n": 25000},
	{"id": &"depth_25", "kind": "depth", "n": 25},
	{"id": &"depth_120", "kind": "depth", "n": 120},
	{"id": &"depth_250", "kind": "depth", "n": 250},
	{"id": &"spring", "kind": "finished", "n": 1},
	{"id": &"half_journal", "kind": "journal", "n": 10},
	{"id": &"full_journal", "kind": "journal", "n": 21},
	{"id": &"first_friend", "kind": "friends", "n": 1},
	{"id": &"all_friends", "kind": "friends", "n": 4},
	{"id": &"first_chest", "kind": "chests", "n": 1},
	{"id": &"all_chests", "kind": "chests", "n": 14},
	{"id": &"decorator", "kind": "decor", "n": 3},
	{"id": &"spring_season", "kind": "season", "n": 1},
	{"id": &"summer_season", "kind": "season", "n": 2},
	{"id": &"free_season", "kind": "season", "n": 3},
	{"id": &"all_relics", "kind": "relics", "n": 6},
	{"id": &"talented", "kind": "talents", "n": 10},
	{"id": &"tycoon", "kind": "earned", "n": 1000000},
]


func decor(id: StringName) -> Dictionary:
	for d: Dictionary in DECOR:
		if d["id"] == id:
			return d
	return {}

# Head-riders: perk kinds spot / carry / shield / float.
## The story: chapters in order. Lines play when a chapter becomes active (and, with "at",
## once the player has reached that depth). The goal moves the story to the next chapter.
## Goal kinds: depth, earned (yuzu), upgrade (id, level), rider (id), chests, finish, none.
var STORY: Array[Dictionary] = [
	{"key": "CH_0", "goal": "depth", "value": 5, "lines": [["yaya", "ST_0A"], ["yaya", "ST_0B"]]},
	{"key": "CH_1", "goal": "earned", "value": 1, "lines": [["garza", "ST_1A"], ["garza", "ST_1B"]]},
	{"key": "CH_2", "goal": "upgrade", "id": &"dig", "value": 1, "lines": [["garza", "ST_2A"]]},
	{"key": "CH_3", "goal": "rider", "id": &"kingfisher", "at": 20, "lines": [["martin", "ST_3A"], ["martin", "ST_3B"]]},
	{"key": "CH_4", "goal": "chests", "value": 1, "lines": [["yaya", "ST_4A"], ["martin", "ST_4B"]]},
	{"key": "CH_5", "goal": "rider", "id": &"orange_monkey", "at": 70, "lines": [["mango", "ST_5A"], ["mango", "ST_5B"]]},
	{"key": "CH_6", "goal": "rider", "id": &"turtle", "at": 120, "lines": [["tula", "ST_6A"], ["tula", "ST_6B"]]},
	{"key": "CH_7", "goal": "depth", "value": 180, "lines": [["tula", "ST_7A"]]},
	{"key": "CH_8", "goal": "rider", "id": &"duckling", "at": 250, "lines": [["pipo", "ST_8A"], ["pipo", "ST_8B"]]},
	{"key": "CH_9", "goal": "depth", "value": 300, "lines": [["martin", "ST_9A"]]},
	{"key": "CH_10", "goal": "depth", "value": 360, "lines": [["tula", "ST_10A"]]},
	{"key": "CH_11", "goal": "finish", "at": 370, "lines": [["voice", "ST_11A"], ["voice", "ST_11B"], ["tula", "ST_11C"]]},
	{"key": "CH_12", "goal": "season", "value": 1, "lines": [["bruno", "ST_12A"], ["yaya", "ST_12B"], ["bruno", "ST_12C"]]},
	# ---- Act II: spring. The flood silted the tunnel; the old willow is thirsty.
	{"key": "CH_13", "goal": "depth", "value": 12, "lines": [["bruno", "ST_13A"], ["yaya", "ST_13B"], ["bruno", "ST_13C"]]},
	{"key": "CH_14", "goal": "relic", "value": 1, "at": 20, "lines": [["sauce", "ST_14A"], ["bruno", "ST_14B"]]},
	{"key": "CH_15", "goal": "s_earned", "value": 6000, "lines": [["garza", "ST_15A"], ["garza", "ST_15B"]]},
	{"key": "CH_16", "goal": "talent", "value": 1, "lines": [["bruno", "ST_16A"]]},
	{"key": "CH_17", "goal": "relic", "value": 2, "at": 110, "lines": [["mango", "ST_17A"], ["sauce", "ST_17B"]]},
	{"key": "CH_18", "goal": "depth", "value": 200, "lines": [["martin", "ST_18A"], ["tula", "ST_18B"]]},
	{"key": "CH_19", "goal": "relic", "value": 3, "at": 240, "lines": [["pipo", "ST_19A"], ["sauce", "ST_19B"]]},
	{"key": "CH_20", "goal": "finish", "at": 360, "lines": [["sauce", "ST_20A"], ["bruno", "ST_20B"]]},
	{"key": "CH_21", "goal": "season", "value": 2, "lines": [["sauce", "ST_21A"], ["bruno", "ST_21B"], ["yaya", "ST_21C"]]},
	# ---- Act III: summer. The river is thinning; its stone heart is cracked.
	{"key": "CH_22", "goal": "depth", "value": 30, "lines": [["tula", "ST_22A"], ["martin", "ST_22B"]]},
	{"key": "CH_23", "goal": "relic", "value": 1, "at": 50, "lines": [["garza", "ST_23A"], ["bruno", "ST_23B"]]},
	{"key": "CH_24", "goal": "upgrade", "id": &"dig", "value": 4, "lines": [["mango", "ST_24A"]]},
	{"key": "CH_25", "goal": "relic", "value": 2, "at": 160, "lines": [["voice", "ST_25A"], ["tula", "ST_25B"]]},
	{"key": "CH_26", "goal": "s_earned", "value": 120000, "lines": [["garza", "ST_26A"], ["yaya", "ST_26B"]]},
	{"key": "CH_27", "goal": "relic", "value": 3, "at": 280, "lines": [["pipo", "ST_27A"], ["bruno", "ST_27B"]]},
	{"key": "CH_28", "goal": "finish", "at": 360, "lines": [["voice", "ST_28A"], ["sauce", "ST_28B"], ["bruno", "ST_28C"]]},
	{"key": "CH_29", "goal": "none", "lines": [["yaya", "ST_29A"], ["bruno", "ST_29B"], ["garza", "ST_29C"]]},
]

## First story chapter of each season (seasons after summer go to the epilogue).
const SEASON_CHAPTER: Array[int] = [0, 13, 22, 29]

## Seasons: each new season the ground is harder and everything is worth more.
## Seasons after summer repeat forever (free play) with growing numbers.
var SEASONS: Array[Dictionary] = [
	{"key": "SEASON_0", "hard": 1.0, "value": 1.0, "cost": 1.0},
	{"key": "SEASON_1", "hard": 2.9, "value": 3.0, "cost": 5.0},
	{"key": "SEASON_2", "hard": 4.8, "value": 8.0, "cost": 15.0},
]


func season_def(s: int) -> Dictionary:
	if s < SEASONS.size():
		return SEASONS[s]
	var k := s - SEASONS.size() + 1
	return {"key": "SEASON_FREE", "hard": 4.8 * pow(1.5, k), "value": 8.0 * pow(2.4, k), "cost": 15.0 * pow(2.6, k)}


## Bruno's talents, bought with spring amber; they stay from season to season.
var TALENTS: Dictionary = {
	&"t_claws": {"key": "TAL_CLAWS", "per": 0.25, "costs": [3, 6, 10, 16, 24, 34]},
	&"t_trade": {"key": "TAL_TRADE", "per": 0.2, "costs": [3, 6, 10, 16, 24]},
	&"t_pack": {"key": "TAL_PACK", "per": 5.0, "costs": [2, 5, 9, 14]},
	&"t_breath": {"key": "TAL_BREATH", "per": 0.3, "costs": [2, 5, 9, 14]},
	&"t_start": {"key": "TAL_START", "per": 250.0, "costs": [3, 8, 14]},
}
const TALENT_ORDER: Array[StringName] = [&"t_claws", &"t_trade", &"t_pack", &"t_breath", &"t_start"]


func talent_max(id: StringName) -> int:
	return (TALENTS[id]["costs"] as Array).size()


## Story relics: one waits in the first burrow chamber of these layers, in that season.
var RELICS: Array[Dictionary] = [
	{"id": &"willow_seed", "season": 1, "layer": 1},
	{"id": &"singing_root", "season": 1, "layer": 3},
	{"id": &"amber_heart", "season": 1, "layer": 5},
	{"id": &"light_scale", "season": 2, "layer": 2},
	{"id": &"stone_tear", "season": 2, "layer": 4},
	{"id": &"river_pulse", "season": 2, "layer": 6},
]


## The relic hidden in this chest this season, or &"".
func relic_in_chest(season: int, chest_index: int) -> StringName:
	if chest_index % CHAMBERS_PER_LAYER != 0:
		return &""
	var layer := chest_index / CHAMBERS_PER_LAYER
	for rl: Dictionary in RELICS:
		if int(rl["season"]) == season and int(rl["layer"]) == layer:
			return rl["id"]
	return &""
## Story speakers: who a line belongs to and the friend icon shown with it.
const SPEAKERS := {
	&"yaya": {"col": Color("e8b27a"), "icon": &"capybara"}, &"garza": {"col": Color("a9c3dd"), "icon": &"heron"},
	&"martin": {"col": Color("5fb4f0"), "icon": &"kingfisher"}, &"mango": {"col": Color("f0a04a"), "icon": &"orange_monkey"},
	&"tula": {"col": Color("9bc26a"), "icon": &"turtle"}, &"pipo": {"col": Color("f6d65a"), "icon": &"duckling"},
	&"bruno": {"col": Color("c9a0d8"), "icon": &"mole"}, &"voice": {"col": Color("b9b0a8")},
	&"sauce": {"col": Color("9fd39a")},
	&"kapi": {"col": Color("f2c14e"), "icon": &"capybara"},
}

## Kapi's own thoughts the first time she reaches each layer.
const LAYER_LORE: Array = [
	[["kapi", "LORE_L0"]], [["kapi", "LORE_L1"]], [["kapi", "LORE_L2"]], [["kapi", "LORE_L3"]],
	[["kapi", "LORE_L4"]], [["kapi", "LORE_L5"]], [["kapi", "LORE_L6"]],
]

## Echoes heard through the ground, per season: [depth, speaker, key].
## Winter: Bruno, lost below. Spring: the Old Willow through its roots. Summer: the river itself.
const ECHOES: Array = [
	[[15, "voice", "ECHO_0A"], [60, "voice", "ECHO_0B"], [140, "voice", "ECHO_0C"], [230, "voice", "ECHO_0D"]],
	[[40, "sauce", "ECHO_1A"], [160, "sauce", "ECHO_1B"], [290, "sauce", "ECHO_1C"]],
	[[50, "voice", "ECHO_2A"], [170, "voice", "ECHO_2B"], [300, "voice", "ECHO_2C"]],
]


var RIDERS: Array[Dictionary] = [
	{"id": &"kingfisher", "perk": "spot", "value": 3.0, "depth": 20, "cost": 60},
	{"id": &"orange_monkey", "perk": "carry", "value": 1.5, "depth": 70, "cost": 450},
	{"id": &"turtle", "perk": "shield", "value": 1.0, "depth": 120, "cost": 1500},
	{"id": &"duckling", "perk": "float", "value": 2.5, "depth": 250, "cost": 4500},
]

var _find_by_id: Dictionary = {}
var _layer_finds: Array = []


func _ready() -> void:
	_build_indexes()


func _build_indexes() -> void:
	_find_by_id.clear()
	_layer_finds.clear()
	for i in LAYERS.size():
		_layer_finds.append([null, null, null])
	for f: Dictionary in FINDS:
		_find_by_id[f["id"]] = f
		_layer_finds[f["layer"]][f["rarity"]] = f["id"]


func tile(t: int) -> Dictionary:
	return TILES[t]


func layer_for_depth(d: int) -> int:
	if d < 0:
		return -1
	for i in LAYERS.size():
		if d < int(LAYERS[i]["to"]):
			return i
	return LAYERS.size() - 1


func layer_find(layer_index: int, rarity: int) -> StringName:
	if _layer_finds.is_empty():
		_build_indexes()
	return _layer_finds[layer_index][rarity]


func find(id: StringName) -> Dictionary:
	if _find_by_id.is_empty():
		_build_indexes()
	return _find_by_id.get(id, {})


func has_find(id: StringName) -> bool:
	return find(id).size() > 0


func rider(id: StringName) -> Dictionary:
	for r: Dictionary in RIDERS:
		if r["id"] == id:
			return r
	return {}


func upgrade_max(kind: StringName) -> int:
	return (UPGRADES[kind]["values"] as Array).size() - 1


func upgrade_value(kind: StringName, level: int) -> Variant:
	var vals: Array = UPGRADES[kind]["values"]
	return vals[clampi(level, 0, vals.size() - 1)]


func upgrade_cost(kind: StringName, level: int) -> int:
	var costs: Array = UPGRADES[kind]["costs"]
	if level < 0 or level >= costs.size():
		return -1
	return int(costs[level])


## Sanity checks on the tables. Returns a list of problems (empty = fine).
func validate() -> Array[String]:
	var errs: Array[String] = []
	var prev_to := 0
	for i in LAYERS.size():
		var l: Dictionary = LAYERS[i]
		if int(l["from"]) != prev_to:
			errs.append("layer %d does not start where the previous ends" % i)
		if int(l["to"]) <= int(l["from"]):
			errs.append("layer %d is empty" % i)
		prev_to = int(l["to"])
		for r in 3:
			if layer_find(i, r) == null:
				errs.append("layer %d is missing rarity %d" % [i, r])
	if prev_to != DEPTH:
		errs.append("layers do not cover the full depth")
	if TILES.size() != TILE_COUNT:
		errs.append("tile table size mismatch")
	for k: StringName in UPGRADES:
		var u: Dictionary = UPGRADES[k]
		if (u["values"] as Array).size() != (u["costs"] as Array).size():
			errs.append("upgrade %s values/costs size mismatch" % k)
		var costs: Array = u["costs"]
		for j in range(1, costs.size()):
			if int(costs[j]) <= int(costs[j - 1]):
				errs.append("upgrade %s costs not increasing" % k)
	return errs

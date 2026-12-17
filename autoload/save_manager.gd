extends Node
## Save slots in user://saves/slot_N.json. Atomic writes, a .bak copy, versioned migration.

const DIR := "user://saves"
const SLOTS := 3

var save_dir := DIR   # tests point this somewhere else


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(save_dir)


func path_for(s: int) -> String:
	return "%s/slot_%d.json" % [save_dir, s]


func exists(s: int) -> bool:
	return FileAccess.file_exists(path_for(s))


func has_backup(s: int) -> bool:
	return FileAccess.file_exists(path_for(s) + ".bak")


## Summary for the slot screen. {"state": "empty"|"ok"|"corrupt", "data": {...}}
func peek(s: int) -> Dictionary:
	if not exists(s):
		return {"state": "empty"}
	var d := _read(path_for(s))
	if d.is_empty():
		return {"state": "corrupt"}
	return {"state": "ok", "data": migrate(d)}


func save_current() -> bool:
	DirAccess.make_dir_recursive_absolute(save_dir)
	var data := GameState.to_dict()
	var text := JSON.stringify(data, "\t")
	var p := path_for(GameState.slot)
	var tmp := p + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		push_warning("save failed: %s" % FileAccess.get_open_error())
		return false
	f.store_string(text)
	f.close()
	var dir := DirAccess.open(save_dir)
	if exists(GameState.slot):
		dir.copy(p, p + ".bak")
	dir.rename(tmp, p)
	return true


func load_slot(s: int) -> bool:
	var d := _read(path_for(s))
	if d.is_empty():
		return false
	d["slot"] = s
	GameState.from_dict(migrate(d))
	return true


func restore_backup(s: int) -> bool:
	var bak := path_for(s) + ".bak"
	var d := _read(bak)
	if d.is_empty():
		return false
	DirAccess.open(save_dir).copy(bak, path_for(s))
	return true


func delete_slot(s: int) -> void:
	var dir := DirAccess.open(save_dir)
	if dir == null:
		return
	for suffix in ["", ".bak", ".tmp"]:
		if FileAccess.file_exists(path_for(s) + suffix):
			dir.remove(path_for(s).get_file() + suffix)


## Brings an old save up to the current version one step at a time.
func migrate(d: Dictionary) -> Dictionary:
	var out := d.duplicate(true)
	var v := int(out.get("version", 1))
	if v < 2:
		# v1 had no plugs, water or friends-met list
		out["plugs"] = 2
		out["water"] = []
		out["riders_met"] = out.get("riders_owned", [])
		v = 2
	if v < 3:
		# v2 was the flat 2D plot: the dug cells and water do not map to the 3D plot.
		# Progress (yuzu, upgrades, finds, friends, depth record) is kept; the plot is fresh.
		out["dug"] = []
		out["water"] = []
		out["player"] = {}
		v = 3
	out["version"] = v
	return out


func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var f := FileAccess.open(p, FileAccess.READ)
	if f == null:
		return {}
	var json := JSON.new()
	if json.parse(f.get_as_text()) != OK:
		return {}
	var parsed: Variant = json.data
	if parsed is Dictionary and (parsed as Dictionary).has("seed"):
		return parsed
	return {}

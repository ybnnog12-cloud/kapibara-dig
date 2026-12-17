class_name BalanceSim
extends RefCounted
## Rough economy simulation: a sensible player diving, selling and upgrading until the spring.
## Not exact, but it tells us if the numbers give a 1-3 hour game without a grinding wall.


static func _expected_value(layer: int) -> float:
	var probs := [0.66, 0.27, 0.07]
	var v := 0.0
	for r in 3:
		v += probs[r] * float(Content.find(Content.layer_find(layer, r))["value"])
	return v


static func _main_tile_tier(layer: int) -> int:
	var best := 0
	var weight := -1
	var tiles: Dictionary = Content.LAYERS[layer]["tiles"]
	for t: int in tiles:
		if int(tiles[t]) > weight:
			weight = int(tiles[t])
			best = int(Content.TILES[t]["tier"])
	return best


static func _avg_hardness(layer: int) -> float:
	var tiles: Dictionary = Content.LAYERS[layer]["tiles"]
	var total := 0.0
	var wsum := 0.0
	for t: int in tiles:
		total += float(Content.TILES[t]["hard"]) * int(tiles[t])
		wsum += int(tiles[t])
	return total / wsum


## season: harder rock and richer finds; talents: {id: level} from Bruno's workshop.
static func run(verbose: bool = false, season: int = 0, talents: Dictionary = {}) -> Dictionary:
	var sd := Content.season_def(season)
	var hard_m := float(sd["hard"])
	var val_m := float(sd["value"])
	var cost_m := float(sd["cost"])
	var tb := func(id: StringName) -> float: return float(Content.TALENTS[id]["per"]) * int(talents.get(id, 0))
	var lv := {}
	for k: StringName in Content.UPGRADE_ORDER:
		lv[k] = 0
	var riders: Array[StringName] = []
	var yuzu: float = tb.call(&"t_start") * val_m
	var earned := 0.0
	var chests := 0
	var time := 0.0
	var frontier := 0.0
	var trips := 0
	var log: Array[String] = []
	while frontier < Content.CRUST_DEPTH and time < 6.0 * 3600.0 and trips < 400:
		# shop: claws first when they gate progress, then bag, rope, stamina, light, friends
		var bought := true
		while bought:
			bought = false
			for k: StringName in [&"dig", &"bag", &"rope", &"stamina", &"light", &"seat"]:
				var nxt := int(lv[k]) + 1
				if nxt > Content.upgrade_max(k):
					continue
				var cost := Content.upgrade_cost(k, nxt) * cost_m
				if yuzu >= cost:
					yuzu -= cost
					lv[k] = nxt
					bought = true
					log.append("%5.1f min  buy %s %d" % [time / 60.0, k, nxt])
					break
			for r: Dictionary in Content.RIDERS:
				if not riders.has(r["id"]) and frontier >= int(r["depth"]) and yuzu >= int(r["cost"]) and riders.size() < int(Content.upgrade_value(&"seat", lv[&"seat"])):
					yuzu -= int(r["cost"])
					riders.append(r["id"])
					bought = true
					log.append("%5.1f min  friend %s" % [time / 60.0, r["id"]])
		# how deep can we go with this tool?
		var reach := float(Content.CRUST_DEPTH)
		for li in Content.LAYERS.size():
			if _main_tile_tier(li) > int(lv[&"dig"]):
				reach = float(Content.LAYERS[li]["from"])
				break
		if int(lv[&"dig"]) < 5:
			reach = minf(reach, float(Content.CRUST_DEPTH))
		var depth := clampf(frontier, 1.0, maxf(reach - 1.0, 1.0))
		var layer := Content.layer_for_depth(int(depth))
		var power: float = float(Content.upgrade_value(&"dig", lv[&"dig"])) * (1.0 + tb.call(&"t_claws")) / hard_m
		var hits := ceilf(_avg_hardness(layer) / power)
		var cap: float = float(Content.upgrade_value(&"bag", lv[&"bag"])) + tb.call(&"t_pack")
		if riders.has(&"orange_monkey"):
			cap = round(cap * 1.5)
		var chance := Content.FIND_CHANCE * (1.8 if riders.has(&"kingfisher") else 1.0)
		var stam: float = float(Content.upgrade_value(&"stamina", lv[&"stamina"])) * (1.0 + tb.call(&"t_breath"))
		var cells_for_bag: float = cap / chance
		var cells_by_stam: float = stam / hits
		var cells := minf(cells_for_bag, cells_by_stam * 1.4)   # some resting underground
		var finds := minf(cells * chance, cap)
		var dig_time := cells * (hits * Content.DIG_INTERVAL + 0.35)
		# metres: dropping down the shaft is fast, climbing back is 2.6 m/s
		var down := depth / 12.0 + 3.0
		var up := 3.0 if int(Content.upgrade_value(&"rope", lv[&"rope"])) > 0 else depth / 2.6 + 3.0
		time += down + dig_time + up + 15.0
		var gain: float = finds * _expected_value(layer) * val_m * (1.0 + tb.call(&"t_trade"))
		yuzu += gain
		earned += gain
		# digging advances the frontier: players dig rooms and side tunnels, not just a shaft
		if frontier < reach - 1.0:
			frontier = minf(frontier + cells / 6.0, reach - 1.0)
		elif reach >= Content.CRUST_DEPTH:
			frontier = float(Content.CRUST_DEPTH)
		trips += 1
	if verbose:
		for l in log:
			print(l)
	return {"minutes": time / 60.0, "trips": trips, "finished": frontier >= Content.CRUST_DEPTH, "levels": lv, "earned": earned}


## The whole story: winter, spring and summer, spending amber on talents between seasons
## the way a sensible player would. Returns total minutes and per-season minutes.
static func run_story() -> Dictionary:
	var talents := {}
	var amber := 0
	var per: Array[float] = []
	var total := 0.0
	var ok := true
	for season in 3:
		# spend amber: cheapest useful talent first
		var bought := true
		while bought:
			bought = false
			var best := &""
			var best_cost := 99999
			for id: StringName in Content.TALENT_ORDER:
				var lv := int(talents.get(id, 0))
				if lv < Content.talent_max(id):
					var c := int(Content.TALENTS[id]["costs"][lv])
					if c < best_cost and c <= amber:
						best = id
						best_cost = c
			if best != &"":
				amber -= best_cost
				talents[best] = int(talents.get(best, 0)) + 1
				bought = true
		var r := run(false, season, talents)
		ok = ok and bool(r["finished"])
		per.append(float(r["minutes"]))
		total += float(r["minutes"])
		var vm := float(Content.season_def(season)["value"])
		amber += 6 + int(floor(sqrt(float(r["earned"]) / (150.0 * vm)))) + 10 + (9 if season > 0 else 0)
	return {"minutes": total, "per": per, "finished": ok, "talents": talents}

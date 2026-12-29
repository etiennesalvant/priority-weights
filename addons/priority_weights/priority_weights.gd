extends RefCounted
## Priority Weights — pure decisions over JSON-compatible values. No nodes or clock.
## Use preload("res://addons/priority_weights/priority_weights.gd").

const VERSION := "0.1.0"
const Schema = preload("schema.gd")
const GROUPS := Schema.GROUPS
const BANDS := ["routine", "prepare_immediate", "immediate", "prepare_critical", "critical"]
const EPS := 0.000001


## Returns an explanation, ranked feasible actions (including idle) and exclusions.
## An error is not a recommendation to act. Check ok before using choice.
static func decide(model: Dictionary, state: Dictionary, world: Dictionary = {}) -> Dictionary:
	var error := Schema.check(model, state, world)
	if not error.is_empty():
		return {"ok": false, "error": error}
	var needs: Dictionary = state.get("needs", {})
	var stock: Dictionary = state.get("stock", {})
	var current: Dictionary = state.get("current", {})
	var names: Array = model.needs.keys()
	names.sort()
	var options: Array[Dictionary] = []
	var locked: Array[Dictionary] = []
	var excluded := {}
	var pressure := {}
	for key in names:
		var level := _level(model.needs[key], needs.get(key, 0.0))
		if level > 0:
			pressure[key] = BANDS[level]
	var forecast := _project(names, needs, world.get("forecast", {}))
	var baseline := 0.0
	for action in model.actions:
		var reason := _barrier(action, world)
		if not reason.is_empty():
			excluded[action.id] = reason
			continue
		var effects := _effects(action, world)
		var missing := _shortage(action, stock)
		if not missing.is_empty():
			excluded[action.id] = missing
			if missing.begins_with("needs stock:"):
				locked.append({"action": action, "effects": effects})
			continue
		var change := _relief(model, names, needs, effects)
		if change.danger != "":
			excluded[action.id] = "worsens critical need: " + change.danger
			continue
		var row := _row(action, change, state, world)
		row.reserve = _reserves(model, action, stock, world)
		row.score += row.reserve
		options.append(row)
		# A preparation should improve the future, not take credit for something
		# already possible with supplies at hand.
		var later := _relief(model, names, forecast, effects)
		if later.danger == "":
			baseline = maxf(baseline, _utility(action, later, state, world))
	for row in options:
		if row._action.has("produces") and not locked.is_empty():
			_plan(row, locked, baseline, model, names, state, world)
		row.erase("_action")
		row.erase("_after")
		row.band = BANDS[row.tier]
	options.append({
		"id": "idle", "primary": "", "tier": 0, "band": "routine", "urgent_gain": 0.0,
		"score": float(model.get("idle", 0.06)), "benefits": {}, "cost": 0.0, "reserve": 0.0,
		"multiplier": 1.0, "future": 0.0, "follow_up": "", "hold": 0.0,
	})
	options.sort_custom(_before)
	var pick: Dictionary = options[0]
	var staying := false
	var reason: String = "settled" if pick.id == "idle" else pick.band
	for row in options:
		if row.id != current.get("id", ""):
			continue
		if row.id == pick.id:
			staying = true
		elif pick.tier == row.tier and pick.tier == 0:
			var held := float(current.elapsed) < float(row.hold)
			var close: bool = pick.id != "idle" and pick.score - row.score <= model.get("margin", 0.08)
			if held or close:
				pick = row
				reason = "commitment" if held else "small_difference"
				staying = true
		break
	var intent := "continue" if staying else ("start" if current.is_empty() else "switch")
	return {
		"ok": true, "choice": pick.id, "intent": "idle" if pick.id == "idle" else intent,
		"reason": reason, "band": pick.band, "follow_up": pick.follow_up,
		"pressure": pressure, "ranked": options, "excluded": excluded,
	}


## Pure transition. Pass the current world again, only after an action finishes.
## The host owns scheduling, shared reservations, interruption and exactly-once delivery.
static func complete(model: Dictionary, state: Dictionary, world: Dictionary, id: String) -> Dictionary:
	var error := Schema.check(model, state, world)
	if not error.is_empty():
		return {"ok": false, "error": error}
	if state.get("current", {}).get("id", id) != id:
		return {"ok": false, "error": "different action in progress"}
	var updated := state.duplicate(true)
	updated.erase("current")
	if id == "idle":
		return {"ok": true, "state": updated}
	for action in model.actions:
		if action.id != id:
			continue
		var reason := _barrier(action, world)
		if reason == "":
			reason = _shortage(action, state.get("stock", {}))
		if reason != "":
			return {"ok": false, "error": reason}
		var change := _relief(model, model.needs.keys(), state.get("needs", {}), _effects(action, world))
		if change.danger != "":
			return {"ok": false, "error": "worsens critical need: " + change.danger}
		updated.needs = change.after
		updated.stock = _inventory(action, state.get("stock", {}))
		if not updated.has("recent"):
			updated.recent = {}
		updated.recent[id] = 1.0
		return {"ok": true, "state": updated}
	return {"ok": false, "error": "unknown action: " + id}


## Tick deficits and recency in simulation seconds. Negative rates give passive relief.
static func advance(model: Dictionary, state: Dictionary, seconds: float, rates: Dictionary = {}) -> Dictionary:
	var error := Schema.check(model, state, {})
	if error == "":
		error = Schema.numbers(rates, "rates", -1.0, 1.0, model.needs)
	if error != "":
		return {"ok": false, "error": error}
	if not is_finite(seconds) or seconds < 0.0:
		return {"ok": false, "error": "invalid time step"}
	var updated := state.duplicate(true)
	if not updated.has("needs"):
		updated.needs = {}
	for key in rates:
		updated.needs[key] = clampf(updated.needs.get(key, 0.0) + rates[key] * seconds, 0.0, 1.0)
	for key in updated.get("recent", {}):
		updated.recent[key] = maxf(0.0, updated.recent[key] - seconds / model.get("memory_seconds", 60.0))
	if not updated.get("current", {}).is_empty():
		updated.current.elapsed = minf(Schema.MAX_TIME, updated.current.elapsed + seconds)
	return {"ok": true, "state": updated}


static func _level(rule: Dictionary, amount: float) -> int:
	var critical := 0.9 if rule.group in ["physiological", "safety"] else 2.0
	if amount >= rule.get("critical", critical):
		return 4
	return 2 if amount >= rule.get("immediate", 0.6) else 0


static func _barrier(action: Dictionary, world: Dictionary) -> String:
	if action.id in world.get("blocked", []):
		return "blocked by host"
	for flag in action.get("requires", []):
		if flag not in world.get("flags", []):
			return "requires: " + flag
	return ""


static func _shortage(action: Dictionary, stock: Dictionary) -> String:
	for item in action.get("consumes", {}):
		if stock.get(item, 0) < action.consumes[item]:
			return "needs stock: " + item
	for item in action.get("produces", {}):
		var remaining := int(stock.get(item, 0)) - int(action.get("consumes", {}).get(item, 0))
		if remaining > Schema.MAX_STOCK - int(action.produces[item]):
			return "stock limit: " + item
	return ""


static func _inventory(action: Dictionary, stock: Dictionary) -> Dictionary:
	var result := stock.duplicate()
	for item in action.get("consumes", {}):
		result[item] -= action.consumes[item]
	for item in action.get("produces", {}):
		result[item] = result.get(item, 0) + action.produces[item]
	return result


## An inventory target is a future concern, never a survival emergency in itself.
static func _reserves(model: Dictionary, action: Dictionary, stock: Dictionary, world: Dictionary) -> float:
	var value := 0.0
	var keys: Array = world.get("reserves", {}).keys()
	keys.sort()
	for item in keys:
		var target := float(world.reserves[item])
		var have := float(stock.get(item, 0))
		var future: float = have - action.get("consumes", {}).get(item, 0) + action.get("produces", {}).get(item, 0)
		var before := maxf(0.0, 1.0 - have / target)
		var after := maxf(0.0, 1.0 - future / target)
		value += before * before - after * after
	return value * model.get("reserve_weight", 0.4)


static func _effects(action: Dictionary, world: Dictionary) -> Dictionary:
	var effects: Dictionary = action.get("effects", {}).duplicate()
	var conditions: Array = action.get("when", {}).keys()
	conditions.sort()
	for flag in conditions:
		if flag in world.get("flags", []):
			for key in action.when[flag]:
				effects[key] = effects.get(key, 0.0) + action.when[flag][key]
	return effects


static func _project(names: Array, needs: Dictionary, forecast: Dictionary) -> Dictionary:
	var result := {}
	for key in names:
		result[key] = clampf(needs.get(key, 0.0) + forecast.get(key, 0.0), 0.0, 1.0)
	return result


static func _relief(model: Dictionary, names: Array, needs: Dictionary, effects: Dictionary) -> Dictionary:
	var after := {}
	var benefits := {}
	var total := 0.0
	var emergency := 0.0
	var immediate := 0.0
	var danger := ""
	for key in names:
		var rule: Dictionary = model.needs[key]
		var before := float(needs.get(key, 0.0))
		var value := clampf(before - effects.get(key, 0.0), 0.0, 1.0)
		after[key] = value
		if value == before:
			continue
		var weight := float(rule.get("weight", GROUPS[rule.group]))
		var delta := weight * (before * before - value * value)
		var level := _level(rule, maxf(before, value))
		if level == 4:
			if value > before:
				danger = key
			emergency += delta
		elif level == 2:
			immediate += delta
		benefits[key] = delta
		total += delta
	var tier := 4 if emergency > EPS else (2 if immediate > EPS else 0)
	return {"after": after, "benefits": benefits, "total": total, "tier": tier,
		"urgent_gain": emergency if tier == 4 else maxf(0.0, immediate), "danger": danger}


static func _multiplier(action: Dictionary, state: Dictionary, world: Dictionary) -> float:
	var taste := float(state.get("preferences", {}).get(action.id, 1.0))
	var time := float(action.get("periods", {}).get(world.get("period", ""), 1.0))
	return taste * time


static func _cost(action: Dictionary, state: Dictionary, world: Dictionary) -> float:
	var base: float = float(action.get("cost", 0.0)) + world.get("costs", {}).get(action.id, 0.0)
	return base + 0.18 * state.get("recent", {}).get(action.id, 0.0)


static func _utility(action: Dictionary, change: Dictionary, state: Dictionary, world: Dictionary) -> float:
	return change.total * _multiplier(action, state, world) - _cost(action, state, world)


static func _row(action: Dictionary, change: Dictionary, state: Dictionary, world: Dictionary) -> Dictionary:
	return {
		"id": action.id, "primary": action.get("primary", ""),
		"tier": change.tier, "urgent_gain": change.urgent_gain,
		"score": _utility(action, change, state, world), "benefits": change.benefits,
		"cost": _cost(action, state, world), "multiplier": _multiplier(action, state, world),
		"future": 0.0, "follow_up": "", "hold": action.get("hold", 0.0),
		"_action": action, "_after": change.after,
	}


## One bounded look-ahead. Supply production only earns credit if it makes a
## previously unavailable action feasible. Forecast pressure never upgrades urgency.
static func _plan(row: Dictionary, locked: Array[Dictionary], baseline: float, model: Dictionary,
		names: Array, state: Dictionary, world: Dictionary) -> void:
	var stock := _inventory(row._action, state.get("stock", {}))
	var forecast := _project(names, row._after, world.get("forecast", {}))
	var best_tier := 0
	var best_gain := 0.0
	var bonus := 0.0
	var follow_up := ""
	for option in locked:
		var next: Dictionary = option.action
		if _shortage(next, stock) != "":
			continue
		var now := _relief(model, names, row._after, option.effects)
		var later := _relief(model, names, forecast, option.effects)
		if now.danger != "":
			continue
		# Evaluate whether both actions together relieve an *existing* pressure.
		# An action may not manufacture urgency by making the actor thirsty.
		var net := {}
		for key in names:
			net[key] = state.get("needs", {}).get(key, 0.0) - now.after[key]
		var combined := _relief(model, names, state.get("needs", {}), net)
		var tier := maxi(0, int(combined.tier) - 1) if combined.tier > row.tier else 0
		var gain := float(combined.urgent_gain) if tier > 0 else 0.0
		var value := 0.0
		if later.danger == "":
			value = maxf(0.0, _utility(next, later, state, world) - baseline)
			value *= model.get("discount", 0.55) * row.multiplier
		if tier == 0 and value <= EPS:
			continue
		if tier < best_tier or (tier == best_tier and gain < best_gain):
			continue
		if tier == best_tier and gain == best_gain:
			if value < bonus or (value == bonus and next.id > follow_up):
				continue
		best_tier = tier
		best_gain = gain
		bonus = value
		follow_up = next.id
	if best_tier > row.tier:
		row.tier = best_tier
		row.urgent_gain = best_gain
	row.future = bonus
	row.follow_up = follow_up
	row.score += bonus


static func _before(a: Dictionary, b: Dictionary) -> bool:
	# Exact ordering (no pairwise epsilon comparisons that can break transitivity).
	for key in ["tier", "urgent_gain", "score"]:
		if a[key] != b[key]:
			return a[key] > b[key]
	if a.id == "idle" or b.id == "idle":
		return a.id == "idle" and b.id != "idle"
	return a.id < b.id

extends RefCounted
## Validate content before scoring. String identifiers make JSON round trips lossless.

const MAX_STOCK := 9007199254740991
const MAX_TIME := 1e12
const GROUPS := {
	"physiological": 1.5, "safety": 1.4, "belonging": 1.1,
	"esteem": 1.0, "growth": 0.9,
}


static func _name(value: Variant) -> bool:
	return (value is String or value is StringName) and not String(value).strip_edges().is_empty()


static func _number(value: Variant, low: float, high: float) -> bool:
	return (value is int or value is float) and is_finite(value) and value >= low and value <= high


static func numbers(data: Variant, path: String, low: float, high: float,
		allowed: Variant = null, whole := false) -> String:
	if not data is Dictionary:
		return path + " must be a dictionary"
	for key in data:
		if not _name(key) or (allowed != null and not allowed.has(key)):
			return path + ": unknown or empty key " + str(key)
		if not _number(data[key], low, high) or (whole and data[key] != floorf(data[key])):
			return path + ": invalid value for " + str(key)
	return ""


static func _keys(data: Dictionary, allowed: Array, path: String) -> String:
	for key in data:
		if not _name(key) or str(key) not in allowed:
			return path + ": unsupported field " + str(key)
	return ""


static func _names(data: Variant, path: String, allowed: Variant = null) -> String:
	if not data is Array:
		return path + " must be an array"
	for key in data:
		if not _name(key) or (allowed != null and not allowed.has(key)):
			return path + ": unknown or empty name " + str(key)
	return ""


static func _rule(rule: Variant, key: String) -> String:
	if not rule is Dictionary or not _name(rule.get("group")) or not GROUPS.has(rule.group):
		return "unknown group for " + key
	var error := _keys(rule, ["group", "weight", "immediate", "critical"], key)
	if error != "":
		return error
	var immediate: Variant = rule.get("immediate", 0.6)
	var critical: Variant = rule.get("critical", 0.9 if rule.group in ["physiological", "safety"] else 2.0)
	if not _number(rule.get("weight", 1), 0.001, 100.0):
		return key + ": invalid weight"
	if not _number(immediate, 0.001, 1.0) or not _number(critical, 0.001, 2.0):
		return key + ": invalid threshold"
	if immediate > critical or (critical > 1.0 and critical != 2.0):
		return key + ": critical must be in [immediate, 1] or 2 (disabled)"
	return ""


static func _action(action: Dictionary, needs: Dictionary) -> String:
	var id: String = action.id
	var error := _keys(action, ["id", "primary", "effects", "when", "consumes", "produces",
		"requires", "periods", "hold", "cost"], id)
	if error != "":
		return error
	if not _number(action.get("hold", 0), 0.0, 86400.0) or not _number(action.get("cost", 0), 0, 100):
		return id + ": invalid hold or cost"
	for issue in [
		numbers(action.get("effects", {}), id + ".effects", -1, 1, needs),
		numbers(action.get("produces", {}), id + ".produces", 1, 1000000, null, true),
		numbers(action.get("consumes", {}), id + ".consumes", 1, 1000000, null, true),
		numbers(action.get("periods", {}), id + ".periods", 0.01, 10),
		_names(action.get("requires", []), id + ".requires"),
	]:
		if issue != "":
			return issue
	if action.has("primary"):
		if not _name(action.primary) or action.get("effects", {}).get(action.primary, 0) <= 0:
			return id + ": primary must name a positive base effect"
	if not action.get("when", {}) is Dictionary:
		return id + ".when must be a dictionary"
	for flag in action.get("when", {}):
		if not _name(flag):
			return id + ": invalid condition"
		error = numbers(action.when[flag], id + ".when." + flag, -1, 1, needs)
		if error != "":
			return error
	if action.get("effects", {}).is_empty() and action.get("when", {}).is_empty() and action.get("produces", {}).is_empty():
		return id + ": no benefits or production defined"
	return ""


static func check(model: Dictionary, state: Dictionary, world: Dictionary) -> String:
	for issue in [
		_keys(model, ["needs", "actions", "idle", "margin", "discount", "memory_seconds", "reserve_weight"], "model"),
		_keys(state, ["needs", "stock", "preferences", "current", "recent"], "state"),
		_keys(world, ["flags", "blocked", "period", "forecast", "costs", "reserves"], "world"),
	]:
		if issue != "":
			return issue
	if not model.get("needs") is Dictionary or model.needs.is_empty() or not model.get("actions") is Array:
		return "expected nonempty model.needs and an actions array"
	if not _number(model.get("idle", 0.06), 0, 100) or not _number(model.get("margin", 0.08), 0, 100):
		return "invalid idle or margin"
	if not _number(model.get("discount", 0.55), 0, 1) or not _number(model.get("memory_seconds", 60), 0.001, 1000000):
		return "invalid discount or memory_seconds"
	if not _number(model.get("reserve_weight", 0.4), 0, 100):
		return "invalid reserve_weight"
	for key in model.needs:
		if not _name(key):
			return "invalid need name"
		var error := _rule(model.needs[key], key)
		if error != "":
			return error
	var ids := {}
	for action in model.actions:
		if not action is Dictionary or not _name(action.get("id")):
			return "expected action with a string id"
		if action.id == "idle" or ids.has(action.id):
			return "reserved or duplicate action id: " + str(action.id)
		ids[action.id] = true
		var error := _action(action, model.needs)
		if error != "":
			return error
	for issue in [
		numbers(state.get("needs", {}), "needs", 0, 1, model.needs),
		numbers(state.get("stock", {}), "stock", 0, MAX_STOCK, null, true),
		numbers(world.get("reserves", {}), "reserves", 1, 1000000, null, true),
		numbers(state.get("preferences", {}), "preferences", 0.01, 10, ids),
		numbers(state.get("recent", {}), "recent", 0, 1, ids),
		numbers(world.get("forecast", {}), "forecast", -1, 1, model.needs),
		numbers(world.get("costs", {}), "costs", 0, 100, ids),
		_names(world.get("flags", []), "flags"), _names(world.get("blocked", []), "blocked", ids),
	]:
		if issue != "":
			return issue
	if world.has("period") and not _name(world.period):
		return "invalid period"
	var current: Variant = state.get("current", {})
	if not current is Dictionary:
		return "current must be a dictionary"
	if not current.is_empty():
		if not _name(current.get("id")) or not ids.has(current.id) or not _number(current.get("elapsed"), 0, MAX_TIME):
			return "invalid current id or elapsed"
		return _keys(current, ["id", "elapsed"], "current")
	return ""

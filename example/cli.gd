extends SceneTree
## Print a small, deterministic decision trace or score a caller's JSON snapshot.

const Weights = preload("res://addons/priority_weights/priority_weights.gd")
const Cases = preload("res://example/scenarios.gd")


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		var file := FileAccess.open(args[0], FileAccess.READ)
		if not file:
			printerr("Cannot read the requested JSON file.")
			quit(2)
			return
		var payload: Variant = JSON.parse_string(file.get_as_text())
		if not payload is Dictionary or not payload.get("model") is Dictionary or not payload.get("state") is Dictionary or not payload.get("world", {}) is Dictionary:
			printerr("Expected a JSON object with model, state and optional world dictionaries.")
			quit(2)
			return
		var result := Weights.decide(payload.model, payload.state, payload.get("world", {}))
		print(JSON.stringify(result))
		quit(0 if result.ok else 1)
		return
	var rules := Cases.model()
	for entry in Cases.snapshots():
		var result := Weights.decide(rules, entry.state, entry.world)
		if not result.ok:
			printerr(result.error)
			quit(1)
			return
		var action: String = result.choice
		if result.follow_up != "":
			action += " -> " + result.follow_up
		print("%-24s %-22s %s" % [entry.title, action, result.reason])
	quit(0)

extends SceneTree
## Run from the repo root: godot --headless --path . --script tests/test.gd

const PW = preload("res://addons/priority_weights/priority_weights.gd")
const Cases = preload("res://example/scenarios.gd")
var model := Cases.model()
var checks := 0
var failures := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		if failures < 12:
			printerr("FAIL ", message)


func pick_row(result: Dictionary, id: String) -> Dictionary:
	for row in result.ranked:
		if row.id == id:
			return row
	return {}


func _initialize() -> void:
	_presets()
	_bands()
	_reserves()
	_tradeoffs()
	_transitions()
	_bad_inputs()
	_reuse()
	_randomized()
	print("Priority Weights %s / %d checks / %d failures" % [PW.VERSION, checks, failures])
	quit(1 if failures else 0)


func _presets() -> void:
	for entry in Cases.snapshots():
		var before := JSON.stringify([entry, model])
		var result := PW.decide(model, entry.state, entry.world)
		check(result.ok and result.choice == entry.expected, entry.title)
		check(before == JSON.stringify([entry, model]), "decide is read-only")
		var roundtrip: Array = JSON.parse_string(before)
		var replay := PW.decide(roundtrip[1], roundtrip[0].state, roundtrip[0].world)
		check(replay.choice == result.choice, "stable after JSON save")
		check(result.ranked.size() + result.excluded.size() == model.actions.size() + 1, "every action accounted for")
		check(pick_row(result, result.choice).band == result.band, "selected tier explained")
		print("  ", entry.title, " = ", result.choice, " / ", result.reason)


func _bands() -> void:
	var urgent := {"needs": {"security": 0.82, "curiosity": 1.0, "sleep": 0.88},
		"preferences": {"read": 10}, "current": {"id": "read", "elapsed": 1}}
	var pick := PW.decide(model, urgent, {"period": "night", "costs": {"latch": 99}})
	check(pick.choice == "latch" and pick.intent == "switch", "danger beats commitment and cost")
	check(pick.pressure.security == "critical" and pick.pressure.curiosity == "immediate", "custom thresholds")
	check(PW.decide(model, {}, {}).choice == "idle", "no deficit, no work")
	var relaxed := {"current": {"id": "read", "elapsed": 55}}
	check(PW.decide(model, relaxed).choice == "idle", "margin must not trap a satisfied actor in a chair")
	var stock_only := {"stock": {"water": 1}, "current": {"id": "water", "elapsed": 0}}
	check(PW.decide(model, stock_only).choice == "idle", "do not repeat a spent need")
	var thirst := {"needs": {"hydration": 0.96, "curiosity": 0.84}}
	var dry := PW.decide(model, thirst, {"flags": ["well"]})
	check(dry.choice == "fetch_water" and dry.follow_up == "water", "critical plan beats ordinary immediate need")
	check(dry.band == "prepare_critical", "stock prerequisite gets its own band")
	var supplied := PW.complete(model, thirst, {"flags": ["well"]}, "fetch_water")
	check(PW.decide(model, supplied.state, {}).choice == "water", "re-evaluate before consuming")
	var stranded := PW.decide(model, thirst)
	check(stranded.pressure.hydration == "critical" and not stranded.excluded.water.is_empty(), "explain unreachable need")
	check(stranded.choice == "read", "unreachable options cannot deadlock all others")
	var dinner := Cases.snapshots()[2]
	check(PW.decide(model, dinner.state, {"flags": ["heat"]}).choice == "idle", "do not stockpile without forecast")
	var planned := PW.decide(model, dinner.state, dinner.world)
	check(planned.follow_up == "eat" and pick_row(planned, "cook").future > 0.1, "forecast unlocks a meal")
	dinner.state.needs.hydration = 0.60
	check(PW.decide(model, dinner.state, dinner.world).choice == "water", "immediate relief before a future meal")
	dinner.state.needs.hydration = 0.0
	dinner.state.stock.meal = 1
	check(pick_row(PW.decide(model, dinner.state, dinner.world), "cook").future == 0, "no reward for already accessible actions")
	dinner.state.needs.nutrition = 0.72
	dinner.state.stock.meal = 0
	check(PW.decide(model, dinner.state, dinner.world).band == "prepare_immediate", "immediate meal preparation")
	var at_risk := PW.decide(model, {"needs": {"sleep": 0.75}}, {"flags": ["safe_trail"]})
	check(at_risk.excluded.explore.begins_with("worsens critical"), "never start an unsafe job")
	var current := {"needs": {"curiosity": 0.31, "connection": 0.32}, "current": {"id": "read", "elapsed": 80}}
	var context := {"flags": ["signal"]}
	var held := PW.decide(model, current, context)
	check(held.reason == "small_difference" and held.intent == "continue", "switch margin after commitment expires")
	current.needs.connection = 0.59
	check(PW.decide(model, current, context).choice == "radio", "meaningful improvement allows switch")
	current.current.elapsed = 1
	check(PW.decide(model, current, context).choice == "read", "stay through a routine distraction")
	context.blocked = ["read"]
	check(PW.decide(model, current, context).choice == "radio", "host block breaks hold")


func _reserves() -> void:
	var world := {"flags": ["heat"], "reserves": {"meal": 3, "water": 1}}
	var state := {"stock": {"meal": 1, "ingredients": 1, "water": 1}}
	var result := PW.decide(model, state, world)
	check(result.choice == "cook" and result.band == "routine", "forecast supply for more than one mouth")
	check(pick_row(result, "water").reserve < 0, "last unit matters")
	var full := PW.complete(model, state, world, "cook")
	check(full.state.stock.meal == 3 and PW.decide(model, full.state, world).choice == "idle", "stop at the reserve target")
	state.needs = {"hydration": 0.93}
	check(PW.decide(model, state, world).choice == "water", "drink the last unit in an emergency")
	var excess := {"stock": {"water": 9007199254740991}}
	check(not PW.complete(model, excess, {"flags": ["well"]}, "fetch_water").ok, "avoid overflow on JSON saves")
	check(not PW.decide(model, {}, {"reserves": {"meal": 0}}).ok, "reject a zero denominator")
	var large := PW.advance(model, {"current": {"id": "read", "elapsed": 2}}, 1e14)
	check(large.ok and PW.decide(model, large.state).ok, "very large tick returns a valid state")
	var prep := {"needs": {"water": {"group": "physiological"}}, "actions": [
		{"id": "dig", "effects": {"water": -0.4}, "produces": {"well": 1}},
		{"id": "drink", "effects": {"water": 0.7}, "consumes": {"well": 1}}]}
	var low := PW.decide(prep, {"needs": {"water": 0.25}})
	check(low.choice == "idle" and pick_row(low, "dig").tier == 0, "no manufactured urgency")
	check(PW.decide(model, {"needs": {"warmth": 0.7, "hydration": 0.6}, "stock": {"water": 1, "leaves": 1}}, world).choice == "tea", "one action can address two urgent deficits")


func _tradeoffs() -> void:
	var cold := Cases.snapshots()[0]
	var d := PW.decide(model, cold.state, cold.world)
	var tea := pick_row(d, "tea")
	check(tea.benefits.has_all(["hydration", "warmth", "comfort"]), "one item, three benefits")
	check(not model.needs.has("tea"), "objects are not needs")
	check(is_equal_approx(tea.benefits.hydration, 1.5 * pow(0.53, 2)), "no overhealing credit")
	var weak := {"needs": {"warmth": 0.1}}
	var strong := {"needs": {"warmth": 0.5}}
	check(pick_row(PW.decide(model, weak), "blanket").score < pick_row(PW.decide(model, strong), "blanket").score, "diminishing returns")
	check(not pick_row(PW.decide(model, {}, {}), "blanket").benefits.has("warmth"), "no reward for surplus")
	var dry_world := {"flags": ["well"]}
	check(PW.decide(model, cold.state, dry_world).excluded.tea == "requires: heat", "hard requirement")
	var prefs := {"needs": {"curiosity": 0.45, "connection": 0.4}, "preferences": {"read": 4}}
	check(PW.decide(model, prefs, {"flags": ["signal"]}).choice == "read", "personal taste matters")
	prefs.preferences = {"radio": 4}
	check(PW.decide(model, prefs, {"flags": ["signal"]}).choice == "radio", "same setting, different individual")
	cold.state.needs.recovery = 0.2
	check(not pick_row(PW.decide(model, cold.state, cold.world), "tea").benefits.has("recovery"), "no unconditional recovery")
	cold.world.flags.append("restorative")
	check(pick_row(PW.decide(model, cold.state, cold.world), "tea").benefits.recovery > 0, "conditional recovery")
	var spent := {"needs": {"sleep": 0.3, "curiosity": 0.25}}
	var travel := pick_row(PW.decide(model, spent, {"flags": ["safe_trail"]}), "explore")
	check(travel.benefits.sleep < 0, "side effects can hurt")


func _transitions() -> void:
	var cold := Cases.snapshots()[0]
	var old := JSON.stringify(cold.state)
	var next := PW.complete(model, cold.state, cold.world, "tea")
	check(next.ok and next.state.stock.leaves == 0 and next.state.stock.water == 1, "exact material cost")
	check(is_equal_approx(next.state.needs.warmth, 0.15) and next.state.needs.hydration == 0, "actual relief matches modeled effects")
	check(not PW.complete(model, next.state, cold.world, "tea").ok, "cannot spend missing leaf twice")
	check(not PW.complete(model, cold.state, {"blocked": ["tea"]}, "tea").ok, "recheck world on commit")
	check(JSON.stringify(cold.state) == old, "success and failure preserve input")
	var tick := PW.advance(model, next.state, 45, {"warmth": -0.02, "hydration": 0.01})
	check(tick.ok and tick.state.needs.warmth == 0 and is_equal_approx(tick.state.needs.hydration, 0.45), "passive warmth and thirst")
	check(tick.state.recent.tea == 0.5 and next.state.recent.tea == 1.0, "independent recency timer")
	var busy := {"current": {"id": "read", "elapsed": 3}}
	check(not PW.complete(model, busy, {}, "sleep").ok, "reject stale finish")
	check(PW.advance(model, busy, 4).state.current.elapsed == 7, "advance a commitment")
	check(not PW.complete(model, busy, {}, "read").state.has("current"), "clear after finish")
	check(not PW.advance(model, {}, -1).ok and not PW.advance(model, {}, NAN).ok, "bad time step")
	check(PW.complete(model, {}, {}, "idle").state.is_empty(), "stillness consumes nothing")
	check(not PW.complete(model, {}, {}, "teleport").ok, "unknown finish fails")


func _bad_inputs() -> void:
	for state in [{"needs": {"water": 1}}, {"needs": {"warmth": NAN}}, {"stock": {"cup": -1}},
			{"stock": {"water": 0.5}}, {"recent": {"ghost": 1}}, {"needs": {"sleep": true}},
			{"current": {"id": "sleep"}}, {"current": "read"}, {"needs": []}, {"typo": 1}]:
		var d := PW.decide(model, state)
		check(not d.ok and not d.has("choice") and not d.error.is_empty(), "invalid state refused")
	for world in [{"flags": "rain"}, {"costs": {"water": INF}}, {"forecast": {"hydration": 3}}, {"blocked": ["absent"]}]:
		check(not PW.decide(model, {}, world).ok, "invalid world refused")
	for action in [null, {}, {"id": "a"}, {"id": "idle", "effects": {"security": 1}},
			{"id": "x", "effects": {"nope": 0.2}}, {"id": "test", "produces": {"cup": 0}},
			{"id": "x", "when": {"rain": [1]}}, {"id": "z", "requires": 2}, model.actions[0]]:
		var copy := model.duplicate(true)
		copy.actions.append(action)
		check(not PW.decide(copy, {}).ok, "invalid action refused")
	var bad := model.duplicate(true)
	bad.needs.sleep.critical = 0.4
	check(not PW.decide(bad, {}).ok, "inverted thresholds rejected")
	check(not PW.decide({"needs": {"x": {"group": "oops"}}, "actions": []}, {}).ok, "unknown group rejected")
	check(not PW.advance(model, {}, 1, {"tea": 0.3}).ok, "rates must refer to known needs")


func _reuse() -> void:
	# The runtime should not know about a particular game or verb.
	var m := {"needs": {"focus": {"group": "esteem"}}, "actions": [
		{"id": "zoom", "effects": {"focus": 0.5}}, {"id": "align", "effects": {"focus": 0.5}}]}
	var state := {"needs": {"focus": 0.5}}
	check(PW.decide(m, state).choice == "align", "deterministic tie break")
	m.actions.reverse()
	check(PW.decide(m, state).choice == "align", "order independent")
	m.idle = 0.25
	check(PW.decide(m, state).choice == "idle", "tie with idle favors rest")
	m.actions = []
	check(PW.decide(m, state).choice == "idle", "empty action list")


func _randomized() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 8059
	var reversed := model.duplicate(true)
	reversed.actions.reverse()
	for i in 400:
		var entry: Dictionary = Cases.snapshots()[i % 10]
		for key in model.needs:
			entry.state.needs[key] = rng.randf()
		entry.state.stock.water = rng.randi_range(0, 3)
		entry.world.blocked = [model.actions[rng.randi_range(0, model.actions.size() - 1)].id]
		var decision := PW.decide(model, entry.state, entry.world)
		var other := PW.decide(reversed, entry.state, entry.world)
		check(decision.ok and decision.choice == other.choice and decision.follow_up == other.follow_up, "permutation %d" % i)
		check(decision.choice not in entry.world.blocked, "blocked action %d" % i)
		var state: Dictionary = entry.state.duplicate(true)
		state.erase("current") # the scheduler accepted any interruption
		var applied := PW.complete(model, state, entry.world, decision.choice)
		check(applied.ok and PW.decide(model, applied.state, entry.world).ok, "closed transition %d" % i)
		for row in decision.ranked:
			check(is_finite(row.score) and not row.has("_action"), "finite, clean output")

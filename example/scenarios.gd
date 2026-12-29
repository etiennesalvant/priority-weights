extends RefCounted
## Synthetic data. Load JSON as text; include it in the export's non-resource filter.


static func model() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string("res://example/household.json"))


static func _case(title: String, needs: Dictionary, period: String, expected: String,
		caption: String) -> Dictionary:
	return {
		"title": title, "expected": expected, "caption": caption,
		"state": {"needs": needs, "stock": {"water": 2, "leaves": 1, "ingredients": 1}},
		"world": {"period": period, "flags": ["heat", "fragrant", "well", "signal", "safe_trail"]},
	}


static func snapshots() -> Array[Dictionary]:
	var cold := _case("Cold evening", {"hydration": 0.53, "warmth": 0.55, "comfort": 0.25}, "night", "tea",
		"A cup can help with thirst, warmth and comfort at once.")
	var summer := _case("Warm afternoon", {"hydration": 0.53}, "day", "water",
		"Warmth is already satisfied. Why spend leaves and effort?")
	var hungry := _case("Dinner soon", {"nutrition": 0.16, "curiosity": 0.23}, "night", "cook",
		"There is no meal yet. Make one before hunger sets in.")
	hungry.world.forecast = {"nutrition": 0.66}
	var quiet := _case("After dark", {"confidence": 0.46, "curiosity": 0.41}, "night", "read",
		"The same person favors a book when night falls.")
	var morning := _case("Daylight", {"confidence": 0.46, "curiosity": 0.41}, "day", "tidy",
		"Same needs as After dark, but a better time to do chores.")
	morning.world.flags.erase("safe_trail")
	quiet.world.flags.erase("safe_trail")
	var leisure := _case("Stay with the story", {"curiosity": 0.12, "connection": 0.49}, "night", "read",
		"A better routine score alone need not interrupt a chapter.")
	leisure.state.current = {"id": "read", "elapsed": 12}
	var alarm := _case("The door swings open", {"security": 0.93, "connection": 0.49}, "night", "latch",
		"A critical threat interrupts a quiet activity immediately.")
	alarm.state.current = {"id": "read", "elapsed": 12}
	var settled := _case("Nothing pressing", {"curiosity": 0.05, "warmth": 0.09}, "night", "idle",
		"No errand is worth getting up for. Idle is a valid decision.")
	var dry := _case("Empty jug", {"hydration": 0.95, "curiosity": 0.52}, "night", "fetch_water",
		"A critical need can justify preparation even at night.")
	dry.state.stock.water = 0
	var supplies := _case("Three for dinner", {}, "day", "cook",
		"One meal is ready but three are needed. Two more are enough.")
	supplies.state.stock.meal = 1
	supplies.world.reserves = {"meal": 3}
	return [cold, summer, hungry, quiet, morning, leisure, alarm, settled, dry, supplies]

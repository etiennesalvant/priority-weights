extends Control
## Live inspector. Only this example knows about a household or the wall clock.

const PW = preload("res://addons/priority_weights/priority_weights.gd")
const Examples = preload("res://example/scenarios.gd")
const INK := Color("eef4f2")
const MUTED := Color("a5bac5")
const MINT := Color("74e3c1")
const APRICOT := Color("ffc08a")
const DARK := Color("0b1823")
const PANEL := Color("122633")
const EDGE := Color("294653")
const GROUP_COLORS := {
	"physiological": Color("68cbe5"), "safety": APRICOT, "belonging": Color("ed9eaa"),
	"esteem": Color("c2aff0"), "growth": MINT,
}
const NAMES := {
	"tea": "Brew tea", "water": "Drink water", "idle": "Stay put", "eat": "Eat a meal",
	"cook": "Cook ahead", "latch": "Secure the door", "blanket": "Use a blanket",
	"explore": "Go exploring", "radio": "Listen to the radio", "read": "Read a book",
	"sleep": "Get some sleep", "tidy": "Tidy up", "fetch_water": "Fetch water",
}
const WHY := {
	"critical": "Critical need", "immediate": "Immediate need", "routine": "Routine",
	"small_difference": "Switch not worth it", "commitment": "Staying committed",
	"prepare_immediate": "Prepare now", "prepare_critical": "Urgent prerequisite",
	"settled": "No task needed",
}

var model := Examples.model()
var cases := Examples.snapshots()
var state: Dictionary
var world: Dictionary
var decision: Dictionary
var scenario := 0
var picker: OptionButton
var controls := {}
var phase_button: Button
var fixtures := {}
var finish: Button
var forecast: HSlider
var footer := ""


func _ready() -> void:
	var ui := Theme.new()
	ui.default_font_size = 16
	theme = ui
	picker = OptionButton.new()
	add_child(picker)
	picker.position = Vector2(754, 28)
	picker.size = Vector2(312, 46)
	_skin(picker, EDGE)
	for i in cases.size():
		picker.add_item("%02d   %s" % [i + 1, cases[i].title])
	picker.item_selected.connect(load_case)
	_button("Reset", Rect2(1078, 28, 84, 46), func(): load_case(scenario))
	var index := 0
	for key in model.needs:
		var slider := _slider(Vector2(203, 197 + index * 39), 251, needs_changed.bind(key))
		controls[key] = slider
		index += 1
	forecast = _slider(Vector2(203, 609), 251, _forecast_changed)
	phase_button = _button("", Rect2(60, 670, 122, 44), toggle_period)
	for i in 3:
		var flag: String = ["heat", "signal", "well"][i]
		fixtures[flag] = _button("", Rect2(192 + i * 111, 670, 102, 44), toggle_flag.bind(flag))
	_button("+15 seconds", Rect2(613, 667, 156, 46), wait_a_bit)
	finish = _button("Apply choice", Rect2(781, 667, 354, 46), apply_choice)
	_skin(finish, MINT, DARK)
	load_case(0)


func _panel(fill: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(radius)
	style.content_margin_left = 13
	style.content_margin_right = 13
	return style


func _skin(b: Button, color: Color, text_color := INK) -> void:
	b.add_theme_stylebox_override("normal", _panel(color, 9))
	b.add_theme_stylebox_override("hover", _panel(color.lightened(0.12), 9))
	b.add_theme_stylebox_override("pressed", _panel(color.darkened(0.12), 9))
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(key, text_color)


func _button(text: String, rect: Rect2, callback: Callable) -> Button:
	var b := Button.new()
	b.text = text
	_skin(b, EDGE)
	add_child(b)
	b.position = rect.position
	b.size = rect.size
	b.pressed.connect(callback)
	return b


func _slider(pos: Vector2, width: float, callback: Callable) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = 0
	slider.max_value = 100
	slider.step = 1
	add_child(slider)
	slider.position = pos
	slider.size = Vector2(width, 30)
	slider.value_changed.connect(callback)
	return slider


func load_case(index: int) -> void:
	scenario = index
	picker.select(index)
	state = cases[index].state.duplicate(true)
	world = cases[index].world.duplicate(true)
	footer = cases[index].caption
	refresh()


func toggle_flag(flag: String) -> void:
	if flag in world.flags:
		world.flags.erase(flag)
	else:
		world.flags.append(flag)
	refresh()


func toggle_period() -> void:
	world.period = "night" if world.period == "day" else "day"
	refresh()


func needs_changed(value: float, key: String) -> void:
	state.needs[key] = value / 100.0
	refresh()


func _forecast_changed(value: float) -> void:
	world.forecast = {"nutrition": value / 100.0}
	refresh()


func wait_a_bit() -> void:
	# This is an example of passive effects. A blanket keeps providing warmth
	# during another activity; a host may supply any such rates.
	var rates := {"hydration": 0.002, "sleep": 0.001, "nutrition": 0.002}
	if "wrapped" in world.flags:
		rates.warmth = -0.01
	state = PW.advance(model, state, 15.0, rates).state
	footer = "15 seconds passed. Needs and cooldowns changed; no inventory was spent."
	refresh()


func apply_choice() -> void:
	var id: String = decision.choice
	if id == "idle":
		wait_a_bit()
		return
	# Accept the switch and finish instantly in this sandbox. A real game should
	# set current on start, wait for the interaction and recheck completion.
	var trial := state.duplicate(true)
	trial.current = {"id": id, "elapsed": 0.0}
	var result := PW.complete(model, trial, world, id)
	if result.ok:
		state = result.state
		if id == "blanket" and "wrapped" not in world.flags:
			world.flags.append("wrapped")
		footer = "Applied: %s. The ranking now reflects the new state." % NAMES[id]
	else:
		footer = result.error
	refresh()


func refresh() -> void:
	decision = PW.decide(model, state, world)
	for key in controls:
		controls[key].set_value_no_signal(100.0 * state.needs.get(key, 0.0))
	forecast.set_value_no_signal(100.0 * world.get("forecast", {}).get("nutrition", 0.0))
	phase_button.text = "Time: " + world.period.capitalize()
	for flag in fixtures:
		var active: bool = flag in world.flags
		var button: Button = fixtures[flag]
		button.text = flag.capitalize() + (" +" if active else " −")
		_skin(button, Color("245344") if active else EDGE, MINT if active else MUTED)
	if decision.ok:
		finish.text = "Wait 15 seconds" if decision.choice == "idle" else "Apply: " + NAMES[decision.choice]
	finish.disabled = not decision.ok
	queue_redraw()


func _text(x: float, y: float, value: String, size_px := 16, color := INK, width := -1.0) -> void:
	draw_string(ThemeDB.fallback_font, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, width, size_px, color)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), DARK)
	if decision.is_empty():
		return
	_text(39, 36, "DECISION LAB     /     " + PW.VERSION, 14, MINT)
	_text(37, 79, "Priority Weights", 38)
	draw_style_box(_panel(PANEL, 16), Rect2(36, 106, 518, 626))
	draw_style_box(_panel(PANEL, 16), Rect2(586, 106, 578, 626))
	_text(61, 146, "What’s missing?", 24)
	_text(61, 172, "0 = satisfied       /       100 = maximum need", 15, MUTED)
	var index := 0
	for key in model.needs:
		var y := 218 + index * 39
		var value := float(state.needs.get(key, 0.0))
		draw_circle(Vector2(66, y - 6), 4, GROUP_COLORS[model.needs[key].group])
		_text(82, y, key.capitalize(), 17)
		_text(477, y, "%3d" % roundi(value * 100), 17, APRICOT if value >= 0.6 else INK)
		index += 1
	draw_line(Vector2(60, 595), Vector2(530, 595), EDGE, 2)
	_text(61, 630, "Hunger ahead", 16, APRICOT)
	_text(477, 630, "%3d" % roundi(forecast.value), 17, APRICOT)
	_text(39, 762, footer, 16, MUTED)
	if not decision.ok:
		_text(613, 165, decision.error, 16, APRICOT, 510)
		return
	var chosen: String = decision.choice
	var follow: String = decision.follow_up
	_text(613, 143, WHY[decision.reason].to_upper(), 15, APRICOT)
	_text(611, 191, NAMES[chosen], 36, MINT)
	var caption: String = "The resident can wait here." if chosen == "idle" else "Ready to begin."
	if world.has("reserves"):
		caption = "Meal reserve: %d of %d prepared." % [state.stock.meal, world.reserves.meal]
	if follow != "":
		caption = "Next opportunity: " + NAMES[follow] + ". Recheck after completion."
	elif decision.intent == "continue":
		caption = "Stay with the current activity."
	elif decision.intent == "switch":
		caption = "Interrupt: " + NAMES[state.current.id] + "."
	_text(613, 220, caption, 16, INK)
	_text(613, 258, "ACTION", 13, MUTED)
	_text(849, 258, "BAND", 13, MUTED)
	_text(1061, 258, "SCORE", 13, MUTED)
	var slot := 0
	var selected: Dictionary
	for row in decision.ranked:
		if row.id == chosen:
			selected = row
		if slot >= 6:
			continue
		var y := 289 + slot * 33
		if row.id == chosen:
			draw_style_box(_panel(Color("1a403d"), 6), Rect2(605, y - 21, 535, 30))
		var color := MINT if row.id == chosen else INK
		_text(613, y, NAMES[row.id], 16, color)
		_text(849, y, row.band.capitalize(), 15, color)
		_text(1061, y, "%+.3f" % row.score, 15, color)
		slot += 1
	draw_line(Vector2(613, 475), Vector2(1134, 475), EDGE, 2)
	_text(613, 502, "WHY THIS CHOICE?", 13, MUTED)
	var details := PackedStringArray()
	for key in selected.benefits:
		details.append("%s %+.2f" % [key.capitalize(), selected.benefits[key]])
	for i in 2:
		var text := "    ".join(details.slice(3 * i, 3 * i + 3))
		if i == 0 and details.is_empty():
			text = "No immediate benefit." if chosen != "idle" else "Rest can beat a low-value errand."
		_text(613, 529 + i * 23, text, 15, INK, 525)
	_text(613, 581, "Fit ×%.2f    Cost −%.2f    Plan +%.2f    Stock %+.2f" % [selected.multiplier, selected.cost, selected.future, selected.reserve], 16, MINT)
	_text(613, 618, "SUPPLIES", 13, MUTED)
	_text(613, 643, "Water %d       Leaves %d       Ingredients %d       Meals %d" % [state.stock.water, state.stock.leaves, state.stock.ingredients, state.stock.get("meal", 0)], 16)

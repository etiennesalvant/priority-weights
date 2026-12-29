extends SceneTree
## Exercise the actual example controls. Optional -- --capture saves one view
## per scenario under user://, only with a rendering driver.

var failures := 0
var checks := 0


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var capture := OS.get_cmdline_user_args().has("--capture")
	var view := SubViewport.new()
	view.size = Vector2i(1200, 780)
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	view.handle_input_locally = true
	root.add_child(view)
	var lab = load("res://example/lab.tscn").instantiate()
	view.add_child(lab)
	await process_frame
	for i in lab.cases.size():
		lab.picker.item_selected.emit(i)
		check(lab.decision.ok and lab.decision.choice == lab.cases[i].expected, "preset %d" % i)
		if capture:
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var img := view.get_texture().get_image()
			check(img.get_size() == view.size and img.save_png("user://lab-%02d.png" % i) == OK, "capture")
		lab.finish.pressed.emit()
		check(lab.decision.ok, "apply and recalculate")
	lab.load_case(0)
	lab.controls.security.value = 97
	check(lab.decision.choice == "latch", "slider invokes reevaluation")
	lab.controls.security.value = 0
	lab.fixtures.heat.pressed.emit()
	check(lab.decision.excluded.has("tea"), "heat source disabled")
	lab.load_case(3)
	lab.phase_button.pressed.emit()
	check(lab.decision.choice == "tidy", "time changes priority")
	lab.load_case(2)
	lab.forecast.value = 0
	check(lab.decision.choice == "read", "without the forecast, leisure beats preparing a meal")
	lab.load_case(0)
	await process_frame
	for down in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = down
		event.position = lab.finish.get_global_rect().get_center()
		event.global_position = event.position
		view.push_input(event, true)
	check(lab.state.stock.water == 1 and lab.state.stock.leaves == 0, "pointer applies one transaction")
	lab.load_case(0)
	check(lab.state.stock.water == 2 and lab.state.stock.leaves == 1, "reset restores fresh data")
	view.queue_free()
	await process_frame
	print("Lab / %d checks / %d failures" % [checks, failures])
	quit(1 if failures else 0)

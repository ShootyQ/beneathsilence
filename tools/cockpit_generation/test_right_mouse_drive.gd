extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _right_button(pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	event.position = Vector2(32, 32)
	root.push_input(event, true)

func _step(pilot: SubmarineController, count: int) -> void:
	for i in count:
		await physics_frame
		pilot._update_assisted_inputs(1.0 / 60.0)
		pilot._update_underwater_physics(1.0 / 60.0)

func _test() -> void:
	var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
	pilot.position.y = -34.0
	root.add_child(pilot)
	pilot.set_physics_process(false)
	await physics_frame
	var start := pilot.position
	_right_button(true)
	assert(pilot._rmb_looking)
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(70, 160)
	root.push_input(motion, true)
	await _step(pilot, 60)
	assert(pilot.state.throttle_lever > .9)
	assert(pilot.position.y < start.y - 1)
	assert(pilot.position.z < start.z - 1)
	assert(absf(pilot.rotation.y) > .05)
	_right_button(false)
	assert(not pilot._rmb_looking)
	await _step(pilot, 180)
	assert(pilot.velocity.length() < .08)
	assert(absf(pilot.rotation.x) < .02)
	assert(absf(pilot.position.y - pilot._target_hold_y) < .1)
	_right_button(true)
	await _step(pilot, 30)
	pilot.state.trigger_all_stop()
	await _step(pilot, 60)
	assert(pilot.state.throttle_lever == 0)
	assert(pilot.velocity.length() < .08)
	_right_button(false)
	await _step(pilot, 1)
	_right_button(true)
	await _step(pilot, 20)
	assert(pilot.state.throttle_lever > .9)
	_right_button(false)
	assert(pilot._targets.size() == 37)
	for player in pilot.find_children("*", "AudioStreamPlayer", true, false):
		player.stop()
	await create_timer(.45).timeout
	pilot.queue_free()
	await process_frame
	print("PASS: RMB-only thrust, mouse pitch and turn, release to hover, all-stop lockout and unchanged cockpit controls")
	quit()

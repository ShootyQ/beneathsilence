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
	var ocean := OceanSystem.new()
	root.add_child(ocean)
	pilot.set_ocean(ocean)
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
	# A final mouse motion creates an in-flight turn and pitch target. Releasing
	# before the smoothed body reaches it must preserve the *visible* view.
	motion.relative = Vector2(60, 55)
	root.push_input(motion, true)
	await _step(pilot, 2)
	var held_pitch := pilot._surf_pitch
	var held_heading := pilot._heading_rad
	var held_depth := pilot.position.y
	_right_button(false)
	assert(not pilot._rmb_looking)
	await _step(pilot, 180)
	assert(pilot.velocity.length() < .08)
	assert(absf(pilot._surf_pitch - held_pitch) < .001)
	assert(absf(pilot._heading_rad - held_heading) < .001)
	assert(absf(pilot.position.y - held_depth) < .1)
	# Angled stationary cockpit controls and photography remain usable.
	var flood := pilot._cockpit.find_child("Ctrl_port_flood", true, false) as CockpitInteractable
	pilot._toggle_panorama()
	pilot._update_pilot_camera(1.0)
	var old_flood := pilot.state.port_light_on
	assert(pilot._control_at(pilot._pilot_cam.unproject_position(flood.global_position)) == flood)
	flood.interact_click()
	assert(pilot.state.port_light_on != old_flood)
	var photo_count := pilot.state.photo_count
	pilot.state.request_photo_snap()
	assert(pilot._crt_rig._pending_number > photo_count) # GPU frame readback is asynchronous
	assert(absf(pilot._surf_pitch - held_pitch) < .001)
	_right_button(true)
	await _step(pilot, 30)
	held_pitch = pilot._surf_pitch
	held_heading = pilot._heading_rad
	held_depth = pilot.position.y
	pilot.state.trigger_all_stop()
	await _step(pilot, 60)
	assert(pilot.state.throttle_lever == 0)
	assert(pilot.velocity.length() < .35) # Depth hold can gently correct braking overshoot.
	await _step(pilot, 120)
	assert(pilot.velocity.length() < .08)
	assert(absf(pilot._surf_pitch - held_pitch) < .001)
	assert(absf(pilot._heading_rad - held_heading) < .001)
	assert(absf(pilot.position.y - held_depth) < .1)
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
	ocean.queue_free()
	await process_frame
	print("PASS: RMB-only thrust, mouse pitch and turn, exact release attitude/depth, level-independent photography, all-stop lockout and unchanged cockpit controls")
	quit()

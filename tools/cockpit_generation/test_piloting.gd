extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _step(pilot: SubmarineController, count: int, thrust: float, turn: float, vertical: float, pitch: float) -> void:
	for i in count:
		await physics_frame
		pilot._apply_assisted_inputs(1.0 / 60.0, thrust, turn, vertical, pitch)
		pilot._update_underwater_physics(1.0 / 60.0)

func _test() -> void:
	var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
	pilot.position.y = -34.0
	root.add_child(pilot)
	pilot.set_physics_process(false)
	await physics_frame
	assert(pilot.assisted_piloting)
	assert(not pilot.state.auto_level)
	assert(pilot._targets.size() == 37)
	var start := pilot.position
	await _step(pilot, 60, 1, 0, 0, -1)
	assert(pilot.position.y < start.y - 1.0)
	assert(pilot.position.z < start.z - 2.0)
	assert(pilot.rotation.x < -.2)
	var held_pitch := pilot._surf_pitch
	var held_heading := pilot._heading_rad
	var held_depth := pilot.position.y
	await _step(pilot, 180, 0, 0, 0, 0)
	assert(pilot.velocity.length() < .08)
	assert(absf(pilot._surf_pitch - held_pitch) < .001)
	assert(absf(pilot._heading_rad - held_heading) < .001)
	assert(absf(pilot.position.y - held_depth) < .1)
	print("PASS: pitched forward dive, release to hover at the exact viewing angle")
	var level_switch := pilot._cockpit.find_child("Ctrl_auto_level", true, false) as CockpitInteractable
	assert(level_switch != null)
	level_switch.interact_click()
	assert(pilot.state.auto_level)
	await _step(pilot, 120, 0, 0, 0, 0)
	assert(absf(pilot._surf_pitch) < .02)
	assert(absf(pilot.position.y - held_depth) < .1)
	level_switch.interact_click()
	assert(not pilot.state.auto_level)
	print("PASS: existing stabilizer switch levels the hull without changing depth")
	var depth := pilot.position.y
	await _step(pilot, 60, 0, 0, 1, 0)
	assert(pilot.position.y > depth + 2.0)
	assert(pilot.rotation.x > .1)
	held_pitch = pilot._surf_pitch
	await _step(pilot, 180, 0, 0, 0, 0)
	assert(pilot.velocity.length() < .08)
	assert(absf(pilot._surf_pitch - held_pitch) < .001)
	print("PASS: vertical translation and attitude hold")
	await _step(pilot, 30, 1, 1, 0, 0)
	held_pitch = pilot._surf_pitch
	held_heading = pilot._heading_rad
	pilot.state.trigger_all_stop()
	await _step(pilot, 60, 1, 1, 0, 0)
	assert(pilot.velocity.length() < .08)
	assert(pilot.state.throttle_lever == 0)
	assert(absf(pilot._surf_pitch - held_pitch) < .001)
	assert(absf(pilot._heading_rad - held_heading) < .001)
	await _step(pilot, 1, 0, 0, 0, 0)
	await _step(pilot, 30, 1, 0, 0, 0)
	assert(pilot.velocity.length() > 1)
	pilot._set_assisted_piloting(false)
	assert(not pilot.assisted_piloting)
	pilot.state.throttle_lever = .5
	pilot._update_manual_inputs(1.0 / 60.0)
	assert(pilot.state.throttle_lever == .5)
	pilot._set_assisted_piloting(true)
	assert(not pilot.state.auto_level)
	print("PASS: all-stop interlock and original manual throttle mode")
	var ocean := OceanSystem.new()
	root.add_child(ocean)
	var transform := Transform3D(Basis.from_euler(Vector3(.25, .9, -.1)), Vector3(4, -1, 20))
	ocean.set_submarine_cutout(transform, true, 1.0)
	assert(ocean._material.get_shader_parameter("sub_cabin_enabled"))
	assert(ocean._material.get_shader_parameter("sub_cabin_pos").is_equal_approx(transform.origin))
	assert(ocean._material.get_shader_parameter("sub_cabin_right").is_equal_approx(transform.basis.x))
	assert(ocean._material.get_shader_parameter("sub_cabin_up").is_equal_approx(transform.basis.y))
	assert(ocean._material.get_shader_parameter("sub_cabin_back").is_equal_approx(transform.basis.z))
	ocean.set_submarine_cutout(Transform3D.IDENTITY, false, 0)
	assert(not ocean._material.get_shader_parameter("sub_cabin_enabled"))
	print("PASS: water exclusion follows rotated hull and disables on recovery")
	for player in pilot.find_children("*", "AudioStreamPlayer", true, false):
		player.stop()
	pilot.queue_free()
	ocean.queue_free()
	await process_frame
	quit()

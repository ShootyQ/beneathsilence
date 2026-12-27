## godot --headless --script tools/cockpit_generation/test_hardware.gd
extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
	root.add_child(pilot)
	await physics_frame
	await process_frame
	var cabin: CockpitBuilder = pilot.get_node("Cockpit07")
	var state := pilot.state
	var ids := {}
	for child in cabin.find_children("*", "Area3D", true, false):
		if child is CockpitInteractable:
			ids[child.control_id] = child
			if child.kind != CockpitInteractable.ControlKind.SCREEN_FOCUS:
				assert(child._moving_part != null)
				child.set_hovered(true)
				child.set_hovered(false)
	assert(ids.size() == 37)
	assert(cabin.hardware.meshes.size() == 21)
	# Check that PBR finishes are local, shared across panels and isolated
	# from indicator lights, hover feedback and the window openings.
	var frame := cabin.find_child("Canopy",true,false) as MeshInstance3D
	var edge := cabin.find_child("EdgeWear",true,false) as MeshInstance3D
	var wings := cabin.find_child("InstrumentWings",true,false) as MeshInstance3D
	assert(edge and edge.mesh.get_surface_count() == 2)
	assert(frame.get_active_material(0) == wings.get_active_material(0))
	for part in [frame, edge, wings]:
		for i in part.mesh.get_surface_count():
			var mat := part.get_active_material(i) as StandardMaterial3D
			assert(mat.uv1_triplanar and not mat.uv1_world_triplanar)
			assert(mat.albedo_texture and mat.normal_enabled and mat.normal_texture)
			assert(mat.roughness_texture and mat.metallic_texture)
			assert(mat.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED)
	var bat := ids.port_flood.find_child("ToggleBat",true,false) as MeshInstance3D
	assert(bat.material_override.normal_enabled)
	ids.port_flood.set_hovered(true)
	assert(bat.material_override.emission_enabled)
	ids.port_flood.set_hovered(false)
	assert(not bat.material_override.emission_enabled)
	assert(ids.port_flood._led_material.albedo_texture == null)
	assert(cabin.glass_material == null)
	ids.defogger.interact_click()
	assert(cabin.glass_material == null)

	# Settle smoothing deterministically without driving the physics simulation.
	ids.port_flood._process(0.2)
	assert(ids.port_flood._moving_part.rotation.x < 0)
	ids.port_flood.interact_click()
	ids.port_flood._process(0.2)
	assert(ids.port_flood._moving_part.rotation.x > 0)
	assert(not ids.port_flood._led_material.emission_enabled)
	for mode in range(3):
		state.cabin_light_mode = mode
		ids.cabin_lights._process(.2)
		assert(is_equal_approx(ids.cabin_lights._moving_part.rotation_degrees.x, 17.0 - 17.0 * mode))
	ids.sonar_range.interact_scroll(1)
	ids.sonar_range._process(.2)
	assert(state.sonar_range_idx == 2)
	assert(ids.sonar_range._moving_part.rotation.z < 0)
	ids.sonar_gain.interact_scroll(-1)
	assert(is_equal_approx(state.sonar_gain, .53))
	ids.throttle_lever.interact_drag(1.0)
	ids.ballast_lever.interact_drag(-1.0)
	ids.throttle_lever._process(.2)
	ids.ballast_lever._process(.2)
	assert(ids.throttle_lever._moving_part.rotation.x < 0)
	assert(ids.ballast_lever._moving_part.rotation.x > 0)

	ids.all_stop.set_hovered(true)
	ids.all_stop._process(.2)
	assert(ids.all_stop.guard.rotation.x < -1.5)
	ids.all_stop.set_hovered(false)
	ids.all_stop._process(.2)
	assert(is_zero_approx(ids.all_stop.guard.rotation.x))
	var key := InputEventKey.new()
	key.keycode = KEY_SPACE
	key.pressed = true
	pilot._unhandled_input(key)
	assert(state.throttle_lever == 0 and state.ballast_lever == 0)
	ids.all_stop._process(.03)
	assert(ids.all_stop.guard.rotation.x < 0)
	assert(ids.all_stop._moving_part.position.z < .011)
	ids.all_stop._process(.8)
	assert(is_zero_approx(ids.all_stop.guard.rotation.x))
	assert(is_equal_approx(ids.all_stop._moving_part.position.z, .011))
	state.set_camera(2)
	ids.cam_2._process(.02)
	assert(ids.cam_2._moving_part.position.z < .011)
	assert(ids.cam_2._led_material.emission_enabled)
	state.depth_m = 200
	cabin._process(.3)
	assert(is_zero_approx(cabin._needle_depth.rotation.z))
	assert(cabin._needle_depth.has_node("Pointer"))
	for player in pilot.find_children("*", "AudioStreamPlayer", true, false):
		player.stop()
	await create_timer(.45).timeout
	pilot.queue_free()
	await process_frame
	print("PASS: PBR finishes, hardware, controls, alarm guard, keyboard feedback and clear canopy")
	quit()

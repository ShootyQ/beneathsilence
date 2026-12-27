## Run from the project root after Godot has imported the GLBs.
## godot --headless --script tools/cockpit_generation/test_cabin.gd
extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var controls := {}
	for v2 in [true, false]:
		var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
		pilot.use_cockpit_v2 = v2
		root.add_child(pilot)
		await physics_frame
		await process_frame
		var cabin: CockpitBuilder = pilot.get_node("Cockpit07")
		var ids := {}
		for child in cabin.find_children("*", "Area3D", true, false):
			if child is CockpitInteractable:
				assert(not ids.has(child.control_id))
				ids[child.control_id] = child
		if v2:
			assert(cabin.glass_material == null)
			assert(cabin.has_node("PressureCabinV2"))
			assert(not cabin.has_node("CanopyGlassAndRear"))
			assert(cabin.yoke_pivot.get_child(0).find_children("*", "MeshInstance3D", true, false).size() > 0)
			assert(ids.size() >= 30)
			var light := pilot.state.port_light_on
			ids.port_flood.interact_click()
			assert(light != pilot.state.port_light_on)
			ids.cam_1.interact_click()
			assert(pilot.state.active_camera == 1)
			ids.sonar_focus.interact_click()
			assert(pilot._focus_mode == "sonar")
			for id in ids:
				controls[id] = true
		else:
			assert(cabin.glass_material != null)
			assert(ids.size() == controls.size())
			for id in ids:
				assert(controls.has(id))
		pilot._ambience.stop()
		await create_timer(.12).timeout
		pilot.queue_free()
		await process_frame
	print("PASS: clear v2, animated helm mount, light, camera, focus and ", controls.size(), " controls in both cockpits.")
	quit()

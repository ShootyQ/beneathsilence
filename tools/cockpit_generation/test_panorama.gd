extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
	root.add_child(pilot)
	pilot.set_physics_process(false)
	pilot.set_process(false)
	var cam := pilot._pilot_cam
	var panel := pilot._cockpit.get_node("OverheadConsole") as Node3D
	var backing := pilot._cockpit.find_child("SuspendedCluster", true, false) as Node3D
	assert(backing != null)
	assert(pilot._panoramic_view and not panel.visible and not backing.visible)
	assert(cam.position.is_equal_approx(SubmarineController.V2_EXPLORE_EYE))
	assert(pilot._targets.size() == 37)
	for size in [Vector2i(1920,1080), Vector2i(1280,800), Vector2i(1024,768)]:
		root.size = size
		await process_frame
		pilot._update_pilot_camera(1.0)
		# Sample the actual central aperture (conservative inner edges of the
		# trapezoid from build.py), in cabin coordinates. Side windows are extra.
		var visible_rect := root.get_visible_rect()
		var water := 0
		var samples := 0
		for j in range(40):
			for i in range(60):
				var p := visible_rect.position + Vector2((i+.5)/60., (j+.5)/40.) * visible_rect.size
				var direction := pilot.global_basis.inverse() * cam.project_ray_normal(p)
				var origin := pilot.to_local(cam.project_ray_origin(p))
				var hit := origin + direction * ((-1.26-origin.z)/direction.z)
				var half_width := lerpf(.432,.502,clampf((hit.y+.207)/.549,0.,1.))
				if absf(hit.x) <= half_width and hit.y >= -.207 and hit.y <= .342:
					water += 1
				samples += 1
		var coverage := float(water)/samples
		print(size, ": unobstructed central window coverage (conservative) ", coverage)
		assert(coverage > .72)
	# Real key dispatch switches back to the original full cockpit.
	var press := InputEventKey.new()
	press.keycode = KEY_C
	press.pressed = true
	root.push_input(press, true)
	pilot._update_pilot_camera(1.0)
	assert(not pilot._panoramic_view and panel.visible and backing.visible)
	assert(cam.position.distance_to(SubmarineController.V2_EYE) < .006)
	assert(is_equal_approx(cam.fov,SubmarineController.V2_FOV))
	root.size = Vector2i(1920,1080)
	await process_frame
	for target in pilot._targets:
		assert(pilot._control_at(cam.unproject_position(target.global_position)) == target.get_parent())
	# Return and inspect the overhead without permanently deleting it.
	root.push_input(press, true)
	pilot._update_pilot_camera(1.0)
	assert(pilot._panoramic_view and not panel.visible and not backing.visible)
	pilot._toggle_or_set_focus("overhead")
	pilot._update_pilot_camera(1.0)
	assert(panel.visible and backing.visible)
	pilot._toggle_or_set_focus("overhead")
	pilot._update_pilot_camera(1.0)
	assert(not panel.visible and not backing.visible)
	print("PASS: window-first default, original full instrument view, all 37 targets, focus restoration")
	pilot.queue_free()
	await process_frame
	quit()

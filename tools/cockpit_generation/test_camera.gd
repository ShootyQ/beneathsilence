## Verify the camera render target and projected screen geometry without GPU readback.
extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
	root.add_child(pilot)
	var rig := pilot._crt_rig
	var cam := pilot._pilot_cam
	assert(rig._viewport.size == Vector2i(640, 480))
	for size in [Vector2i(1920,1080), Vector2i(1280,800), Vector2i(1024,768)]:
		root.size = size
		await process_frame
		pilot._cycle_focus_view()
		pilot._update_pilot_camera(1.0)
		assert(rig._viewport.size == Vector2i(1440,1080))
		var screen := pilot._monitor
		var upper := cam.unproject_position(screen.to_global(Vector3(-.1375,.1025,0)))
		var lower := cam.unproject_position(screen.to_global(Vector3(.1375,-.1025,0)))
		var rect := root.get_visible_rect()
		assert(rect.has_point(upper) and rect.has_point(lower))
		assert((lower.y-upper.y)/rect.size.y > .79)
		assert(pilot._control_at((upper+lower)*.5).control_id == "crt_focus")
		for i in 4:
			pilot.state.set_camera(i)
			assert(rig._viewport.get_camera_3d() == rig._cameras[i])
			if size.x == 1920:
				var button := pilot._cockpit.find_child("Ctrl_cam_%d" % i,true,false) as Node3D
				var pos := cam.unproject_position(button.global_position)
				assert(rect.has_point(pos) and pilot._control_at(pos) == button)
		pilot._toggle_or_set_focus("crt")
		pilot._update_pilot_camera(1.0)
		assert(rig._viewport.size == Vector2i(640,480))
	pilot._ambience.stop()
	await create_timer(.45).timeout
	pilot.queue_free()
	await process_frame
	print("PASS: preview, HD inspection, framing, camera buttons and all four feeds")
	quit()

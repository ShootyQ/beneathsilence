## Exercise viewport input dispatch, including clicks with no preceding hover.
extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _mouse(point: Vector2, button: MouseButton, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.button_index = button
	event.pressed = down
	root.push_input(event, true)

func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _test() -> void:
	var world: UnderwaterTestWorld = load("res://scenes/world/underwater_test.tscn").instantiate()
	root.add_child(world)
	current_scene = world
	var pilot := world.submarine
	var cam := pilot._pilot_cam
	pilot._toggle_panorama()
	pilot._update_pilot_camera(1.0)
	var state := pilot.state
	var sweep := pilot._sonar._sweep_angle
	for camera in pilot._crt_rig._cameras:
		assert((camera.cull_mask & pilot._cockpit.lighting.INTERIOR) == 0)
		assert(camera.global_position != Vector3.ZERO)
	for size in [Vector2i(1024,576), Vector2i(1920,1080), Vector2i(1600,1000)]:
		root.size = size
		await process_frame
		await physics_frame
		assert(is_equal_approx(root.scaling_3d_scale,1))
		assert(pilot._targets.size() == 37)
		for box in pilot._targets:
			var point := cam.unproject_position(box.global_position)
			assert(pilot._control_at(point) == box.get_parent(),String(box.get_parent().name))
		var flood := pilot._cockpit.find_child("Ctrl_port_flood",true,false) as CockpitInteractable
		var before := state.port_light_on
		var pos := cam.unproject_position(flood.global_position)
		assert(root.get_visible_rect().has_point(pos))
		_mouse(pos,MOUSE_BUTTON_LEFT,true)
		_mouse(pos,MOUSE_BUTTON_LEFT,false)
		assert(state.port_light_on != before)
		var dial := pilot._cockpit.find_child("Ctrl_sonar_range",true,false) as CockpitInteractable
		var idx := state.sonar_range_idx
		_mouse(cam.unproject_position(dial.global_position),MOUSE_BUTTON_WHEEL_UP,true)
		assert(state.sonar_range_idx == (idx+1)%4)
		print("PASS: ",size," projected targets, click and wheel")
	_key(KEY_P,true)
	_key(KEY_P,false)
	await physics_frame
	await physics_frame
	assert(not pilot._sonar._burst_pending and pilot._sonar._ping_ring > 0)
	var start := pilot.global_position
	_key(KEY_W,true)
	_key(KEY_A,true)
	await create_timer(.55).timeout
	_key(KEY_W,false)
	_key(KEY_A,false)
	assert(state.speed_mps > 0 and pilot.global_position.distance_to(start) > .01)
	assert(absf(pilot._cockpit.yoke_pivot.rotation.z) > .05)
	assert(pilot._sonar._sweep_angle != sweep)
	assert(pilot._status_label.text.contains("FPS"))
	_key(KEY_SPACE,true)
	_key(KEY_SPACE,false)
	assert(state.throttle_lever == 0)
	var screen := pilot._cockpit.find_child("Ctrl_sonar_focus",true,false) as CockpitInteractable
	var screen_pos := cam.unproject_position(screen.global_position)
	_mouse(screen_pos,MOUSE_BUTTON_LEFT,true)
	_mouse(screen_pos,MOUSE_BUTTON_LEFT,false)
	assert(pilot._focus_mode == "sonar")
	await create_timer(3.0).timeout
	assert(not pilot._toast_panel.visible)
	for player in pilot.find_children("*","AudioStreamPlayer",true,false):
		player.stop()
	await create_timer(.45).timeout
	world.queue_free()
	await process_frame
	print("PASS: movement, helm, sonar sweep, HUD, stop and focus")
	quit()

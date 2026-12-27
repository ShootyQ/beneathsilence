## godot --headless -s tools/cockpit_generation/test_lighting.gd
extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var pilot: SubmarineController = load("res://scenes/submarine/submarine.tscn").instantiate()
	root.add_child(pilot)
	await process_frame
	var cabin: CockpitBuilder = pilot.get_node("Cockpit07")
	var state := pilot.state
	var rig := cabin.lighting
	assert(rig.dials.size() == 4)
	assert(rig.indicators.size() > 0)
	var frame := cabin.find_child("Canopy", true, false) as MeshInstance3D
	assert(frame.layers == rig.INTERIOR)
	assert(pilot.get_node("PilotCamera").cull_mask & frame.layers)
	assert(rig.task.spot_range == 1.5)
	for lamp in [cabin.cabin_light, cabin.gauge_light, rig.task, rig.bounce, rig.crt, rig.scope]:
		assert(lamp.light_cull_mask == rig.INTERIOR)
		assert(lamp.light_volumetric_fog_energy == 0 and not lamp.shadow_enabled)
	assert(cabin.port_flood.visible and cabin.stbd_flood.visible)
	var warm := cabin.cabin_light.light_energy
	var key := InputEventKey.new()
	key.keycode = KEY_N
	key.pressed = true
	pilot._unhandled_input(key)
	cabin._process(.02)
	assert(state.cabin_light_mode == 2)
	assert(cabin.cabin_light.light_energy < warm and cabin.cabin_light.light_energy > .24)
	cabin._process(2)
	assert(cabin.cabin_light.light_color.g < .3)
	assert(rig.dials[0].emission.g < .5)
	assert(rig.indicators[0].indicator_scale < .5)
	assert(is_equal_approx(cabin.crt_material.get_shader_parameter("instrument_brightness"),.48))
	state.cycle_cabin_light()
	cabin._process(2)
	assert(not rig.task.visible and not cabin.cabin_light.visible and not cabin.gauge_light.visible)
	assert(rig.dials[0].emission_energy_multiplier > 0)
	assert(is_equal_approx(cabin.sonar_material.get_shader_parameter("instrument_brightness"),.24))
	assert(cabin.port_flood.visible and cabin.stbd_flood.visible)
	state.cycle_cabin_light()
	state.silent_running = true
	cabin._process(2)
	assert(state.cabin_light_mode == 1 and cabin.cabin_light.light_color.g < .3)
	state.silent_running = false
	state.depth_m = 12
	state.camera_bus_on = false
	cabin._process(2)
	assert(rig.bounce.visible and not rig.crt.visible and rig.scope.visible)
	assert(is_equal_approx(cabin.cabin_light.light_energy,warm))
	state.depth_m = 180
	state.camera_bus_on = true
	state.crt_display_mode = 2
	state.sonar_mode = 0
	cabin._process(2)
	assert(not rig.bounce.visible and rig.crt.visible and not rig.scope.visible)
	assert(rig.crt.light_color.r > rig.crt.light_color.b)
	state.battery_pct = 0
	cabin._process(.01)
	assert(not cabin.port_flood.visible and not cabin.stbd_flood.visible)
	assert(not rig.crt.visible and not rig.task.visible and not cabin.cabin_light.visible)
	assert(rig.dials[0].emission_energy_multiplier == 0)
	assert(rig.indicators[0].indicator_scale == 0)
	assert(cabin.glass_material == null)
	for player in pilot.find_children("*", "AudioStreamPlayer", true, false):
		player.stop()
	await create_timer(.45).timeout
	pilot.queue_free()
	await process_frame
	print("PASS: light isolation, fades, night, blackout, silent running, power, depth and screens")
	quit()

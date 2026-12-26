class_name CockpitBuilder
extends Node3D

## Procedurally builds Cockpit 07 matching the retro-analog deep-sea submersible layout:
##   - 5-facet riveted steel pressure canopy + upper brow windows + scratched acrylic glass
##   - Overhead gauge cluster (Depth, Hull, Battery, O2) + EXT LIGHTS & POWER BUS switches
##   - Far-Left Ballast lever + dive trim toggles
##   - Left-Center live CRT monitor + 4 camera-view buttons + Photo Snap + Mode
##   - Center animated dual-grip yoke + PROPULSION & THRUST switches + red All-Stop
##   - Right-Center live circular green phosphor sonar + 3 rotary knobs
##   - Far-Right Main Throttle lever + Sonar Gain & Hydrophone knobs
##   - Twin lower-corner exterior floodlight housings with soft volumetric light cones

const INTERACT_LAYER: int = 8 # Dedicated collision layer for cockpit raycast controls

var state: SubmarineState
var on_focus_requested: Callable # func(focus_name: String)

# References exposed to SubmarineController for live animation & lighting
var crt_material: ShaderMaterial
var sonar_material: ShaderMaterial
var glass_material: ShaderMaterial
var yoke_pivot: Node3D
var cabin_light: OmniLight3D
var gauge_light: OmniLight3D
var port_flood: SpotLight3D
var stbd_flood: SpotLight3D
var aux_spot: SpotLight3D
var port_cone: MeshInstance3D
var stbd_cone: MeshInstance3D

# Analog gauge needle pivots & warning lamps
var _needle_depth: Node3D
var _needle_hull: Node3D
var _needle_battery: Node3D
var _needle_oxygen: Node3D
var _lamp_depth: StandardMaterial3D
var _lamp_caution: StandardMaterial3D
var _lamp_batt: StandardMaterial3D
var _lamp_o2: StandardMaterial3D

# Shared weathered materials
var _mat_panel: StandardMaterial3D
var _mat_canopy: StandardMaterial3D
var _mat_dark_iron: StandardMaterial3D
var _mat_rubber: StandardMaterial3D
var _mat_brass: StandardMaterial3D
var _mat_chrome: StandardMaterial3D
var _mat_red_switch: StandardMaterial3D


func build(sub_state: SubmarineState, focus_cb: Callable) -> void:
	state = sub_state
	on_focus_requested = focus_cb
	_create_materials()
	_build_canopy_and_glass()
	_build_overhead_console()
	_build_center_console_and_yoke()
	_build_left_crt_console()
	_build_far_left_ballast_wing()
	_build_right_sonar_console()
	_build_far_right_throttle_wing()
	_build_exterior_floodlights()
	_build_interior_lighting()


func _process(delta: float) -> void:
	if state == null:
		return

	# Smooth analog gauge needles (0..1 maps +135 deg -> -135 deg clockwise facing +Z)
	_set_needle(_needle_depth, clampf(state.depth_m / 400.0, 0.0, 1.0), delta)
	_set_needle(_needle_hull, clampf(state.hull_pct / 100.0, 0.0, 1.0), delta)
	_set_needle(_needle_battery, clampf(state.battery_pct / 100.0, 0.0, 1.0), delta)
	_set_needle(_needle_oxygen, clampf(state.oxygen_pct / 100.0, 0.0, 1.0), delta)

	# Warning indicator lamps
	var blink: bool = fmod(Time.get_ticks_msec() * 0.001, 0.7) < 0.38
	_set_lamp(_lamp_depth, state.is_depth_warning(), Color(1.0, 0.35, 0.08) if state.depth_m > state.max_safe_depth_m else Color(1.0, 0.72, 0.18), blink and state.depth_m > state.max_safe_depth_m)
	_set_lamp(_lamp_caution, state.is_master_caution(), Color(1.0, 0.14, 0.10), blink)
	_set_lamp(_lamp_batt, state.battery_pct < 30.0, Color(1.0, 0.65, 0.12), state.battery_pct < 15.0 and blink)
	_set_lamp(_lamp_o2, state.oxygen_pct < 35.0, Color(1.0, 0.48, 0.12), state.oxygen_pct < 20.0 and blink)

	# Animate central dual-grip yoke from live steering state
	if yoke_pivot != null:
		var target_pitch: float = clampf(-state.steer_pitch * 0.28 - state.throttle_lever * 0.12, -0.35, 0.35)
		var target_roll: float = clampf(state.steer_yaw * 0.42, -0.45, 0.45)
		var t: float = clampf(delta * 10.0, 0.0, 1.0)
		yoke_pivot.rotation.x = lerpf(yoke_pivot.rotation.x, target_pitch, t)
		yoke_pivot.rotation.z = lerpf(yoke_pivot.rotation.z, target_roll, t)

	# Defogger smoothly clears window condensation
	if glass_material != null:
		var cur_c: float = float(glass_material.get_shader_parameter("condensation"))
		var target_c: float = 0.26 if state.defogger_on else 0.78
		glass_material.set_shader_parameter("condensation", lerpf(cur_c, target_c, clampf(delta * 1.4, 0.0, 1.0)))

	# Sync exterior floodlights & volumetric cones
	var has_pwr: bool = state.battery_pct > 0.5
	var p_on: bool = has_pwr and state.floodlights_on and state.port_light_on
	var s_on: bool = has_pwr and state.floodlights_on and state.stbd_light_on
	var a_on: bool = has_pwr and state.aux_spot_on

	if port_flood != null:
		port_flood.visible = p_on
	if stbd_flood != null:
		stbd_flood.visible = s_on
	if aux_spot != null:
		aux_spot.visible = a_on
	if port_cone != null:
		port_cone.visible = p_on
	if stbd_cone != null:
		stbd_cone.visible = s_on

	# Sync interior cabin lighting (Blackout / Warm Amber / Red Night)
	var mode: int = 2 if state.silent_running and state.cabin_light_mode == 1 else state.cabin_light_mode
	if cabin_light != null and gauge_light != null:
		match mode:
			0:
				cabin_light.light_energy = 0.05
				cabin_light.light_color = Color(0.28, 0.42, 0.52)
				gauge_light.light_energy = 0.22
				gauge_light.light_color = Color(0.65, 0.78, 0.65)
			1:
				cabin_light.light_energy = 0.78
				cabin_light.light_color = Color(1.0, 0.84, 0.62)
				gauge_light.light_energy = 0.55
				gauge_light.light_color = Color(1.0, 0.88, 0.66)
			2:
				cabin_light.light_energy = 0.58
				cabin_light.light_color = Color(1.0, 0.22, 0.14)
				gauge_light.light_energy = 0.48
				gauge_light.light_color = Color(1.0, 0.28, 0.16)


func _set_needle(pivot: Node3D, frac: float, delta: float) -> void:
	if pivot == null:
		return
	var target_z: float = deg_to_rad(lerpf(135.0, -135.0, frac))
	pivot.rotation.z = lerpf(pivot.rotation.z, target_z, clampf(delta * 7.5, 0.0, 1.0))


func _set_lamp(mat: StandardMaterial3D, active: bool, col: Color, pulse_off: bool) -> void:
	if mat == null:
		return
	var lit: bool = active and not pulse_off
	mat.albedo_color = col if lit else Color(0.14, 0.10, 0.08)
	mat.emission_enabled = lit
	mat.emission = col
	mat.emission_energy_multiplier = 2.8 if lit else 0.0


func _create_materials() -> void:
	var panel_albedo := load("res://assets/textures/cockpit/metal_panel_albedo.png") as Texture2D
	var panel_rough := load("res://assets/textures/cockpit/metal_panel_roughness.png") as Texture2D
	var canopy_albedo := load("res://assets/textures/cockpit/canopy_steel_albedo.png") as Texture2D
	var canopy_rough := load("res://assets/textures/cockpit/canopy_steel_roughness.png") as Texture2D

	_mat_panel = StandardMaterial3D.new()
	_mat_panel.albedo_texture = panel_albedo
	_mat_panel.roughness_texture = panel_rough
	_mat_panel.metallic = 0.52
	_mat_panel.roughness = 0.72
	_mat_panel.uv1_triplanar = true
	_mat_panel.uv1_scale = Vector3(1.6, 1.6, 1.6)

	_mat_canopy = StandardMaterial3D.new()
	_mat_canopy.albedo_texture = canopy_albedo
	_mat_canopy.roughness_texture = canopy_rough
	_mat_canopy.metallic = 0.68
	_mat_canopy.roughness = 0.65
	_mat_canopy.uv1_triplanar = true
	_mat_canopy.uv1_scale = Vector3(1.8, 1.8, 1.8)

	_mat_dark_iron = StandardMaterial3D.new()
	_mat_dark_iron.albedo_color = Color(0.13, 0.15, 0.16)
	_mat_dark_iron.metallic = 0.75
	_mat_dark_iron.roughness = 0.48

	_mat_rubber = StandardMaterial3D.new()
	_mat_rubber.albedo_color = Color(0.09, 0.10, 0.11)
	_mat_rubber.metallic = 0.08
	_mat_rubber.roughness = 0.88

	_mat_brass = StandardMaterial3D.new()
	_mat_brass.albedo_color = Color(0.46, 0.39, 0.28)
	_mat_brass.metallic = 0.78
	_mat_brass.roughness = 0.42

	_mat_chrome = StandardMaterial3D.new()
	_mat_chrome.albedo_color = Color(0.68, 0.72, 0.74)
	_mat_chrome.metallic = 0.90
	_mat_chrome.roughness = 0.28

	_mat_red_switch = StandardMaterial3D.new()
	_mat_red_switch.albedo_color = Color(0.64, 0.16, 0.12)
	_mat_red_switch.metallic = 0.18
	_mat_red_switch.roughness = 0.45

	glass_material = ShaderMaterial.new()
	glass_material.shader = load("res://shaders/cockpit_glass.gdshader") as Shader
	glass_material.set_shader_parameter("grime_texture", load("res://assets/textures/cockpit/glass_grime.png"))
	glass_material.set_shader_parameter("condensation", 0.30)


# ==============================================================================
# 1. CANOPY FRAME, RIVETS, GLASS PANES & HULL ENCLOSURE
# ==============================================================================
func _build_canopy_and_glass() -> void:
	var canopy := Node3D.new()
	canopy.name = "CanopyFrame"
	add_child(canopy)

	# Center forward window frame beams (opening: x in [-0.50, 0.50], y in [-0.24, 0.36], z = -1.28)
	_add_box(canopy, Vector3(0.0, -0.27, -1.28), Vector3(1.12, 0.07, 0.10), _mat_canopy) # Lower sill
	_add_box(canopy, Vector3(0.0,  0.39, -1.26), Vector3(1.12, 0.08, 0.10), _mat_canopy) # Upper header
	_add_box(canopy, Vector3(-0.54, 0.06, -1.28), Vector3(0.08, 0.72, 0.10), _mat_canopy) # Left pillar
	_add_box(canopy, Vector3( 0.54, 0.06, -1.28), Vector3(0.08, 0.72, 0.10), _mat_canopy) # Right pillar

	# Rivet rows on main center pillars
	for i in range(7):
		var ry: float = lerpf(-0.20, 0.32, float(i) / 6.0)
		_add_rivet(canopy, Vector3(-0.54, ry, -1.225))
		_add_rivet(canopy, Vector3( 0.54, ry, -1.225))

	# Center window glass pane
	_add_glass_pane(canopy, Vector3(0.0, 0.06, -1.28), Vector3.ZERO, Vector2(1.02, 0.62))

	# Left & Right angled side viewports (angled 38 deg back around pilot)
	for side in [-1.0, 1.0]:
		var wing := Node3D.new()
		wing.position = Vector3(side * 0.54, 0.06, -1.28)
		wing.rotation_degrees = Vector3(0.0, -side * 38.0, 0.0)
		canopy.add_child(wing)

		var cx: float = side * 0.42
		_add_box(wing, Vector3(cx, -0.33, 0.0), Vector3(0.86, 0.07, 0.10), _mat_canopy)
		_add_box(wing, Vector3(cx,  0.33, 0.0), Vector3(0.86, 0.08, 0.10), _mat_canopy)
		_add_box(wing, Vector3(side * 0.84, 0.0, 0.0), Vector3(0.08, 0.72, 0.10), _mat_canopy)
		_add_glass_pane(wing, Vector3(cx, 0.0, 0.0), Vector3.ZERO, Vector2(0.78, 0.60))

		for i in range(6):
			var ry: float = lerpf(-0.24, 0.26, float(i) / 5.0)
			_add_rivet(wing, Vector3(side * 0.84, ry, 0.055))

		# Upper angled skylight / brow window flanking the overhead console
		var brow := Node3D.new()
		brow.position = Vector3(cx * 0.92, 0.50, 0.14)
		brow.rotation_degrees = Vector3(-36.0, 0.0, 0.0)
		wing.add_child(brow)
		_add_box(brow, Vector3(0.0, 0.16, 0.0), Vector3(0.84, 0.07, 0.08), _mat_canopy)
		_add_box(brow, Vector3(side * 0.42, 0.0, 0.0), Vector3(0.07, 0.36, 0.08), _mat_canopy)
		_add_glass_pane(brow, Vector3(0.0, 0.0, 0.0), Vector3.ZERO, Vector2(0.76, 0.30))

	# Rear / Ceiling / Floor dark hull enclosure so looking back/down stays inside the sub
	_add_box(canopy, Vector3(0.0,  0.86, -0.35), Vector3(2.4, 0.10, 2.2), _mat_canopy) # Roof
	_add_box(canopy, Vector3(0.0, -0.96, -0.40), Vector3(2.4, 0.10, 2.4), _mat_dark_iron) # Floor
	_add_box(canopy, Vector3(0.0,  0.00,  0.85), Vector3(2.4, 1.90, 0.12), _mat_canopy) # Rear bulkhead
	_add_box(canopy, Vector3(-1.38, -0.05, -0.05), Vector3(0.12, 1.85, 1.85), _mat_canopy) # Far port hull wall
	_add_box(canopy, Vector3( 1.38, -0.05, -0.05), Vector3(0.12, 1.85, 1.85), _mat_canopy) # Far stbd hull wall
	# Lower front bulkhead skirt under console
	_add_box(canopy, Vector3(0.0, -0.68, -1.28), Vector3(1.5, 0.62, 0.14), _mat_dark_iron)


func _add_glass_pane(parent: Node3D, pos: Vector3, rot_deg: Vector3, size: Vector2) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	mi.mesh = quad
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.material_override = glass_material
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


# ==============================================================================
# 2. OVERHEAD INSTRUMENT PANEL (4 GAUGES + EXT LIGHTS + POWER BUS)
# ==============================================================================
func _build_overhead_console() -> void:
	var root := Node3D.new()
	root.name = "OverheadConsole"
	root.position = Vector3(0.0, 0.56, -1.14)
	root.rotation_degrees = Vector3(-19.0, 0.0, 0.0)
	add_child(root)

	# Main bolted steel instrument box
	_add_box(root, Vector3(0.0, 0.0, -0.07), Vector3(0.98, 0.25, 0.14), _mat_panel)
	_add_box(root, Vector3(0.0,  0.125, 0.0), Vector3(1.00, 0.018, 0.04), _mat_canopy)
	_add_box(root, Vector3(0.0, -0.125, 0.0), Vector3(1.00, 0.018, 0.04), _mat_canopy)
	# Corner rivets
	for sx in [-0.46, 0.46]:
		for sy in [-0.10, 0.10]:
			_add_rivet(root, Vector3(sx, sy, 0.005))

	# 4 Analog Gauges with custom printed dial faces & live rotating needles
	_needle_depth = _add_analog_gauge(root, Vector3(-0.31, 0.0, 0.012), 0.086, "res://assets/textures/cockpit/gauge_depth.png")
	_needle_hull = _add_analog_gauge(root, Vector3(-0.11, 0.0, 0.012), 0.086, "res://assets/textures/cockpit/gauge_hull.png")
	_needle_battery = _add_analog_gauge(root, Vector3(0.055, 0.050, 0.012), 0.044, "res://assets/textures/cockpit/gauge_battery.png")
	_needle_oxygen = _add_analog_gauge(root, Vector3(0.055, -0.050, 0.012), 0.044, "res://assets/textures/cockpit/gauge_oxygen.png")

	# Warning Lamps
	_lamp_depth = _add_warning_lamp(root, Vector3(-0.435, -0.045, 0.012), 0.013)
	_lamp_batt = _add_warning_lamp(root, Vector3(0.125, 0.062, 0.012), 0.011)
	_lamp_o2 = _add_warning_lamp(root, Vector3(0.125, 0.016, 0.012), 0.011)
	_lamp_caution = _add_warning_lamp(root, Vector3(0.125, -0.045, 0.014), 0.014)

	# Right Overhead Switch Box (EXT LIGHTS + 3 Red Rockers + 2 Flood Toggles + 4 Power Bus Toggles)
	_add_box(root, Vector3(0.325, 0.0, -0.004), Vector3(0.31, 0.20, 0.016), _mat_canopy)
	_add_tape(root, Vector3(0.245, 0.085, 0.006), Vector2(0.11, 0.024), "res://assets/textures/cockpit/tape_ext_lights.png")
	_add_tape(root, Vector3(0.345, -0.012, 0.006), Vector2(0.13, 0.022), "res://assets/textures/cockpit/tape_subsystems.png")

	# 2 Upper Flood Toggles (Port & Starboard)
	_add_toggle_switch(root, Vector3(0.215, 0.036, 0.010), "port_flood", "Port Floodlight", "",
		func(): state.port_light_on = not state.port_light_on; state.emit_signal("state_changed", "lights"),
		func(): return state.port_light_on,
		func(): return "ON" if state.port_light_on else "OFF"
	)
	_add_toggle_switch(root, Vector3(0.265, 0.036, 0.010), "stbd_flood", "Starboard Floodlight", "",
		func(): state.stbd_light_on = not state.stbd_light_on; state.emit_signal("state_changed", "lights"),
		func(): return state.stbd_light_on,
		func(): return "ON" if state.stbd_light_on else "OFF"
	)

	# 3 Red Guarded Rocker Switches (Main Floods, Aux Spot, Cabin Lights)
	_add_red_rocker(root, Vector3(0.325, 0.048, 0.012), "main_floods", "Main Floodlights", "L",
		func(): state.floodlights_on = not state.floodlights_on; state.emit_signal("state_changed", "lights"),
		func(): return state.floodlights_on,
		func(): return "ON" if state.floodlights_on else "OFF"
	)
	_add_red_rocker(root, Vector3(0.382, 0.048, 0.012), "aux_spot", "Aux Long-Range Spot", "K",
		func(): state.aux_spot_on = not state.aux_spot_on; state.emit_signal("state_changed", "lights"),
		func(): return state.aux_spot_on,
		func(): return "ON" if state.aux_spot_on else "OFF"
	)
	_add_red_rocker(root, Vector3(0.438, 0.048, 0.012), "cabin_lights", "Cabin Lighting Mode", "N",
		func(): state.cycle_cabin_light(),
		func(): return state.cabin_light_mode > 0,
		func(): return SubmarineState.CABIN_LIGHT_NAMES[state.cabin_light_mode]
	)

	# 4 Lower Power Bus Toggles (Cameras, Sonar, Propulsion, Defogger)
	_add_toggle_switch(root, Vector3(0.215, -0.056, 0.010), "bus_cam", "Camera Power Bus", "",
		func(): state.camera_bus_on = not state.camera_bus_on; state.emit_signal("state_changed", "bus"),
		func(): return state.camera_bus_on,
		func(): return "POWERED" if state.camera_bus_on else "CUT"
	)
	_add_toggle_switch(root, Vector3(0.285, -0.056, 0.010), "bus_sonar", "Sonar Power Bus", "",
		func(): state.sonar_bus_on = not state.sonar_bus_on; state.emit_signal("state_changed", "bus"),
		func(): return state.sonar_bus_on,
		func(): return "POWERED" if state.sonar_bus_on else "CUT"
	)
	_add_toggle_switch(root, Vector3(0.355, -0.056, 0.010), "bus_prop", "Propulsion Breaker", "",
		func(): state.propulsion_bus_on = not state.propulsion_bus_on; state.emit_signal("state_changed", "bus"),
		func(): return state.propulsion_bus_on,
		func(): return "CLOSED" if state.propulsion_bus_on else "TRIPPED"
	)
	_add_toggle_switch(root, Vector3(0.425, -0.056, 0.010), "defogger", "Window Defogger", "",
		func(): state.defogger_on = not state.defogger_on; state.emit_signal("state_changed", "defogger"),
		func(): return state.defogger_on,
		func(): return "ACTIVE" if state.defogger_on else "OFF"
	)


# ==============================================================================
# 3. CENTER CONSOLE, DUAL-GRIP YOKE, PROPULSION & THRUST PANELS
# ==============================================================================
func _build_center_console_and_yoke() -> void:
	var root := Node3D.new()
	root.name = "CenterConsole"
	root.position = Vector3(0.0, -0.44, -0.96)
	root.rotation_degrees = Vector3(-24.0, 0.0, 0.0)
	add_child(root)

	# Main angled desk slab
	_add_box(root, Vector3(0.0, -0.02, -0.10), Vector3(0.84, 0.34, 0.22), _mat_panel)
	# Heavy steel pedestal housing the steering column
	_add_box(root, Vector3(0.0, -0.16, 0.06), Vector3(0.24, 0.30, 0.24), _mat_canopy)

	# Curved industrial hydraulic pipes under console
	for py in [-0.21, -0.26]:
		var pipe := _add_cylinder(root, Vector3(-0.28, py, 0.04), 0.018, 0.56, _mat_dark_iron)
		pipe.rotation_degrees = Vector3(0.0, 0.0, 90.0)
		var pipe_r := _add_cylinder(root, Vector3(0.28, py, 0.04), 0.018, 0.56, _mat_dark_iron)
		pipe_r.rotation_degrees = Vector3(0.0, 0.0, 90.0)

	# Rubber accordion boot at base of yoke
	for i in range(4):
		var r_boot: float = lerpf(0.072, 0.042, float(i) / 3.0)
		_add_cylinder(root, Vector3(0.0, -0.005 + float(i) * 0.022, 0.075), r_boot, 0.020, _mat_rubber)

	# Animated Dual-Grip Pilot Yoke
	yoke_pivot = Node3D.new()
	yoke_pivot.name = "PilotYokePivot"
	yoke_pivot.position = Vector3(0.0, 0.065, 0.075)
	root.add_child(yoke_pivot)

	# Central yoke hub & crossbar
	_add_box(yoke_pivot, Vector3(0.0, 0.02, 0.0), Vector3(0.095, 0.085, 0.085), _mat_dark_iron)
	_add_box(yoke_pivot, Vector3(0.0, -0.01, 0.0), Vector3(0.32, 0.036, 0.036), _mat_dark_iron)
	# Left & Right curved ergonomic grip horns
	for sx in [-1.0, 1.0]:
		var grip := _add_cylinder(yoke_pivot, Vector3(sx * 0.145, 0.085, 0.0), 0.026, 0.19, _mat_rubber)
		grip.rotation_degrees = Vector3(12.0, 0.0, -sx * 14.0)
		_add_box(yoke_pivot, Vector3(sx * 0.125, 0.165, 0.015), Vector3(0.055, 0.040, 0.046), _mat_dark_iron)

	# Interactive Thumb Buttons right on the yoke horns!
	_add_push_button(yoke_pivot, Vector3(-0.118, 0.168, 0.042), "yoke_ping", "Yoke Sonar Ping", "P",
		Color(0.25, 0.85, 0.45),
		func(): state.request_sonar_ping()
	)
	_add_push_button(yoke_pivot, Vector3(0.118, 0.168, 0.042), "yoke_snap", "Yoke Photo Capture", "F",
		Color(0.95, 0.72, 0.22),
		func(): state.request_photo_snap()
	)

	# PROPULSION Sub-Panel (Left of Yoke)
	_add_box(root, Vector3(-0.27, 0.02, 0.012), Vector3(0.22, 0.18, 0.018), _mat_canopy)
	_add_tape(root, Vector3(-0.27, -0.02, 0.024), Vector2(0.15, 0.032), "res://assets/textures/cockpit/tape_propulsion.png")

	_add_toggle_switch(root, Vector3(-0.33, 0.055, 0.024), "thrusters", "Main Thrusters", "",
		func(): state.thrusters_enabled = not state.thrusters_enabled; state.emit_signal("state_changed", "prop"),
		func(): return state.thrusters_enabled,
		func(): return "ENGAGED" if state.thrusters_enabled else "OFF"
	)
	_add_toggle_switch(root, Vector3(-0.27, 0.055, 0.024), "overdrive", "Overdrive Boost", "Shift",
		func(): state.overdrive_enabled = not state.overdrive_enabled; state.emit_signal("state_changed", "prop"),
		func(): return state.overdrive_enabled,
		func(): return "ACTIVE" if state.overdrive_enabled else "NORMAL"
	)
	_add_toggle_switch(root, Vector3(-0.21, 0.055, 0.024), "brake_hold", "Station Keeping Brake", "",
		func(): state.brake_hold = not state.brake_hold; state.emit_signal("state_changed", "prop"),
		func(): return state.brake_hold,
		func(): return "LOCKED" if state.brake_hold else "FREE"
	)

	# THRUST Sub-Panel (Right of Yoke)
	_add_box(root, Vector3(0.27, 0.02, 0.012), Vector3(0.22, 0.18, 0.018), _mat_canopy)
	_add_tape(root, Vector3(0.27, -0.02, 0.024), Vector2(0.14, 0.032), "res://assets/textures/cockpit/tape_thrust.png")

	_add_toggle_switch(root, Vector3(0.21, 0.055, 0.024), "strafe", "Lateral Strafe Mode", "",
		func(): state.strafe_enabled = not state.strafe_enabled; state.emit_signal("state_changed", "thrust"),
		func(): return state.strafe_enabled,
		func(): return "STRAFE" if state.strafe_enabled else "YAW TURN"
	)
	_add_toggle_switch(root, Vector3(0.27, 0.055, 0.024), "precision", "Precision Cave Mode", "",
		func(): state.precision_mode = not state.precision_mode; state.emit_signal("state_changed", "thrust"),
		func(): return state.precision_mode,
		func(): return "FINE 40%" if state.precision_mode else "STANDARD"
	)
	_add_toggle_switch(root, Vector3(0.33, 0.055, 0.024), "hdg_hold", "Heading Stabilizer", "",
		func(): state.heading_hold = not state.heading_hold; state.emit_signal("state_changed", "thrust"),
		func(): return state.heading_hold,
		func(): return "LOCKED" if state.heading_hold else "FREE"
	)
	# Red All-Stop Emergency Button
	_add_push_button(root, Vector3(0.34, -0.055, 0.024), "all_stop", "Emergency All Stop", "Space",
		Color(0.95, 0.16, 0.12),
		func(): state.trigger_all_stop()
	)


# ==============================================================================
# 4. LEFT-CENTER CONSOLE: LIVE CRT CAMERA MONITOR + 4 VIEW BUTTONS + SNAP
# ==============================================================================
func _build_left_crt_console() -> void:
	var root := Node3D.new()
	root.name = "LeftCrtConsole"
	root.position = Vector3(-0.62, -0.43, -0.80)
	root.rotation_degrees = Vector3(-24.0, 32.0, 0.0)
	add_child(root)

	# Angled console bay
	_add_box(root, Vector3(0.0, -0.02, -0.10), Vector3(0.52, 0.34, 0.22), _mat_panel)
	# Recessed CRT bezel frame
	_add_box(root, Vector3(-0.055, 0.015, 0.012), Vector3(0.32, 0.24, 0.036), _mat_dark_iron)

	# Live CRT Screen Surface
	crt_material = ShaderMaterial.new()
	crt_material.shader = load("res://shaders/crt_monitor.gdshader") as Shader

	var screen_mesh := MeshInstance3D.new()
	screen_mesh.name = "CrtScreenMesh"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.275, 0.205)
	screen_mesh.mesh = quad
	screen_mesh.position = Vector3(-0.055, 0.015, 0.032)
	screen_mesh.material_override = crt_material
	root.add_child(screen_mesh)

	# Click CRT screen directly to zoom pilot head in/out for inspection!
	_add_screen_focus_zone(root, Vector3(-0.055, 0.015, 0.034), Vector3(0.27, 0.20, 0.02),
		"crt_focus", "CRT Camera Monitor", "V",
		func(): if on_focus_requested.is_valid(): on_focus_requested.call("crt")
	)

	_add_tape(root, Vector3(-0.055, -0.118, 0.016), Vector2(0.16, 0.028), "res://assets/textures/cockpit/tape_cameras.png")

	# 4 Switchable Exterior Camera View Buttons + Status LEDs right beside CRT
	var cam_labels: Array[String] = ["CAM 1: Bow Forward", "CAM 2: Belly Seafloor", "CAM 3: Stern Rear", "CAM 4: Mast Zoom"]
	for i in range(4):
		var by: float = 0.095 - float(i) * 0.048
		var idx: int = i
		var btn_inter := _add_push_button(root, Vector3(0.145, by, 0.020), "cam_%d" % i, cam_labels[i], str(i + 1),
			Color(0.22, 0.85, 0.52),
			func(): state.set_camera(idx)
		)
		var led_mat := _add_warning_lamp(root, Vector3(0.190, by, 0.016), 0.009)
		btn_inter.set_led(led_mat, Color(0.25, 1.0, 0.48), Color(0.06, 0.12, 0.08))
		btn_inter.get_value = func(): return state.active_camera == idx
		btn_inter.get_status_text = func(): return "ACTIVE" if state.active_camera == idx else "SELECT"

	# Below-CRT Bezel Controls: Photo Snap [F] & Display Mode [M]
	_add_push_button(root, Vector3(0.145, -0.100, 0.020), "crt_snap", "Capture Evidence Photo", "F",
		Color(1.0, 0.68, 0.18),
		func(): state.request_photo_snap()
	)
	var mode_btn := _add_push_button(root, Vector3(0.195, -0.100, 0.020), "crt_mode", "Cycle CRT Display Mode", "M",
		Color(0.35, 0.80, 1.0),
		func(): state.cycle_crt_mode()
	)
	mode_btn.get_status_text = func(): return SubmarineState.CRT_MODE_NAMES[state.crt_display_mode]


# ==============================================================================
# 5. FAR-LEFT WING: BALLAST LEVER & DIVE TRIM SWITCHES
# ==============================================================================
func _build_far_left_ballast_wing() -> void:
	var root := Node3D.new()
	root.name = "FarLeftBallastWing"
	root.position = Vector3(-1.02, -0.47, -0.42)
	root.rotation_degrees = Vector3(-22.0, 62.0, 0.0)
	add_child(root)

	_add_box(root, Vector3(0.0, -0.02, -0.09), Vector3(0.46, 0.34, 0.20), _mat_panel)
	_add_tape(root, Vector3(-0.08, 0.115, 0.014), Vector2(0.15, 0.030), "res://assets/textures/cockpit/tape_ballast.png")

	# Heavy Mechanical Ballast Dive/Ascend Lever
	_add_mechanical_lever(root, Vector3(-0.08, -0.01, 0.015), "ballast_lever", "Ballast Dive / Ascend", "Q/E",
		func(dy: float):
			state.ballast_lever = clampf(state.ballast_lever + dy * 1.4, -1.0, 1.0)
			state.depth_hold = false
			state.emit_signal("state_changed", "ballast"),
		func(): return (state.ballast_lever + 1.0) * 0.5,
		func():
			if absf(state.ballast_lever) < 0.08:
				return "NEUTRAL"
			return ("ASCEND %d%%" % roundi(state.ballast_lever * 100.0)) if state.ballast_lever > 0.0 else ("DIVE %d%%" % roundi(-state.ballast_lever * 100.0))
	)

	# 4 Trim & Dive Mode Toggles
	_add_toggle_switch(root, Vector3(0.085, 0.065, 0.016), "depth_hold", "Auto Depth-Hold", "",
		func(): state.depth_hold = not state.depth_hold; state.ballast_lever = 0.0; state.emit_signal("state_changed", "ballast"),
		func(): return state.depth_hold,
		func(): return "HOLDING" if state.depth_hold else "MANUAL"
	)
	_add_toggle_switch(root, Vector3(0.160, 0.065, 0.016), "auto_level", "Pitch/Roll Stabilizer", "",
		func(): state.auto_level = not state.auto_level; state.emit_signal("state_changed", "trim"),
		func(): return state.auto_level,
		func(): return "ON" if state.auto_level else "OFF"
	)
	_add_toggle_switch(root, Vector3(0.085, -0.055, 0.016), "silent_run", "Silent Running Mode", "",
		func():
			state.silent_running = not state.silent_running
			if state.silent_running and state.sonar_mode == 2:
				state.sonar_mode = 1
			state.emit_signal("state_changed", "silent")
			state.emit_signal("status_toast", "SILENT RUNNING ENGAGED" if state.silent_running else "SILENT RUNNING OFF"),
		func(): return state.silent_running,
		func(): return "STEALTH" if state.silent_running else "NORMAL"
	)
	_add_toggle_switch(root, Vector3(0.160, -0.055, 0.016), "emerg_blow", "Emergency Ballast Blow", "",
		func():
			state.emergency_blow = not state.emergency_blow
			state.emit_signal("state_changed", "emergency")
			if state.emergency_blow:
				state.emit_signal("status_toast", "EMERGENCY BALLAST BLOW — SURFACING!"),
		func(): return state.emergency_blow,
		func(): return "BLOWING!" if state.emergency_blow else "SAFE"
	)


# ==============================================================================
# 6. RIGHT-CENTER CONSOLE: LIVE GREEN PHOSPHOR SONAR SCOPE + 3 KNOBS
# ==============================================================================
func _build_right_sonar_console() -> void:
	var root := Node3D.new()
	root.name = "RightSonarConsole"
	root.position = Vector3(0.62, -0.43, -0.80)
	root.rotation_degrees = Vector3(-24.0, -32.0, 0.0)
	add_child(root)

	_add_box(root, Vector3(0.0, -0.02, -0.10), Vector3(0.52, 0.34, 0.22), _mat_panel)

	# Heavy circular sonar shroud bezel
	var bezel := _add_cylinder(root, Vector3(-0.045, 0.010, 0.014), 0.132, 0.030, _mat_dark_iron)
	bezel.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	# Live Circular Phosphor Sonar Display
	sonar_material = ShaderMaterial.new()
	sonar_material.shader = load("res://shaders/sonar_scope.gdshader") as Shader

	var scope_mesh := MeshInstance3D.new()
	scope_mesh.name = "SonarScopeMesh"
	var quad := QuadMesh.new()
	quad.size = Vector2(0.245, 0.245)
	scope_mesh.mesh = quad
	scope_mesh.position = Vector3(-0.045, 0.010, 0.032)
	scope_mesh.material_override = sonar_material
	root.add_child(scope_mesh)

	_add_screen_focus_zone(root, Vector3(-0.045, 0.010, 0.035), Vector3(0.24, 0.24, 0.02),
		"sonar_focus", "Active/Passive Sonar Scope", "V",
		func(): if on_focus_requested.is_valid(): on_focus_requested.call("sonar")
	)

	_add_tape(root, Vector3(-0.045, -0.135, 0.014), Vector2(0.13, 0.026), "res://assets/textures/cockpit/tape_sonar.png")

	# 3 Knurled Rotary Knobs beside Sonar Scope
	_add_rotary_knob(root, Vector3(0.155, 0.088, 0.020), "sonar_range", "Sonar Scan Range", "",
		func(step: int):
			state.sonar_range_idx = (state.sonar_range_idx + step + SubmarineState.SONAR_RANGES.size()) % SubmarineState.SONAR_RANGES.size()
			state.emit_signal("state_changed", "sonar_range"),
		func(): return float(state.sonar_range_idx) / float(SubmarineState.SONAR_RANGES.size() - 1),
		func(): return "%dm" % int(state.get_sonar_range())
	)
	_add_rotary_knob(root, Vector3(0.155, 0.008, 0.020), "sonar_mode", "Sonar Mode", "",
		func(step: int):
			state.sonar_mode = (state.sonar_mode + step + SubmarineState.SONAR_MODE_NAMES.size()) % SubmarineState.SONAR_MODE_NAMES.size()
			state.emit_signal("state_changed", "sonar_mode"),
		func(): return float(state.sonar_mode) / float(SubmarineState.SONAR_MODE_NAMES.size() - 1),
		func(): return SubmarineState.SONAR_MODE_NAMES[state.sonar_mode]
	)
	_add_rotary_knob(root, Vector3(0.155, -0.072, 0.020), "sonar_ping_knob", "Sonar Ping / Sweep Speed", "P",
		func(step: int):
			if step == 0:
				state.request_sonar_ping()
			else:
				state.sonar_sweep_speed = clampf(state.sonar_sweep_speed + float(step) * 0.25, 0.5, 2.25)
				state.emit_signal("state_changed", "sonar_speed"),
		func(): return (state.sonar_sweep_speed - 0.5) / 1.75,
		func(): return "CLICK=PING | %.2fx" % state.sonar_sweep_speed,
		true # click fires ping instead of stepping!
	)


# ==============================================================================
# 7. FAR-RIGHT WING: MAIN THROTTLE LEVER + SONAR GAIN & AUDIO KNOBS
# ==============================================================================
func _build_far_right_throttle_wing() -> void:
	var root := Node3D.new()
	root.name = "FarRightThrottleWing"
	root.position = Vector3(1.02, -0.47, -0.42)
	root.rotation_degrees = Vector3(-22.0, -62.0, 0.0)
	add_child(root)

	_add_box(root, Vector3(0.0, -0.02, -0.09), Vector3(0.46, 0.34, 0.20), _mat_panel)
	_add_tape(root, Vector3(-0.07, 0.115, 0.014), Vector2(0.15, 0.030), "res://assets/textures/cockpit/tape_throttle.png")

	# Heavy Mechanical Forward/Reverse Main Throttle Lever
	_add_mechanical_lever(root, Vector3(-0.07, -0.01, 0.015), "throttle_lever", "Main Propulsion Throttle", "W/S",
		func(dy: float):
			state.throttle_lever = clampf(state.throttle_lever + dy * 1.4, -0.5, 1.0)
			state.emit_signal("state_changed", "throttle"),
		func(): return (state.throttle_lever + 0.5) / 1.5,
		func():
			if absf(state.throttle_lever) < 0.05:
				return "STOP"
			return ("AHEAD %d%%" % roundi(state.throttle_lever * 100.0)) if state.throttle_lever > 0.0 else ("ASTERN %d%%" % roundi(-state.throttle_lever * 100.0))
	)

	# 2 Right-Wing Knurled Knobs (Sonar Gain & Hydrophone Audio Level)
	_add_rotary_knob(root, Vector3(0.115, 0.055, 0.020), "sonar_gain", "Sonar Gain Sensitivity", "",
		func(step: int):
			state.sonar_gain = clampf(state.sonar_gain + float(step) * 0.12, 0.1, 1.0)
			state.emit_signal("state_changed", "sonar_gain"),
		func(): return state.sonar_gain,
		func(): return "%d%%" % roundi(state.sonar_gain * 100.0)
	)
	_add_rotary_knob(root, Vector3(0.115, -0.055, 0.020), "audio_gain", "Hydrophone / Cabin Audio", "",
		func(step: int):
			state.audio_level = clampf(state.audio_level + float(step) * 0.12, 0.0, 1.0)
			state.emit_signal("state_changed", "audio"),
		func(): return state.audio_level,
		func(): return "%d%%" % roundi(state.audio_level * 100.0)
	)


# ==============================================================================
# 8. EXTERIOR FLOODLIGHTS (WITH SUBTLE VOLUMETRIC CONES) & INTERIOR LIGHTING
# ==============================================================================
func _build_exterior_floodlights() -> void:
	var lights_root := Node3D.new()
	lights_root.name = "ExteriorFloodlights"
	add_child(lights_root)

	# Visible lamp housings tucked right into the bottom corners of the forward viewport
	for side in [-1.0, 1.0]:
		var pos := Vector3(side * 0.48, -0.24, -1.44)
		var housing := _add_cylinder(lights_root, pos, 0.068, 0.12, _mat_dark_iron)
		housing.rotation_degrees = Vector3(90.0, 0.0, 0.0)

		var spot := SpotLight3D.new()
		spot.position = pos + Vector3(0.0, 0.0, -0.08)
		spot.rotation_degrees = Vector3(-6.0, -side * 5.0, 0.0)
		spot.light_color = Color(0.84, 0.94, 1.0)
		spot.light_energy = 11.5
		spot.spot_range = 105.0
		spot.spot_angle = 38.0
		spot.spot_attenuation = 1.15
		spot.shadow_enabled = false # Keeps laptop FPS smooth!
		lights_root.add_child(spot)

		var cone := _make_light_cone(pos + Vector3(0.0, 0.0, -0.08), Vector3(-6.0, -side * 5.0, 0.0))
		lights_root.add_child(cone)

		if side < 0.0:
			port_flood = spot
			port_cone = cone
		else:
			stbd_flood = spot
			stbd_cone = cone

	# Auxiliary upper long-range narrow inspection spotlight
	aux_spot = SpotLight3D.new()
	aux_spot.name = "AuxSpotLight"
	aux_spot.position = Vector3(0.0, 0.72, -1.45)
	aux_spot.rotation_degrees = Vector3(-4.0, 0.0, 0.0)
	aux_spot.light_color = Color(1.0, 0.96, 0.88)
	aux_spot.light_energy = 16.0
	aux_spot.spot_range = 180.0
	aux_spot.spot_angle = 19.0
	aux_spot.spot_attenuation = 1.05
	aux_spot.shadow_enabled = false
	aux_spot.visible = false
	lights_root.add_child(aux_spot)


func _make_light_cone(pos: Vector3, rot_deg: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = 0.06
	cone.bottom_radius = 1.95
	cone.height = 6.5
	cone.radial_segments = 16
	cone.cap_top = false
	cone.cap_bottom = false
	mi.mesh = cone

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(0.55, 0.78, 0.88, 0.055)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var aim_basis := Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), 0.0))
	mi.position = pos + aim_basis * Vector3(0.0, 0.0, -3.25)
	mi.rotation_degrees = Vector3(90.0 + rot_deg.x, rot_deg.y, 0.0)
	return mi


func _build_interior_lighting() -> void:
	cabin_light = OmniLight3D.new()
	cabin_light.name = "CabinMainLight"
	cabin_light.position = Vector3(0.0, 0.35, -0.35)
	cabin_light.light_color = Color(1.0, 0.84, 0.62)
	cabin_light.light_energy = 0.78
	cabin_light.omni_range = 3.2
	cabin_light.omni_attenuation = 1.4
	cabin_light.shadow_enabled = false
	add_child(cabin_light)

	gauge_light = OmniLight3D.new()
	gauge_light.name = "GaugeBacklight"
	gauge_light.position = Vector3(-0.08, 0.42, -0.92)
	gauge_light.light_color = Color(1.0, 0.88, 0.66)
	gauge_light.light_energy = 0.55
	gauge_light.omni_range = 1.45
	gauge_light.omni_attenuation = 1.6
	gauge_light.shadow_enabled = false
	add_child(gauge_light)


# ==============================================================================
# REUSABLE MODULAR COMPONENT BUILDERS
# ==============================================================================
func _add_analog_gauge(parent: Node3D, pos: Vector3, radius: float, dial_tex_path: String) -> Node3D:
	var holder := Node3D.new()
	holder.position = pos
	parent.add_child(holder)

	# Recessed metallic bezel ring
	var bezel := _add_cylinder(holder, Vector3(0.0, 0.0, 0.0), radius * 1.08, 0.026, _mat_dark_iron)
	bezel.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	# Printed dial face
	var face := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(radius * 1.92, radius * 1.92)
	face.mesh = quad
	face.position = Vector3(0.0, 0.0, 0.014)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_texture = load(dial_tex_path) as Texture2D
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	fmat.roughness = 0.75
	fmat.emission_enabled = true
	fmat.emission_texture = fmat.albedo_texture
	fmat.emission_energy_multiplier = 0.16
	face.material_override = fmat
	holder.add_child(face)

	# Physical rotating needle pivot
	var needle_pivot := Node3D.new()
	needle_pivot.position = Vector3(0.0, 0.0, 0.019)
	holder.add_child(needle_pivot)

	var needle_mat := StandardMaterial3D.new()
	needle_mat.albedo_color = Color(0.75, 0.14, 0.10)
	needle_mat.roughness = 0.4
	_add_box(needle_pivot, Vector3(0.0, radius * 0.34, 0.0), Vector3(radius * 0.07, radius * 0.76, 0.004), needle_mat)
	var cap := _add_cylinder(needle_pivot, Vector3.ZERO, radius * 0.11, 0.009, _mat_brass)
	cap.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	return needle_pivot


func _add_warning_lamp(parent: Node3D, pos: Vector3, radius: float) -> StandardMaterial3D:
	var bezel := _add_cylinder(parent, pos, radius * 1.3, 0.010, _mat_dark_iron)
	bezel.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	var lamp := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 10
	sph.rings = 6
	lamp.mesh = sph
	lamp.position = pos + Vector3(0.0, 0.0, 0.004)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.10, 0.08)
	mat.roughness = 0.25
	lamp.material_override = mat
	parent.add_child(lamp)
	return mat


func _add_toggle_switch(
	parent: Node3D,
	pos: Vector3,
	id: String,
	title: String,
	shortcut: String,
	on_click: Callable,
	get_val: Callable,
	get_txt: Callable
) -> CockpitInteractable:
	var area := _make_interactable(parent, pos, Vector3(0.044, 0.056, 0.045), id, title, shortcut, CockpitInteractable.ControlKind.TOGGLE)
	area.on_activate = on_click
	area.get_value = get_val
	area.get_status_text = get_txt

	var nut := _add_cylinder(area, Vector3.ZERO, 0.011, 0.010, _mat_brass)
	nut.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	var pivot := Node3D.new()
	area.add_child(pivot)
	var bat_mat := _mat_chrome.duplicate() as StandardMaterial3D
	var bat := _add_cylinder(pivot, Vector3(0.0, 0.0, 0.018), 0.0045, 0.032, bat_mat)
	bat.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	var led_mat := _add_warning_lamp(area, Vector3(0.0, 0.024, 0.002), 0.0055)
	area.setup_visuals(pivot, [bat], 0, 28.0, -28.0)
	area.set_led(led_mat, Color(0.28, 1.0, 0.48), Color(0.09, 0.10, 0.09))
	return area


func _add_red_rocker(
	parent: Node3D,
	pos: Vector3,
	id: String,
	title: String,
	shortcut: String,
	on_click: Callable,
	get_val: Callable,
	get_txt: Callable
) -> CockpitInteractable:
	var area := _make_interactable(parent, pos, Vector3(0.048, 0.072, 0.048), id, title, shortcut, CockpitInteractable.ControlKind.ROCKER_CYCLE)
	area.on_activate = on_click
	area.get_value = get_val
	area.get_status_text = get_txt

	_add_box(area, Vector3(0.0, 0.0, -0.002), Vector3(0.038, 0.058, 0.014), _mat_dark_iron)
	var pivot := Node3D.new()
	area.add_child(pivot)
	var rmat := _mat_red_switch.duplicate() as StandardMaterial3D
	var rocker := _add_box(pivot, Vector3(0.0, 0.0, 0.012), Vector3(0.028, 0.046, 0.018), rmat)
	area.setup_visuals(pivot, [rocker], 0, 18.0, -18.0)
	return area


func _add_push_button(
	parent: Node3D,
	pos: Vector3,
	id: String,
	title: String,
	shortcut: String,
	cap_col: Color,
	on_click: Callable
) -> CockpitInteractable:
	var area := _make_interactable(parent, pos, Vector3(0.042, 0.042, 0.040), id, title, shortcut, CockpitInteractable.ControlKind.PUSH_BUTTON)
	area.on_activate = on_click

	_add_box(area, Vector3(0.0, 0.0, -0.002), Vector3(0.030, 0.030, 0.012), _mat_dark_iron)
	var cap_mat := StandardMaterial3D.new()
	cap_mat.albedo_color = cap_col.darkened(0.25)
	cap_mat.roughness = 0.42
	cap_mat.metallic = 0.15
	var cap := _add_box(area, Vector3(0.0, 0.0, 0.010), Vector3(0.022, 0.022, 0.014), cap_mat)
	area.setup_visuals(cap, [cap])
	return area


func _add_rotary_knob(
	parent: Node3D,
	pos: Vector3,
	id: String,
	title: String,
	shortcut: String,
	on_step: Callable,
	get_val: Callable,
	get_txt: Callable,
	click_fires_zero: bool = false
) -> CockpitInteractable:
	var area := _make_interactable(parent, pos, Vector3(0.068, 0.068, 0.055), id, title, shortcut, CockpitInteractable.ControlKind.ROTARY_KNOB)
	area.on_step = on_step
	area.on_activate = func(): on_step.call(0 if click_fires_zero else 1)
	area.on_drag = func(dy: float):
		if absf(dy) > 0.04:
			on_step.call(1 if dy > 0.0 else -1)
	area.get_value = get_val
	area.get_status_text = get_txt

	var base := _add_cylinder(area, Vector3(0.0, 0.0, -0.002), 0.028, 0.010, _mat_brass)
	base.rotation_degrees = Vector3(90.0, 0.0, 0.0)

	var pivot := Node3D.new()
	area.add_child(pivot)
	var kmat := _mat_dark_iron.duplicate() as StandardMaterial3D
	var knob := _add_cylinder(pivot, Vector3(0.0, 0.0, 0.014), 0.022, 0.024, kmat)
	knob.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	# Crisp white indicator pointer bar on knob face
	var ptr_mat := StandardMaterial3D.new()
	ptr_mat.albedo_color = Color(0.90, 0.88, 0.78)
	ptr_mat.roughness = 0.5
	_add_box(pivot, Vector3(0.0, 0.010, 0.027), Vector3(0.004, 0.018, 0.004), ptr_mat)

	area.setup_visuals(pivot, [knob], 2, 130.0, -130.0)
	return area


func _add_mechanical_lever(
	parent: Node3D,
	pos: Vector3,
	id: String,
	title: String,
	shortcut: String,
	on_drag: Callable,
	get_val: Callable,
	get_txt: Callable
) -> CockpitInteractable:
	var area := _make_interactable(parent, pos, Vector3(0.11, 0.18, 0.14), id, title, shortcut, CockpitInteractable.ControlKind.LEVER)
	area.on_drag = on_drag
	area.on_activate = func(): on_drag.call(0.25)
	area.get_value = get_val
	area.get_status_text = get_txt

	# Slotted guide quadrant housing
	_add_box(area, Vector3(0.0, 0.0, 0.0), Vector3(0.072, 0.165, 0.024), _mat_dark_iron)
	_add_box(area, Vector3(0.0, 0.0, 0.012), Vector3(0.018, 0.135, 0.006), _mat_rubber)

	var pivot := Node3D.new()
	pivot.position = Vector3(0.0, 0.0, 0.005)
	area.add_child(pivot)
	var arm_mat := _mat_chrome.duplicate() as StandardMaterial3D
	var arm := _add_box(pivot, Vector3(0.0, 0.0, 0.055), Vector3(0.012, 0.016, 0.11), arm_mat)
	var grip_mat := _mat_rubber.duplicate() as StandardMaterial3D
	var grip := _add_cylinder(pivot, Vector3(0.0, 0.0, 0.112), 0.018, 0.088, grip_mat)
	grip.rotation_degrees = Vector3(0.0, 0.0, 90.0)

	area.setup_visuals(pivot, [arm, grip], 0, 38.0, -38.0)
	return area


func _add_screen_focus_zone(
	parent: Node3D,
	pos: Vector3,
	box_size: Vector3,
	id: String,
	title: String,
	shortcut: String,
	on_click: Callable
) -> CockpitInteractable:
	var area := _make_interactable(parent, pos, box_size, id, title, shortcut, CockpitInteractable.ControlKind.SCREEN_FOCUS)
	area.on_activate = on_click
	return area


func _make_interactable(
	parent: Node3D,
	pos: Vector3,
	box_size: Vector3,
	id: String,
	title: String,
	shortcut: String,
	kind: CockpitInteractable.ControlKind
) -> CockpitInteractable:
	var area := CockpitInteractable.new()
	area.name = "Ctrl_" + id
	area.position = pos
	area.collision_layer = INTERACT_LAYER
	area.collision_mask = 0
	area.control_id = id
	area.display_name = title
	area.shortcut_hint = shortcut
	area.kind = kind

	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	cs.shape = shape
	area.add_child(cs)
	parent.add_child(area)
	return area


func _add_tape(parent: Node3D, pos: Vector3, size: Vector2, tex_path: String) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = size
	mi.mesh = quad
	mi.position = pos
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(tex_path) as Texture2D
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.roughness = 0.88
	mi.material_override = mat
	parent.add_child(mi)


func _add_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, pos: Vector3, radius: float, height: float, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = radius
	cm.bottom_radius = radius
	cm.height = height
	cm.radial_segments = 14
	mi.mesh = cm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi


func _add_rivet(parent: Node3D, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.0085
	sph.height = 0.012
	sph.radial_segments = 6
	sph.rings = 4
	mi.mesh = sph
	mi.position = pos
	mi.material_override = _mat_dark_iron
	parent.add_child(mi)

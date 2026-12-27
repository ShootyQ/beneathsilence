class_name ResearchShip
extends Node3D

## Controllable third-person oceanographic research vessel with 6-point Gerstner buoyancy,
## weighty maritime propulsion, bow spray particles, and dusk/night maritime lighting.
##
## Model alignment notes for res://the_savvy_research.glb:
##   Raw bounds: X [-18.13, +18.13] (length 36.26 m, bow at -X, stern A-frame at +X),
##               Y [-6.00, +6.00] (keel -6.0, aft deck -0.7, bridge roof +6.0),
##               Z [-4.15, +4.15] (beam 8.29 m).
##   Rotated -90 deg around Y inside ModelPivot so bow faces -Z (Godot forward).

@export var ocean_path: NodePath

@export_group("Hull & Buoyancy")
## Raises or lowers the ship mesh relative to mean sea level (default puts waterline near model Y = -2.65).
@export_range(0.5, 5.0, 0.05) var waterline_offset: float = 2.65:
	set(value):
		waterline_offset = value
		if _model_pivot != null:
			_model_pivot.position.y = waterline_offset

@export var heave_stiffness: float = 3.2
@export var heave_damping: float = 2.4
@export var pitch_stiffness: float = 2.8
@export var pitch_damping: float = 2.5
@export var roll_stiffness: float = 2.4
@export var roll_damping: float = 2.0
@export var max_pitch_deg: float = 15.0
@export var max_roll_deg: float = 17.0

@export_group("Propulsion & Rudder")
@export var max_ahead_speed: float = 8.2       # ~16 knots
@export var max_astern_speed: float = 3.2
@export var throttle_rate: float = 0.55
@export var accel_response: float = 0.75
@export var max_turn_rate_rad: float = 0.42
@export var rudder_response: float = 2.2
@export var world_soft_radius: float = 1400.0

var controls_enabled: bool = true
var throttle: float = 0.0
var rudder: float = 0.0
var forward_speed: float = 0.0
var heading_rad: float = 0.0

var _ocean: OceanSystem
var _model_pivot: Node3D
var _nav_lights: Array[Light3D] = []
var _deck_lights: Array[Light3D] = []
var _bow_spray_port: GPUParticles3D
var _bow_spray_stbd: GPUParticles3D

var _heave: float = 0.0
var _heave_vel: float = 0.0
var _pitch: float = 0.0
var _pitch_vel: float = 0.0
var _roll: float = 0.0
var _roll_vel: float = 0.0
var _prev_bow_clearance: float = 0.0

# Six hydrodynamic buoyancy sample stations in ship local space (bow = -Z, stern = +Z)
const SAMPLE_BOW := Vector3(0.0, 0.0, -14.5)
const SAMPLE_STERN := Vector3(0.0, 0.0, 14.5)
const SAMPLE_PORT_FORE := Vector3(-3.4, 0.0, -6.0)
const SAMPLE_STBD_FORE := Vector3(3.4, 0.0, -6.0)
const SAMPLE_PORT_AFT := Vector3(-3.7, 0.0, 6.5)
const SAMPLE_STBD_AFT := Vector3(3.7, 0.0, 6.5)


func _ready() -> void:
	_model_pivot = get_node_or_null("ModelPivot") as Node3D
	if _model_pivot != null:
		_model_pivot.position.y = waterline_offset

	if not ocean_path.is_empty():
		_ocean = get_node_or_null(ocean_path) as OceanSystem

	heading_rad = rotation.y
	_setup_maritime_lights()
	_setup_bow_spray()


func set_ocean(ocean_node: OceanSystem) -> void:
	_ocean = ocean_node


func set_controls_enabled(enabled: bool) -> void:
	controls_enabled = enabled


func get_forward_speed() -> float:
	return forward_speed


func get_speed_knots() -> float:
	return forward_speed * 1.94384


func get_heading_degrees() -> float:
	return fposmod(-rad_to_deg(heading_rad), 360.0)


func set_night_lights_factor(factor: float) -> void:
	var f: float = clampf(factor, 0.0, 1.0)
	for l in _nav_lights:
		var e: float = lerpf(0.0, 3.2, f)
		l.light_energy = e
		l.visible = e > 0.05
	for l in _deck_lights:
		var e: float = lerpf(0.0, 5.5, f)
		l.light_energy = e
		l.visible = e > 0.05


func _physics_process(delta: float) -> void:
	_handle_controls(delta)
	_update_navigation(delta)
	_update_buoyancy(delta)
	_update_bow_spray(delta)


func _handle_controls(delta: float) -> void:
	if not controls_enabled:
		throttle = lerpf(throttle, 0.0, clampf(delta * 2.5, 0.0, 1.0))
		rudder = lerpf(rudder, 0.0, clampf(delta * 3.0, 0.0, 1.0))
		return

	var throttle_input: float = 0.0
	if Input.is_action_pressed("ship_forward"):
		throttle_input += 1.0
	if Input.is_action_pressed("ship_backward"):
		throttle_input -= 1.0

	if Input.is_action_just_pressed("ship_stop"):
		throttle = 0.0
	elif absf(throttle_input) > 0.01:
		throttle = clampf(throttle + throttle_input * throttle_rate * delta, -0.45, 1.0)

	var steer_input: float = 0.0
	if Input.is_action_pressed("ship_left"):
		steer_input += 1.0
	if Input.is_action_pressed("ship_right"):
		steer_input -= 1.0

	rudder = lerpf(rudder, steer_input, clampf(rudder_response * delta, 0.0, 1.0))


func _update_navigation(delta: float) -> void:
	var target_speed: float = throttle * (max_ahead_speed if throttle >= 0.0 else max_astern_speed)
	forward_speed = lerpf(forward_speed, target_speed, clampf(accel_response * delta, 0.0, 1.0))

	# Rudder turns faster underway; mild bow-thruster authority remains at zero speed
	var speed_ratio: float = clampf(absf(forward_speed) / max_ahead_speed, 0.0, 1.0)
	var turn_authority: float = lerpf(0.28, 1.0, speed_ratio)
	var steer_sign: float = -1.0 if forward_speed < -0.25 else 1.0
	heading_rad += rudder * max_turn_rate_rad * turn_authority * steer_sign * delta

	var forward_dir := Vector3(-sin(heading_rad), 0.0, -cos(heading_rad))
	global_position += forward_dir * forward_speed * delta

	# Gentle boundary turn-in so the compact test world never feels like hitting an invisible wall
	var radial := Vector2(global_position.x, global_position.z)
	if radial.length() > world_soft_radius:
		var clamped: Vector2 = radial.normalized() * world_soft_radius
		global_position.x = clamped.x
		global_position.z = clamped.y


func _update_buoyancy(delta: float) -> void:
	if _ocean == null:
		rotation = Vector3(0.0, heading_rad, 0.0)
		return

	var yaw_basis := Basis(Vector3.UP, heading_rad)
	var center := Vector3(global_position.x, 0.0, global_position.z)

	var h_bow: float = _sample_station(center, yaw_basis, SAMPLE_BOW)
	var h_stern: float = _sample_station(center, yaw_basis, SAMPLE_STERN)
	var h_pf: float = _sample_station(center, yaw_basis, SAMPLE_PORT_FORE)
	var h_sf: float = _sample_station(center, yaw_basis, SAMPLE_STBD_FORE)
	var h_pa: float = _sample_station(center, yaw_basis, SAMPLE_PORT_AFT)
	var h_sa: float = _sample_station(center, yaw_basis, SAMPLE_STBD_AFT)

	var target_heave: float = (h_bow + h_stern + h_pf + h_sf + h_pa + h_sa) / 6.0

	# Pitch positive = bow up (+X rotation lifts -Z bow in Godot right-handed coords)
	var wave_pitch: float = atan2(h_bow - h_stern, 29.0) * 0.88
	var speed_trim: float = clampf(forward_speed / max_ahead_speed, -0.3, 1.0) * deg_to_rad(1.4)
	var max_p: float = deg_to_rad(max_pitch_deg)
	var target_pitch: float = clampf(wave_pitch + speed_trim, -max_p, max_p)

	# Roll positive = starboard down / port up (-Z axis rotation)
	var port_avg: float = (h_pf + h_pa) * 0.5
	var stbd_avg: float = (h_sf + h_sa) * 0.5
	var wave_roll: float = atan2(stbd_avg - port_avg, 7.1) * 0.78
	var turn_heel: float = -rudder * clampf(forward_speed / max_ahead_speed, 0.0, 1.0) * deg_to_rad(3.2)
	var max_r: float = deg_to_rad(max_roll_deg)
	var target_roll: float = clampf(wave_roll + turn_heel, -max_r, max_r)

	# Second-order damped spring integration gives realistic heavy-hull inertia
	var dt: float = minf(delta, 0.05)

	var heave_acc: float = (target_heave - _heave) * heave_stiffness - _heave_vel * heave_damping
	_heave_vel += heave_acc * dt
	_heave += _heave_vel * dt

	var pitch_acc: float = (target_pitch - _pitch) * pitch_stiffness - _pitch_vel * pitch_damping
	_pitch_vel += pitch_acc * dt
	_pitch += _pitch_vel * dt

	var roll_acc: float = (target_roll - _roll) * roll_stiffness - _roll_vel * roll_damping
	_roll_vel += roll_acc * dt
	_roll += _roll_vel * dt

	global_position.y = _heave

	# Apply heading yaw first, then local pitch & roll cleanly via orthonormal Basis
	var final_basis := Basis(Vector3.UP, heading_rad)
	final_basis = final_basis.rotated(final_basis.x, _pitch)
	final_basis = final_basis.rotated(final_basis.z, _roll)
	global_transform.basis = final_basis.orthonormalized()


func _sample_station(center: Vector3, yaw_basis: Basis, local_offset: Vector3) -> float:
	var wp: Vector3 = center + yaw_basis * local_offset
	return _ocean.get_wave_height(wp)


func _setup_maritime_lights() -> void:
	if _model_pivot == null:
		return

	# Port (red) and Starboard (green) navigation lights on the bridge wings
	_add_nav_light("PortNavLight", Vector3(-3.9, 3.0, -5.2), Color(1.0, 0.14, 0.08), 16.0)
	_add_nav_light("StarboardNavLight", Vector3(3.9, 3.0, -5.2), Color(0.12, 1.0, 0.35), 16.0)
	_add_nav_light("MastheadLight", Vector3(0.0, 6.2, -3.5), Color(1.0, 0.96, 0.85), 24.0)

	# Warm bridge glow and aft research deck work lights (dramatic reflections on dusk/night ocean)
	_add_deck_light("BridgeGlow", Vector3(0.0, 3.2, -5.8), Color(1.0, 0.78, 0.45), 26.0)
	_add_deck_light("AftDeckFlood", Vector3(0.0, 3.6, 8.5), Color(1.0, 0.88, 0.70), 34.0)
	_add_deck_light("AFrameWorkLight", Vector3(0.0, 4.3, 15.8), Color(1.0, 0.86, 0.68), 30.0)


func _add_nav_light(node_name: String, local_pos: Vector3, col: Color, light_range: float) -> void:
	var light := OmniLight3D.new()
	light.name = node_name
	light.position = local_pos
	light.light_color = col
	light.light_energy = 0.5
	light.omni_range = light_range
	light.omni_attenuation = 1.6
	light.shadow_enabled = false
	_model_pivot.add_child(light)
	_nav_lights.append(light)

	# Small emissive lamp sphere so the navigation beacon itself is visible
	var bulb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.14
	sphere.height = 0.28
	bulb.mesh = sphere
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = col
	bulb.material_override = mat
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.add_child(bulb)


func _add_deck_light(node_name: String, local_pos: Vector3, col: Color, light_range: float) -> void:
	var light := OmniLight3D.new()
	light.name = node_name
	light.position = local_pos
	light.light_color = col
	light.light_energy = 0.0
	light.omni_range = light_range
	light.omni_attenuation = 1.4
	light.shadow_enabled = false
	_model_pivot.add_child(light)
	_deck_lights.append(light)


func _setup_bow_spray() -> void:
	_bow_spray_port = _create_spray_emitter("BowSprayPort", Vector3(-1.8, 0.6, -15.2), Vector3(-0.75, 0.72, 0.25))
	_bow_spray_stbd = _create_spray_emitter("BowSprayStarboard", Vector3(1.8, 0.6, -15.2), Vector3(0.75, 0.72, 0.25))


func _create_spray_emitter(node_name: String, local_pos: Vector3, dir: Vector3) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = node_name
	p.position = local_pos
	p.amount = 64
	p.lifetime = 1.35
	p.randomness = 0.35
	p.emitting = false
	p.visibility_aabb = AABB(Vector3(-24, -10, -24), Vector3(48, 24, 48))

	var proc := ParticleProcessMaterial.new()
	proc.direction = dir.normalized()
	proc.spread = 28.0
	proc.initial_velocity_min = 3.2
	proc.initial_velocity_max = 6.8
	proc.gravity = Vector3(0.0, -7.2, 0.0)
	proc.scale_min = 0.45
	proc.scale_max = 1.45
	proc.damping_min = 1.2
	proc.damping_max = 2.2
	proc.color = Color(0.92, 0.96, 0.99, 0.38)
	p.process_material = proc

	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)

	# Soft radial mist sprite created procedurally via GradientTexture2D
	var grad := Gradient.new()
	grad.colors = PackedColorArray([Color(1.0, 1.0, 1.0, 0.45), Color(1.0, 1.0, 1.0, 0.0)])
	var radial := GradientTexture2D.new()
	radial.gradient = grad
	radial.fill = GradientTexture2D.FILL_RADIAL
	radial.fill_from = Vector2(0.5, 0.5)
	radial.fill_to = Vector2(0.5, 0.0)
	radial.width = 64
	radial.height = 64

	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = radial
	mat.albedo_color = Color(0.90, 0.95, 0.98, 0.55)
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	quad.material = mat
	p.draw_pass_1 = quad

	add_child(p)
	return p


func _update_bow_spray(delta: float) -> void:
	if _bow_spray_port == null or _bow_spray_stbd == null:
		return

	var bow_world: Vector3 = global_transform * SAMPLE_BOW
	var wave_h: float = _ocean.get_wave_height(bow_world) if _ocean != null else 0.0
	var clearance: float = bow_world.y - wave_h
	var slam: float = maxf((_prev_bow_clearance - clearance) / maxf(delta, 0.008), 0.0)
	_prev_bow_clearance = clearance

	var speed_ratio: float = clampf(forward_speed / max_ahead_speed, 0.0, 1.0)
	var spray_intensity: float = clampf(speed_ratio * 0.85 + clampf(slam * 0.12, 0.0, 0.65) * speed_ratio, 0.0, 1.0)
	var active: bool = spray_intensity > 0.16

	_bow_spray_port.emitting = active
	_bow_spray_stbd.emitting = active
	_bow_spray_port.amount_ratio = spray_intensity
	_bow_spray_stbd.amount_ratio = spray_intensity

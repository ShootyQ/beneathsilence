class_name OceanOrbitCamera
extends Camera3D

## Smooth third-person orbital & preset camera for inspecting and sailing the research vessel.
## Left-drag or right-drag to orbit, scroll wheel to zoom, C to cycle cinematic camera angles.

@export var target_path: NodePath
@export var ocean_path: NodePath

@export var min_distance: float = 16.0
@export var max_distance: float = 185.0
@export var zoom_step: float = 6.5
@export var orbit_sensitivity: float = 0.0055
@export var follow_smooth: float = 5.5
@export var orbit_smooth: float = 9.0
@export var min_wave_clearance: float = 1.4

var _target: Node3D
var _ocean: OceanSystem

var _yaw: float = deg_to_rad(32.0)
var _pitch: float = deg_to_rad(14.0)
var _distance: float = 44.0

var _target_yaw: float = deg_to_rad(32.0)
var _target_pitch: float = deg_to_rad(14.0)
var _target_distance: float = 44.0

var _follow_anchor: Vector3 = Vector3.ZERO
var _dragging: bool = false
var _preset_idx: int = 0
var _initialized: bool = false
var controls_enabled: bool = true

# Curated camera presets relative to ship heading: [name, yaw_deg, pitch_deg, distance_m, height_offset]
const PRESETS: Array = [
	["Quarter Chase", 32.0, 14.0, 44.0, 4.2],
	["Low Waterline", 52.0, 3.8, 30.0, 2.2],
	["Bow Hero", 148.0, 11.0, 38.0, 3.8],
	["Aerial Overview", 24.0, 42.0, 115.0, 4.0],
]


func _ready() -> void:
	if not target_path.is_empty():
		_target = get_node_or_null(target_path) as Node3D
	if not ocean_path.is_empty():
		_ocean = get_node_or_null(ocean_path) as OceanSystem

	cull_mask &= ~CockpitBuilder.Lighting.INTERIOR
	fov = 56.0
	near = 0.35
	far = 5500.0
	_apply_preset(0, true)


func set_active(active: bool) -> void:
	controls_enabled = active
	current = active
	set_process(active)
	set_process_unhandled_input(active)
	if not active:
		_dragging = false


func set_target_and_ocean(target_node: Node3D, ocean_node: OceanSystem) -> void:
	_target = target_node
	_ocean = ocean_node
	if _target != null:
		_follow_anchor = _target.global_position
		_initialized = true


func get_current_preset_name() -> String:
	return PRESETS[_preset_idx][0]


func cycle_preset() -> String:
	_preset_idx = (_preset_idx + 1) % PRESETS.size()
	_apply_preset(_preset_idx, false)
	return get_current_preset_name()


func _apply_preset(idx: int, instant: bool) -> void:
	var p: Array = PRESETS[idx]
	var ship_yaw: float = _target.rotation.y if _target != null else 0.0
	_target_yaw = ship_yaw + deg_to_rad(float(p[1]))
	_target_pitch = deg_to_rad(float(p[2]))
	_target_distance = float(p[3])
	if instant:
		_yaw = _target_yaw
		_pitch = _target_pitch
		_distance = _target_distance


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_target_distance = clampf(_target_distance - zoom_step, min_distance, max_distance)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_target_distance = clampf(_target_distance + zoom_step, min_distance, max_distance)

	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_target_yaw -= mm.relative.x * orbit_sensitivity
		_target_pitch = clampf(
			_target_pitch + mm.relative.y * orbit_sensitivity,
			deg_to_rad(2.0),
			deg_to_rad(78.0)
		)

	elif event.is_action_pressed("camera_cycle"):
		cycle_preset()


func _process(delta: float) -> void:
	if not controls_enabled or _target == null:
		return

	var height_off: float = float(PRESETS[_preset_idx][4])
	var desired_anchor := Vector3(
		_target.global_position.x,
		_target.global_position.y * 0.45 + height_off,
		_target.global_position.z
	)

	if not _initialized:
		_follow_anchor = desired_anchor
		_initialized = true
	else:
		_follow_anchor = _follow_anchor.lerp(desired_anchor, clampf(follow_smooth * delta, 0.0, 1.0))

	var t: float = clampf(orbit_smooth * delta, 0.0, 1.0)
	_yaw = lerp_angle(_yaw, _target_yaw, t)
	_pitch = lerpf(_pitch, _target_pitch, t)
	_distance = lerpf(_distance, _target_distance, t)

	var cos_p: float = cos(_pitch)
	var offset := Vector3(
		sin(_yaw) * cos_p,
		sin(_pitch),
		cos(_yaw) * cos_p
	) * _distance

	var cam_pos: Vector3 = _follow_anchor + offset

	# Keep camera safely above rising wave crests
	if _ocean != null:
		var wave_y: float = _ocean.get_wave_height(cam_pos)
		cam_pos.y = maxf(cam_pos.y, wave_y + min_wave_clearance)

	global_position = cam_pos
	look_at(_follow_anchor, Vector3.UP)

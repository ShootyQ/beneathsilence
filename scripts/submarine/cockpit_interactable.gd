class_name CockpitInteractable
extends Area3D

## Reusable interactive 3D cockpit control (toggle switch, rocker, push button, rotary knob,
## mechanical lever, or clickable screen focus zone). Works via mouse raycast click/drag/scroll
## AND stays visually animated whenever SubmarineState changes via keyboard shortcuts.

enum ControlKind {
	TOGGLE,
	ROCKER_CYCLE,
	PUSH_BUTTON,
	ROTARY_KNOB,
	LEVER,
	SCREEN_FOCUS,
}

var control_id: String = ""
var display_name: String = ""
var shortcut_hint: String = ""
var kind: ControlKind = ControlKind.TOGGLE

# Callbacks wired by CockpitBuilder so every control stays decoupled and data-driven
var on_activate: Callable
var on_step: Callable       # func(dir: int) for knobs / cycle controls
var on_drag: Callable       # func(delta_y: float) for levers / knobs
var get_value: Callable     # returns float or bool for animation sync
var get_status_text: Callable

var _moving_part: Node3D
var _highlight_meshes: Array[MeshInstance3D] = []
var _led_material: StandardMaterial3D
var indicator_scale := 1.0
var _led_color_on: Color = Color(0.25, 1.0, 0.45)
var _led_color_off: Color = Color(0.10, 0.14, 0.12)

var guard: Node3D
var _guard_time := 0.0
var _hovered: bool = false
var _press_anim: float = 0.0
var _base_rot: Vector3 = Vector3.ZERO
var _base_pos: Vector3 = Vector3.ZERO
var _angle_min_deg: float = -34.0
var _angle_max_deg: float = 34.0
var _rot_axis: int = 0 # 0=X, 1=Y, 2=Z


func setup_visuals(
	moving_part: Node3D,
	highlight_meshes: Array[MeshInstance3D],
	rot_axis: int = 0,
	angle_min_deg: float = -34.0,
	angle_max_deg: float = 34.0
) -> void:
	_moving_part = moving_part
	_highlight_meshes = highlight_meshes
	_rot_axis = rot_axis
	_angle_min_deg = angle_min_deg
	_angle_max_deg = angle_max_deg
	if _moving_part != null:
		_base_rot = _moving_part.rotation
		_base_pos = _moving_part.position


func set_led(mat: StandardMaterial3D, color_on: Color, color_off: Color = Color(0.08, 0.09, 0.08)) -> void:
	_led_material = mat
	_led_color_on = color_on
	_led_color_off = color_off


func set_hovered(hovered: bool) -> void:
	if _hovered == hovered:
		return
	_hovered = hovered
	for m in _highlight_meshes:
		if m == null:
			continue
		var mat := m.material_override as StandardMaterial3D
		if mat != null:
			mat.emission_enabled = hovered or mat.get_meta("always_emissive", false)
			if hovered:
				mat.emission = Color(0.32, 0.62, 0.72)
				mat.emission_energy_multiplier = 0.55
			elif not mat.get_meta("always_emissive", false):
				mat.emission_energy_multiplier = 0.0


func get_tooltip() -> String:
	var status: String = ""
	if get_status_text.is_valid():
		status = " — %s" % str(get_status_text.call())
	var key_str: String = (" [%s]" % shortcut_hint) if not shortcut_hint.is_empty() else ""
	var action_hint: String = ""
	match kind:
		ControlKind.LEVER:
			action_hint = " (Drag / Scroll)"
		ControlKind.ROTARY_KNOB:
			action_hint = " (Click / Scroll)"
		ControlKind.SCREEN_FOCUS:
			action_hint = " (Click to Inspect)"
	return "%s%s%s%s" % [display_name, key_str, status, action_hint]


func press_visual() -> void:
	_press_anim = 1.0
	if guard != null:
		_guard_time = 0.55


func interact_click() -> String:
	press_visual()
	if on_activate.is_valid():
		on_activate.call()
	match kind:
		ControlKind.PUSH_BUTTON, ControlKind.SCREEN_FOCUS:
			return "button"
		ControlKind.ROTARY_KNOB:
			return "knob"
		_:
			return "switch"


func interact_scroll(step: int) -> String:
	if on_step.is_valid():
		on_step.call(step)
		return "knob"
	elif on_drag.is_valid():
		on_drag.call(float(step) * 0.14)
		return "knob"
	return ""


func interact_drag(delta_y: float) -> void:
	if on_drag.is_valid():
		on_drag.call(delta_y)


func _process(delta: float) -> void:
	if guard != null:
		_guard_time = maxf(0.0, _guard_time - delta)
		var open := _hovered or _guard_time > 0.0
		guard.rotation.x = move_toward(guard.rotation.x, -1.82 if open else 0.0, delta * 12.0)
	if _press_anim > 0.0:
		_press_anim = maxf(0.0, _press_anim - delta * 6.5)

	if _moving_part == null:
		return

	var val: float = 0.0
	var is_on: bool = false
	if get_value.is_valid():
		var raw: Variant = get_value.call()
		if raw is bool:
			is_on = raw
			val = 1.0 if raw else 0.0
		else:
			val = float(raw)
			is_on = val > 0.05

	match kind:
		ControlKind.TOGGLE, ControlKind.ROCKER_CYCLE, ControlKind.LEVER, ControlKind.ROTARY_KNOB:
			var target_deg: float = lerpf(_angle_min_deg, _angle_max_deg, clampf(val, 0.0, 1.0))
			var target_rad: float = deg_to_rad(target_deg)
			var cur_rot: Vector3 = _moving_part.rotation
			var t: float = clampf(delta * 16.0, 0.0, 1.0)
			if _rot_axis == 0:
				cur_rot.x = lerpf(cur_rot.x, _base_rot.x + target_rad, t)
			elif _rot_axis == 1:
				cur_rot.y = lerpf(cur_rot.y, _base_rot.y + target_rad, t)
			else:
				cur_rot.z = lerpf(cur_rot.z, _base_rot.z + target_rad, t)
			_moving_part.rotation = cur_rot
		ControlKind.PUSH_BUTTON:
			var push_depth: float = _press_anim * 0.008
			_moving_part.position = _base_pos + Vector3(0.0, 0.0, -push_depth)

	if _led_material != null:
		is_on = is_on and indicator_scale > 0.0
		_led_material.albedo_color = _led_color_on if is_on else _led_color_off
		_led_material.emission_enabled = is_on
		_led_material.emission = _led_color_on
		_led_material.emission_energy_multiplier = 2.2 * indicator_scale if is_on else 0.0

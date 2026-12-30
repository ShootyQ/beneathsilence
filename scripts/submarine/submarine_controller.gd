class_name SubmarineController
extends CharacterBody3D

## First-person Cockpit 07 submarine controller:
##   - 6-DOF underwater physics, hydrodynamic drag, ballast buoyancy, depth-hold, crush depth
##   - Direct raycast interaction with all 30+ physical switches, buttons, knobs, levers & screens
##   - Smooth pilot head-look (Right-Click drag OR Tab Crosshair mode) + Focus Zoom views (V / click screen)
##   - Integrated CRT multi-camera rig, 3D active/passive sonar, and procedural cockpit audio

signal recover_requested()

@export var use_cockpit_v2 := true
const V2_EYE := Vector3(0.0, 0.01, 0.48)
const V2_FOV := 56.0
const V2_PITCH := -0.042
# Forward eye position is still inside the pressure cabin, behind the bow
# window at z=-1.26. Keep the original camera available for instruments.
const V2_EXPLORE_EYE := Vector3(0.0, 0.066, -0.66)
const V2_EXPLORE_FOV := 52.0
const V2_EXPLORE_PITCH := 0.0
var _panoramic_view := true
const LAUNCH_DURATION: float = 1.35

@export var start_active: bool = true
@export var assisted_piloting := true
const MAX_ASSIST_PITCH := PI / 4.0
const ASSIST_BRAKE := 8.0
var _aim_pitch := 0.0
var _mouse_turn := 0.0
var _vertical_command := 0.0
var _direct_vertical := 0.0
var _vertical_was_active := false
var _pitch_input_was_active := false
var _assist_auto_level_preference := false
var _lever_pulse := 0.0
var _lever_pulse_id := ""
var _stop_latch := false
var _hints_label: Label
@export var sea_surface_y: float = 0.0
@export var surface_freeboard_m: float = 0.92
@export var max_forward_speed: float = 9.0
@export var max_vertical_speed: float = 4.2
@export var max_yaw_rate: float = 0.95

var state := SubmarineState.new()

var _ocean: OceanSystem
var _seafloor: SeafloorChunkManager
var _silt_kickup: GPUParticles3D
var _cockpit: CockpitBuilder
var _crt_rig: CrtCameraRig
var _monitor: MeshInstance3D
var _sonar: SonarSystem
var _pilot_cam: Camera3D

# Audio players
var _sfx_switch: AudioStreamPlayer
var _sfx_button: AudioStreamPlayer
var _sfx_knob: AudioStreamPlayer
var _sfx_ping: AudioStreamPlayer
var _sfx_snap: AudioStreamPlayer
var _sfx_alarm: AudioStreamPlayer
var _sfx_splash: AudioStreamPlayer
var _ambience: AudioStreamPlayer

# Head-look & focus camera state
var _crosshair_mode: bool = false
var _rmb_looking: bool = false
var _rmb_cursor_pos := Vector2.ZERO
var _head_yaw: float = 0.0
var _head_pitch: float = -0.06
var _focus_mode: String = "cockpit" # "cockpit", "crt", "sonar", "overhead"

# Raycast interaction state
var _targets: Array[CollisionShape3D] = []
var _hovered: CockpitInteractable
var _dragging_ctrl: CockpitInteractable
var _drag_accum: float = 0.0

# Physics, surface wave-riding & telemetry
var _active_control: bool = true
var _is_surfaced: bool = false
var _launch_timer: float = 0.0
var _heading_rad: float = 0.0
var _surf_pitch: float = 0.0
var _surf_roll: float = 0.0
var _heave_vel: float = 0.0
var _yaw_vel: float = 0.0
var _target_hold_y: float = -28.0
var _alarm_timer: float = 0.0
var _toast_timer: float = 0.0
var _startup_frames := 0

# Lightweight diegetic HUD (tooltip + toast + crosshair + mini controls bar)
var _hud_layer: CanvasLayer
var _crosshair_dot: ColorRect
var _tooltip_panel: PanelContainer
var _tooltip_label: Label
var _toast_panel: PanelContainer
var _toast_label: Label
var _status_label: Label
var _surf_btn: Button
var _hud_hints_visible: bool = true
var _hints_panel: PanelContainer


func _ready() -> void:
	# Assisted exploration defaults to holding the viewing angle, not leveling.
	if assisted_piloting:
		state.auto_level = _assist_auto_level_preference
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = 2
	collision_mask = 1

	# Submarine hull collision capsule so we collide smoothly with seafloor, rocks, and wrecks
	if get_node_or_null("HullCollision") == null:
		var cs := CollisionShape3D.new()
		cs.name = "HullCollision"
		var cap := CapsuleShape3D.new()
		cap.radius = 1.65
		cap.height = 4.8
		cs.shape = cap
		cs.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		add_child(cs)

	# Build Cockpit 07 geometry and all interactive controls
	_cockpit = CockpitBuilder.new()
	_cockpit.use_v2 = use_cockpit_v2
	_cockpit.name = "Cockpit07"
	add_child(_cockpit)
	_cockpit.build(state, _toggle_or_set_focus)
	for shape in _cockpit.find_children("*", "CollisionShape3D", true, false):
		if shape.get_parent() is CockpitInteractable and shape.shape is BoxShape3D:
			_targets.append(shape)

	# Pilot first-person eye camera inside the cockpit
	_pilot_cam = Camera3D.new()
	_pilot_cam.name = "PilotCamera"
	_head_pitch = _resting_head_pitch()
	_pilot_cam.rotation.x = _head_pitch
	_pilot_cam.position = _normal_eye()
	_pilot_cam.fov = _normal_fov()
	_pilot_cam.near = 0.04
	_pilot_cam.far = 420.0
	_pilot_cam.current = true
	add_child(_pilot_cam)
	_update_overhead_visibility()

	# Live multi-camera CRT monitor rig (4 switchable exterior cameras)
	_monitor = _cockpit.get_node("LeftCrtConsole/CrtScreenMesh")
	_crt_rig = CrtCameraRig.new()
	_crt_rig.name = "CrtCameraRig"
	add_child(_crt_rig)
	_crt_rig.setup(state, _cockpit.crt_material, self, CockpitBuilder.Lighting.INTERIOR if use_cockpit_v2 else 0)

	# Live 3D active/passive sonar scanner
	_sonar = SonarSystem.new()
	_sonar.name = "SonarSystem"
	add_child(_sonar)
	_sonar.setup(state, _cockpit.sonar_material, self)

	_setup_audio()
	_build_hud()

	state.sonar_ping_requested.connect(_on_sonar_ping)
	state.photo_snap_requested.connect(_on_photo_snap)
	state.status_toast.connect(_show_toast)
	state.state_changed.connect(_on_pilot_state_changed)

	_heading_rad = rotation.y
	_target_hold_y = global_position.y
	print_verbose("Cockpit: %d interaction targets" % _targets.size())
	if OS.is_debug_build():
		print("Cockpit ready | ", Engine.get_version_info().string, " | ", RenderingServer.get_current_rendering_method(), " | ", get_window().size)
	_status_label.text = "Starting instruments…"

	if start_active:
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		if _ambience != null:
			_ambience.play()
		_show_toast("Hold RMB to drive • C toggles cockpit view • Release to hold angle and depth")
	else:
		set_active_control(false)


func set_ocean(ocean_sys: OceanSystem) -> void:
	_ocean = ocean_sys
	if _pilot_cam != null and _ocean != null:
		_pilot_cam.far = 2600.0
	if _surf_btn != null and _ocean != null:
		_surf_btn.text = "Recover to Ship [F9]"


func set_seafloor(sf: SeafloorChunkManager) -> void:
	_seafloor = sf
	if _silt_kickup == null:
		_setup_silt_kickup()


func _setup_silt_kickup() -> void:
	# Soft textured silt dust cloud kicked up when thrusters pass within ~4.5 m of the seafloor
	_silt_kickup = GPUParticles3D.new()
	_silt_kickup.name = "SeafloorSiltKickup"
	_silt_kickup.position = Vector3(0.0, -1.6, 1.4)
	_silt_kickup.amount = 28
	_silt_kickup.lifetime = 3.2
	_silt_kickup.local_coords = false
	_silt_kickup.emitting = false
	_silt_kickup.visibility_aabb = AABB(Vector3(-12.0, -6.0, -12.0), Vector3(24.0, 14.0, 24.0))

	var proc := ParticleProcessMaterial.new()
	proc.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	proc.emission_box_extents = Vector3(1.6, 0.4, 1.8)
	proc.direction = Vector3(0.0, 0.45, 0.85).normalized()
	proc.spread = 48.0
	proc.initial_velocity_min = 0.6
	proc.initial_velocity_max = 1.9
	proc.gravity = Vector3(0.0, -0.08, 0.0)
	proc.damping_min = 0.9
	proc.damping_max = 1.5
	proc.scale_min = 0.85
	proc.scale_max = 2.6
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.22, 0.78, 1.0])
	grad.colors = PackedColorArray([
		Color(0.42, 0.46, 0.44, 0.0),
		Color(0.38, 0.44, 0.43, 0.30),
		Color(0.32, 0.39, 0.40, 0.14),
		Color(0.28, 0.35, 0.37, 0.0),
	])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	proc.color_ramp = ramp
	_silt_kickup.process_material = proc

	var quad := QuadMesh.new()
	quad.size = Vector2(1.4, 1.4)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = load("res://assets/textures/seafloor/plume_puff.png") as Texture2D
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	quad.material = mat
	_silt_kickup.draw_pass_1 = quad
	add_child(_silt_kickup)


func set_active_control(active: bool) -> void:
	_active_control = active
	visible = active
	set_process(active)
	set_physics_process(active)
	set_process_unhandled_input(active)
	if _cockpit != null:
		_cockpit.set_process(active)
	if _pilot_cam != null:
		_pilot_cam.current = active
	if _hud_layer != null:
		_hud_layer.visible = active
	if _crt_rig != null:
		_crt_rig.set_active(active)
	if _sonar != null:
		_sonar.set_physics_process(active)
	if _ambience != null:
		if active:
			if not _ambience.playing:
				_ambience.play()
		else:
			_ambience.stop()
	if not active:
		if _silt_kickup != null:
			_silt_kickup.emitting = false
		_reset_assist()
		_dragging_ctrl = null
		_rmb_looking = false
		_crosshair_mode = false
		_set_hovered(null)
		if _crosshair_dot != null:
			_crosshair_dot.visible = false
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func launch_from_ship(ship: Node3D) -> void:
	# Deploy just aft of R/V Savvy's stern A-frame crane facing out across the waves
	var aft_dir := Vector3(ship.global_transform.basis.z.x, 0.0, ship.global_transform.basis.z.z)
	if aft_dir.length_squared() < 0.0001:
		aft_dir = Vector3(0.0, 0.0, 1.0)
	else:
		aft_dir = aft_dir.normalized()
	var stbd_dir := Vector3(aft_dir.z, 0.0, -aft_dir.x)

	var spawn_xz: Vector3 = ship.global_position + aft_dir * 26.0 + stbd_dir * 4.5
	var wave_y: float = _ocean.get_wave_height(spawn_xz) if _ocean != null else sea_surface_y

	# Face away from the stern with a slight angle so waves roll past the bow and the ship stays framed off the quarter
	_heading_rad = atan2(-aft_dir.x, -aft_dir.z) - deg_to_rad(22.0)
	_surf_pitch = 0.0
	_surf_roll = 0.0
	_heave_vel = -1.8
	_yaw_vel = 0.0
	_reset_assist()
	velocity = Vector3.ZERO

	global_position = Vector3(spawn_xz.x, wave_y + surface_freeboard_m + 2.3, spawn_xz.z)
	global_transform.basis = Basis(Vector3.UP, _heading_rad)

	state.throttle_lever = 0.0
	state.ballast_lever = 0.0
	state.steer_yaw = 0.0
	state.steer_strafe = 0.0
	state.steer_pitch = 0.0
	state.depth_hold = assisted_piloting
	state.emergency_blow = false
	state.brake_hold = false
	state.depth_m = 0.0

	_is_surfaced = true
	_launch_timer = LAUNCH_DURATION
	_focus_mode = "cockpit"
	_head_yaw = 0.0
	_head_pitch = _resting_head_pitch()
	if _pilot_cam != null:
		_pilot_cam.position = _normal_eye()
		_pilot_cam.rotation = Vector3(_head_pitch, 0.0, 0.0)
		_pilot_cam.fov = _normal_fov()
	_update_overhead_visibility()

	set_active_control(true)
	_play_splash(-4.0)
	_show_toast("DEPLOYED FROM R/V SAVVY — FLOATING ON SURFACE  •  HOLD Q TO DIVE")


func get_pilot_eye_world_position() -> Vector3:
	if _pilot_cam != null:
		return _pilot_cam.global_position
	return global_position


func is_surfaced() -> bool:
	return _is_surfaced


func _request_recover() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if recover_requested.get_connections().size() > 0:
		recover_requested.emit()
	else:
		get_tree().change_scene_to_file("res://scenes/world/ocean_test.tscn")


func _setup_audio() -> void:
	_sfx_switch = _make_sfx("res://assets/audio/cockpit/switch_click.wav", -6.0)
	_sfx_button = _make_sfx("res://assets/audio/cockpit/button_press.wav", -6.0)
	_sfx_knob = _make_sfx("res://assets/audio/cockpit/knob_tick.wav", -8.0)
	_sfx_ping = _make_sfx("res://assets/audio/cockpit/sonar_ping.wav", -5.0)
	_sfx_snap = _make_sfx("res://assets/audio/cockpit/camera_snap.wav", -5.0)
	_sfx_alarm = _make_sfx("res://assets/audio/cockpit/alarm_beep.wav", -9.0)
	_sfx_splash = _make_sfx("res://assets/audio/cockpit/water_splash.wav", -5.0)

	_ambience = AudioStreamPlayer.new()
	var amb_stream := load("res://assets/audio/cockpit/sub_ambience.wav") as AudioStreamWAV
	if amb_stream != null:
		amb_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		amb_stream.loop_begin = 0
		amb_stream.loop_end = int(amb_stream.get_length() * amb_stream.mix_rate)
		_ambience.stream = amb_stream
	_ambience.volume_db = -14.0
	add_child(_ambience)


func _play_splash(base_db: float = -5.0) -> void:
	if _sfx_splash != null and _sfx_splash.stream != null:
		_sfx_splash.volume_db = base_db + linear_to_db(maxf(state.audio_level, 0.05))
		_sfx_splash.play()


func _make_sfx(path: String, vol_db: float) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.stream = load(path) as AudioStream
	p.volume_db = vol_db
	add_child(p)
	return p


func _play_control_sfx(tag: String) -> void:
	var gain_db: float = linear_to_db(maxf(state.audio_level, 0.05))
	match tag:
		"switch":
			_sfx_switch.volume_db = -5.0 + gain_db
			_sfx_switch.play()
		"button":
			_sfx_button.volume_db = -5.0 + gain_db
			_sfx_button.play()
		"knob":
			_sfx_knob.volume_db = -7.0 + gain_db
			_sfx_knob.play()


func _on_sonar_ping() -> void:
	_sfx_ping.volume_db = -4.0 + linear_to_db(maxf(state.audio_level, 0.05))
	_sfx_ping.play()


func _on_photo_snap() -> void:
	_sfx_snap.volume_db = -4.0 + linear_to_db(maxf(state.audio_level, 0.05))
	_sfx_snap.play()


func _normal_eye() -> Vector3:
	if not use_cockpit_v2:
		return Vector3(0.0, 0.02, 0.06)
	return V2_EXPLORE_EYE if _panoramic_view else V2_EYE


func _normal_fov() -> float:
	if not use_cockpit_v2:
		return 68.0
	return V2_EXPLORE_FOV if _panoramic_view else V2_FOV


func _resting_head_pitch() -> float:
	if not use_cockpit_v2:
		return -0.06
	return V2_EXPLORE_PITCH if _panoramic_view else V2_PITCH


func _update_overhead_visibility() -> void:
	if _cockpit != null:
		_cockpit.set_overhead_visible(not (use_cockpit_v2 and _panoramic_view and _focus_mode == "cockpit"))


func _toggle_panorama() -> void:
	if not use_cockpit_v2:
		return
	# C changes the camera only, not the sub's heading, pitch or throttle.
	# If inspecting a screen, C opens the full instrument view directly.
	_panoramic_view = false if _focus_mode != "cockpit" else not _panoramic_view
	_focus_mode = "cockpit"
	_head_yaw = 0.0
	_head_pitch = _resting_head_pitch()
	_dragging_ctrl = null
	_set_hovered(null)
	_update_overhead_visibility()
	_show_toast("PANORAMIC VIEW — C FOR INSTRUMENTS" if _panoramic_view else "FULL COCKPIT — C FOR PANORAMIC VIEW")


func _toggle_or_set_focus(target: String) -> void:
	if _focus_mode == target:
		_focus_mode = "cockpit"
	else:
		_focus_mode = target
	_mouse_turn = 0.0
	_head_yaw = 0.0
	_head_pitch = _resting_head_pitch()
	_show_toast("VIEW: %s" % _focus_mode.to_upper())


func _cycle_focus_view() -> void:
	var order: Array[String] = ["cockpit", "crt", "sonar", "overhead"]
	var idx: int = order.find(_focus_mode)
	_focus_mode = order[(idx + 1) % order.size()]
	_mouse_turn = 0.0
	_head_yaw = 0.0
	_head_pitch = _resting_head_pitch()
	_show_toast("VIEW: %s" % _focus_mode.to_upper())


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		match ke.keycode:
			KEY_F11:
				var window := get_window()
				if not window.is_embedded():
					window.mode = Window.MODE_MAXIMIZED if window.mode == Window.MODE_FULLSCREEN else Window.MODE_FULLSCREEN
			KEY_F8:
				_set_assisted_piloting(not assisted_piloting)
			KEY_TAB:
				if assisted_piloting and _rmb_looking:
					_set_right_mouse(false)
				_crosshair_mode = not _crosshair_mode
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED if _crosshair_mode else Input.MOUSE_MODE_VISIBLE)
				if _crosshair_dot != null:
					_crosshair_dot.visible = _crosshair_mode
				_mouse_turn = 0.0
				_head_yaw = 0.0
				_head_pitch = _resting_head_pitch()
				_show_toast(("MOUSE STEERING" if assisted_piloting else "CROSSHAIR LOOK MODE") if _crosshair_mode else "FREE CURSOR MODE (HOLD RMB TO DRIVE)")
			KEY_ESCAPE:
				if assisted_piloting and _rmb_looking:
					_set_right_mouse(false)
				if _focus_mode != "cockpit":
					_focus_mode = "cockpit"
				elif _crosshair_mode:
					_crosshair_mode = false
					Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
					if _crosshair_dot != null:
						_crosshair_dot.visible = false
			KEY_C:
				_toggle_panorama()
			KEY_V:
				_cycle_focus_view()
			KEY_L:
				state.floodlights_on = not state.floodlights_on
				_play_control_sfx("switch")
				_show_toast("FLOODLIGHTS: %s" % ("ON" if state.floodlights_on else "OFF"))
			KEY_K:
				state.aux_spot_on = not state.aux_spot_on
				_play_control_sfx("switch")
				_show_toast("AUX SPOTLIGHT: %s" % ("ON" if state.aux_spot_on else "OFF"))
			KEY_N:
				state.cycle_cabin_light()
				_play_control_sfx("switch")
			KEY_P:
				state.request_sonar_ping()
			KEY_F:
				state.request_photo_snap()
			KEY_M:
				state.cycle_crt_mode()
				_play_control_sfx("button")
			KEY_1:
				state.set_camera(0)
				_play_control_sfx("button")
			KEY_2:
				state.set_camera(1)
				_play_control_sfx("button")
			KEY_3:
				state.set_camera(2)
				_play_control_sfx("button")
			KEY_4:
				state.set_camera(3)
				_play_control_sfx("button")
			KEY_SPACE:
				state.trigger_all_stop()
				_play_control_sfx("button")
			KEY_H:
				_hud_hints_visible = not _hud_hints_visible
				if _hints_panel != null:
					_hints_panel.visible = _hud_hints_visible
			KEY_F9:
				get_viewport().set_input_as_handled()
				_request_recover()

	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_update_cockpit_raycast(mb.position)
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_set_right_mouse(mb.pressed)
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				if _hovered != null:
					if _hovered.kind == CockpitInteractable.ControlKind.LEVER:
						_dragging_ctrl = _hovered
						_drag_accum = 0.0
					else:
						var sfx_tag: String = _hovered.interact_click()
						_play_control_sfx(sfx_tag)
			else:
				_dragging_ctrl = null
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			if _hovered != null:
				_arm_lever_pulse()
				var sfx_tag: String = _hovered.interact_scroll(1)
				if not sfx_tag.is_empty():
					_play_control_sfx(sfx_tag)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			if _hovered != null:
				_arm_lever_pulse()
				var sfx_tag: String = _hovered.interact_scroll(-1)
				if not sfx_tag.is_empty():
					_play_control_sfx(sfx_tag)

	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging_ctrl != null:
			_dragging_ctrl.interact_drag(-mm.relative.y * 0.0065)
			_drag_accum += absf(mm.relative.y)
			if _drag_accum > 24.0:
				_drag_accum = 0.0
				_play_control_sfx("knob")
		elif assisted_piloting and _focus_mode == "cockpit" and (_crosshair_mode or _rmb_looking):
			if _stop_latch:
				return
			_mouse_turn = clampf(_mouse_turn - mm.relative.x * .0032, -.65, .65)
			_aim_pitch = clampf(_aim_pitch - mm.relative.y * .0028, -MAX_ASSIST_PITCH, MAX_ASSIST_PITCH)
			_head_yaw = 0.0
			_head_pitch = _resting_head_pitch()
		elif _crosshair_mode or _rmb_looking:
			if _focus_mode != "cockpit":
				_focus_mode = "cockpit"
			_head_yaw = clampf(_head_yaw - mm.relative.x * 0.0032, deg_to_rad(-72.0), deg_to_rad(72.0))
			_head_pitch = clampf(_head_pitch - mm.relative.y * 0.0028, deg_to_rad(-44.0), deg_to_rad(42.0))


# Hold RMB to engage forward propulsion and capture the mouse; release for
# automatic braking, observation-angle hold, and access to cockpit switches.
func _set_right_mouse(pressed: bool) -> void:
	if pressed == _rmb_looking:
		return
	_rmb_looking = pressed
	if not assisted_piloting:
		return
	if pressed:
		_rmb_cursor_pos = get_viewport().get_mouse_position()
		_dragging_ctrl = null
		_focus_mode = "cockpit"
		_head_yaw = 0.0
		_head_pitch = _resting_head_pitch()
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
	else:
		_capture_observation_pitch()
		_mouse_turn = 0.0
		if state.heading_hold:
			_yaw_vel = 0.0
			state.steer_yaw = 0.0
		if not _crosshair_mode:
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			Input.warp_mouse(_rmb_cursor_pos)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT and _rmb_looking:
		_set_right_mouse(false)


func _physics_process(delta: float) -> void:
	_update_driving_inputs(delta)
	_update_underwater_physics(delta)
	_update_systems_and_resources(delta)


func _process(delta: float) -> void:
	_update_pilot_camera(delta)
	_update_cockpit_raycast()
	_update_audio_and_hud(delta)
	if OS.is_debug_build() and _startup_frames < 60:
		_startup_frames += 1
		if _startup_frames == 1 or _startup_frames == 60:
			print("Cockpit frame ", _startup_frames, " | physics ", Engine.get_physics_frames(), " | drawn ", Engine.get_frames_drawn(), " | ", _status_label.text)


# Freeze the *actual* hull pitch at release, not the slightly-ahead mouse
# target. Surface wave riding is intentionally exempt from attitude hold.
func _capture_observation_pitch() -> void:
	if not assisted_piloting:
		return
	if _is_surfaced:
		_aim_pitch = 0.0
	elif not state.auto_level:
		_aim_pitch = clampf(_surf_pitch, -MAX_ASSIST_PITCH, MAX_ASSIST_PITCH)


func _reset_assist() -> void:
	_aim_pitch = 0.0
	_mouse_turn = 0.0
	_vertical_command = 0.0
	_direct_vertical = 0.0
	_vertical_was_active = false
	_pitch_input_was_active = false
	_lever_pulse = 0.0
	_lever_pulse_id = ""
	_stop_latch = false


func _set_assisted_piloting(enabled: bool) -> void:
	if _rmb_looking:
		_set_right_mouse(false)
	if assisted_piloting:
		_assist_auto_level_preference = state.auto_level
	assisted_piloting = enabled
	state.trigger_all_stop()
	_reset_assist()
	state.depth_hold = true
	state.auto_level = _assist_auto_level_preference if enabled else true
	_capture_observation_pitch()
	_target_hold_y = global_position.y
	_update_hint_text()
	_show_toast("ASSISTED PILOTING — HOLD TO MOVE" if enabled else "MANUAL PILOTING — LATCHED THROTTLE / BALLAST")


func _on_pilot_state_changed(key: String) -> void:
	if key == "all_stop":
		_reset_assist()
		_capture_observation_pitch()
		_stop_latch = true
		_yaw_vel = 0.0
		state.steer_yaw = 0.0
		state.steer_strafe = 0.0
		_dragging_ctrl = null
		state.depth_hold = true
		_target_hold_y = global_position.y
	elif key == "ballast" and state.depth_hold:
		_target_hold_y = global_position.y
	elif key == "trim" and assisted_piloting:
		_assist_auto_level_preference = state.auto_level
		_capture_observation_pitch()
		_show_toast("AUTO LEVEL ON — RETURN TO HORIZONTAL WHEN IDLE" if state.auto_level else "ATTITUDE HOLD ON — KEEP YOUR VIEWING ANGLE")


func _arm_lever_pulse() -> void:
	if assisted_piloting and _hovered.kind == CockpitInteractable.ControlKind.LEVER:
		_lever_pulse = .45
		_lever_pulse_id = _hovered.control_id


func _update_driving_inputs(delta: float) -> void:
	if assisted_piloting:
		_update_assisted_inputs(delta)
	else:
		_update_manual_inputs(delta)


func _update_assisted_inputs(delta: float) -> void:
	var forward := float(Input.is_key_pressed(KEY_W)) - float(Input.is_key_pressed(KEY_S))
	if _rmb_looking and not Input.is_key_pressed(KEY_S):
		forward = 1.0
	var turn := float(Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)) - float(Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT))
	var vertical := float(Input.is_key_pressed(KEY_E)) - float(Input.is_key_pressed(KEY_Q))
	var tilt := float(Input.is_key_pressed(KEY_UP)) - float(Input.is_key_pressed(KEY_DOWN))
	_apply_assisted_inputs(delta, forward, turn, vertical, tilt)


func _apply_assisted_inputs(delta: float, forward: float, turn: float, vertical: float, tilt: float) -> void:
	# Levers remain usable as momentary commands while held, or briefly after a wheel step.
	_lever_pulse = maxf(0, _lever_pulse - delta)
	var lever_id := _dragging_ctrl.control_id if is_instance_valid(_dragging_ctrl) else (_lever_pulse_id if _lever_pulse > 0 else "")
	if _stop_latch:
		if is_zero_approx(forward) and is_zero_approx(vertical) and is_zero_approx(turn) and not _rmb_looking:
			_stop_latch = false
		forward = 0
		vertical = 0
		turn = 0
		tilt = 0
		_mouse_turn = 0.0
		lever_id = ""
	if not is_zero_approx(forward):
		state.brake_hold = false
	var throttle := (forward if forward >= 0.0 else forward * .5)
	if lever_id == "throttle_lever" and is_zero_approx(forward):
		throttle = state.throttle_lever
	var powered := state.is_propulsion_active()
	state.throttle_lever = throttle if powered else 0.0
	var advancing := absf(state.throttle_lever) > .01
	if advancing:
		_aim_pitch = clampf(_aim_pitch + tilt * 1.05 * delta, -MAX_ASSIST_PITCH, MAX_ASSIST_PITCH)
	elif state.auto_level:
		_aim_pitch = move_toward(_aim_pitch, 0.0, delta * 2.3)
	# Move along the pitch direction, including in reverse. Direct ballast overrides tilt.
	if lever_id == "ballast_lever" and is_zero_approx(vertical):
		vertical = state.ballast_lever
	_direct_vertical = vertical if powered else 0.0
	var pitch_input_active := advancing or absf(_direct_vertical) > .01
	if _pitch_input_was_active and not pitch_input_active:
		_capture_observation_pitch()
	_pitch_input_was_active = pitch_input_active
	if absf(vertical) > .01:
		state.emergency_blow = false
		_vertical_command = vertical
		state.steer_pitch = vertical * .65
	else:
		_vertical_command = clampf(sin(_aim_pitch) * state.throttle_lever * max_forward_speed / max_vertical_speed, -1.0, 1.0) if advancing else 0.0
		state.steer_pitch = _aim_pitch / MAX_ASSIST_PITCH if advancing or not state.auto_level else 0.0
	if not powered and not state.emergency_blow:
		_vertical_command = 0.0
	# The depth-hold toggle stays meaningful. When on, releasing depth input captures
	# the current depth; when off the vessel still brakes, without a depth lock.
	if absf(_vertical_command) > .01 or state.emergency_blow:
		_vertical_was_active = true
		_target_hold_y = global_position.y
	elif _vertical_was_active:
		_target_hold_y = global_position.y
		_vertical_was_active = false
	state.ballast_lever = _vertical_command
	var mouse_turn := clampf(_mouse_turn * 9.0, -1.0, 1.0)
	_mouse_turn = move_toward(_mouse_turn, 0.0, absf(mouse_turn) * delta)
	var yaw := clampf(turn + mouse_turn, -1.0, 1.0)
	state.steer_strafe = -turn if state.strafe_enabled and powered else 0.0
	state.steer_yaw = (mouse_turn if state.strafe_enabled else yaw) if powered else 0.0


func _update_manual_inputs(delta: float) -> void:
	# Surge / Throttle (W/S or Up/Down smoothly adjusts physical throttle lever)
	var fwd_in: float = 0.0
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		fwd_in += 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		fwd_in -= 1.0
	if absf(fwd_in) > 0.01:
		state.throttle_lever = clampf(state.throttle_lever + fwd_in * 0.85 * delta, -0.5, 1.0)
		state.brake_hold = false

	# Shift momentarily enables Overdrive while held? Let's keep physical Overdrive toggle OR hold Shift
	var yaw_in: float = 0.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		yaw_in += 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		yaw_in -= 1.0

	if state.strafe_enabled:
		state.steer_strafe = lerpf(state.steer_strafe, -yaw_in, clampf(delta * 6.0, 0.0, 1.0))
		state.steer_yaw = lerpf(state.steer_yaw, 0.0, clampf(delta * 6.0, 0.0, 1.0))
	else:
		state.steer_yaw = lerpf(state.steer_yaw, yaw_in, clampf(delta * 6.0, 0.0, 1.0))
		state.steer_strafe = lerpf(state.steer_strafe, 0.0, clampf(delta * 6.0, 0.0, 1.0))

	# Ballast Dive / Ascend (Q = Dive, E = Ascend)
	var vert_in: float = 0.0
	if Input.is_key_pressed(KEY_E):
		vert_in += 1.0
	if Input.is_key_pressed(KEY_Q):
		vert_in -= 1.0

	if absf(vert_in) > 0.01:
		state.ballast_lever = lerpf(state.ballast_lever, vert_in, clampf(delta * 4.5, 0.0, 1.0))
		state.depth_hold = false
		state.emergency_blow = false
		_target_hold_y = global_position.y
	elif _is_surfaced:
		state.ballast_lever = lerpf(state.ballast_lever, 0.0, clampf(delta * 4.0, 0.0, 1.0))
	elif state.depth_hold:
		state.ballast_lever = lerpf(state.ballast_lever, 0.0, clampf(delta * 5.0, 0.0, 1.0))
	else:
		# Allow manual ballast lever setting to remain if dragged, or gently settle when keyboard released
		pass

	if _is_surfaced and state.ballast_lever > 0.0:
		state.ballast_lever = 0.0

	state.steer_pitch = lerpf(state.steer_pitch, state.ballast_lever * 0.75, clampf(delta * 5.0, 0.0, 1.0))


func _update_underwater_physics(delta: float) -> void:
	var prop_ok: bool = state.is_propulsion_active()
	var speed_mult: float = 1.0
	if state.precision_mode:
		speed_mult *= 0.40
	if state.silent_running:
		speed_mult *= 0.55
	if state.overdrive_enabled or Input.is_key_pressed(KEY_SHIFT):
		speed_mult *= 1.55

	# Heading yaw integration
	var target_yaw_vel: float = state.steer_yaw * max_yaw_rate * (0.55 if state.precision_mode else 1.0)
	if not prop_ok:
		target_yaw_vel *= 0.25
	var yaw_damp: float = (10.0 if state.heading_hold else 5.0) if assisted_piloting else (4.5 if state.heading_hold else 1.8)
	if assisted_piloting and state.heading_hold and absf(target_yaw_vel) < .001:
		_yaw_vel = 0.0 # No heading creep when the pilot stops steering.
	else:
		_yaw_vel = lerpf(_yaw_vel, target_yaw_vel, clampf(delta * yaw_damp, 0.0, 1.0))
	_heading_rad += _yaw_vel * delta

	# Horizontal thrust in world-horizon plane so surface waves don't tilt forward velocity into sky/seabed
	var fwd_dir := Vector3(-sin(_heading_rad), 0.0, -cos(_heading_rad))
	var right_dir := Vector3(cos(_heading_rad), 0.0, -sin(_heading_rad))
	var desired_horiz := Vector3.ZERO
	if prop_ok and _launch_timer <= 0.25:
		var surf_mult: float = 0.78 if _is_surfaced else 1.0
		var surge := state.throttle_lever * max_forward_speed * speed_mult * surf_mult
		if assisted_piloting and not _is_surfaced and absf(_direct_vertical) < .01:
			var pitch_vertical := absf(sin(_aim_pitch) * surge)
			if pitch_vertical > .001:
				# Reduce both components together when the vertical speed limit
				# is reached, preserving the direction the pilot is pointing.
				var available := absf(_vertical_command) * max_vertical_speed * minf(speed_mult, 1.0)
				surge *= minf(1.0, available / pitch_vertical)
			surge *= cos(_aim_pitch)
		desired_horiz += fwd_dir * surge
		desired_horiz += right_dir * (state.steer_strafe * max_forward_speed * 0.55 * speed_mult * surf_mult)

	var drag: float = 3.2 if state.brake_hold else 1.65
	if assisted_piloting:
		drag = ASSIST_BRAKE if desired_horiz.length_squared() < .001 else 4.0
	var horiz_t: float = clampf(delta * drag, 0.0, 1.0)

	if _ocean != null:
		var local_wave_y: float = _ocean.get_wave_height(global_position)
		var surface_float_y: float = local_wave_y + surface_freeboard_m
		var dt: float = minf(delta, 0.05)

		if _launch_timer > 0.0:
			_launch_timer = maxf(0.0, _launch_timer - delta)
			var heave_acc: float = (surface_float_y - global_position.y) * 9.5 - _heave_vel * 3.8
			_heave_vel += heave_acc * dt
			velocity.x = lerpf(velocity.x, desired_horiz.x, horiz_t)
			velocity.z = lerpf(velocity.z, desired_horiz.z, horiz_t)
			velocity.y = _heave_vel
			_update_surface_wave_attitude(delta, 0.85)
		elif _is_surfaced:
			var diving_cmd: bool = (_vertical_command < -0.04) if assisted_piloting else (Input.is_key_pressed(KEY_Q) or state.ballast_lever < -0.14)
			if diving_cmd:
				_is_surfaced = false
				if not assisted_piloting:
					state.depth_hold = false
				_heave_vel = minf(_heave_vel, -1.1)
				velocity.y = minf(velocity.y, -0.9)
				_play_splash(-9.5)
				_show_toast("FLOODING BALLAST — DIVING BELOW SURFACE")
			else:
				var heave_acc: float = (surface_float_y - global_position.y) * 10.5 - _heave_vel * 4.4
				_heave_vel += heave_acc * dt
				velocity.x = lerpf(velocity.x, desired_horiz.x, horiz_t)
				velocity.z = lerpf(velocity.z, desired_horiz.z, horiz_t)
				velocity.y = _heave_vel
				_update_surface_wave_attitude(delta, 1.0)
		else:
			# Submerged 6-DOF piloting — preserve pilot pitch and settle wave roll.
			_surf_pitch = lerpf(_surf_pitch, _assisted_body_pitch() if assisted_piloting else 0.0, clampf(delta * 4.5, 0.0, 1.0))
			_surf_roll = lerpf(_surf_roll, 0.0, clampf(delta * 3.5, 0.0, 1.0))

			var desired_vy: float = 0.0
			if state.emergency_blow:
				desired_vy = max_vertical_speed * 2.1
			elif assisted_piloting:
				desired_vy = _assisted_vertical_speed(speed_mult)
			elif state.depth_hold:
				desired_vy = clampf((_target_hold_y - global_position.y) * 1.4, -max_vertical_speed, max_vertical_speed)
			else:
				desired_vy = state.ballast_lever * max_vertical_speed * (0.55 if state.precision_mode else 1.0)

			var desired_vel := Vector3(desired_horiz.x, desired_vy, desired_horiz.z)
			if assisted_piloting:
				_apply_assisted_velocity(desired_vel, delta)
			else:
				velocity = velocity.lerp(desired_vel, horiz_t)

			# Seamless breach back onto the ocean surface when ascending
			if global_position.y >= surface_float_y - 0.18 and (velocity.y > 0.05 or state.emergency_blow or state.ballast_lever > 0.08):
				_is_surfaced = true
				if assisted_piloting:
					_aim_pitch = 0.0
				state.emergency_blow = false
				state.depth_hold = assisted_piloting
				_target_hold_y = global_position.y
				state.ballast_lever = 0.0
				_heave_vel = clampf(velocity.y * 0.55, 0.0, 2.2)
				velocity.y = _heave_vel
				_play_splash(-5.0)
				_show_toast("SURFACED — FLOATING ON WAVES  •  HOLD Q TO DIVE")

		var final_basis := Basis(Vector3.UP, _heading_rad)
		final_basis = final_basis.rotated(final_basis.x, _surf_pitch)
		final_basis = final_basis.rotated(final_basis.z, _surf_roll)
		global_transform.basis = final_basis.orthonormalized()

		var prev_speed: float = velocity.length()
		move_and_slide()

		if get_slide_collision_count() > 0 and prev_speed > 2.8:
			var dmg: float = clampf((prev_speed - 2.5) * 2.4, 1.0, 12.0)
			state.hull_pct = maxf(0.0, state.hull_pct - dmg)
			_show_toast("HULL IMPACT! INTEGRITY %d%%" % roundi(state.hull_pct))
			if not _sfx_alarm.playing:
				_sfx_alarm.play()

		state.depth_m = 0.0 if _is_surfaced else maxf(0.0, local_wave_y - global_position.y)
		state.speed_mps = Vector2(velocity.x, velocity.z).length()
		state.vertical_speed_mps = velocity.y
		state.heading_deg = fposmod(-rad_to_deg(_heading_rad), 360.0)
		return

	# Standalone underwater test mode (no live OceanSystem)
	var solo_basis := Basis(Vector3.UP, _heading_rad)
	if assisted_piloting:
		_surf_pitch = lerpf(_surf_pitch, _assisted_body_pitch(), clampf(delta * 4.5, 0.0, 1.0))
		solo_basis = solo_basis.rotated(solo_basis.x, _surf_pitch)
	global_transform.basis = solo_basis

	var desired_vy_solo: float = 0.0
	if state.emergency_blow:
		desired_vy_solo = max_vertical_speed * 2.1
	elif assisted_piloting:
		desired_vy_solo = _assisted_vertical_speed(speed_mult)
	elif state.depth_hold:
		desired_vy_solo = clampf((_target_hold_y - global_position.y) * 1.4, -max_vertical_speed, max_vertical_speed)
	else:
		desired_vy_solo = state.ballast_lever * max_vertical_speed * (0.55 if state.precision_mode else 1.0)

	var desired_vel_solo := Vector3(desired_horiz.x, desired_vy_solo, desired_horiz.z)
	if assisted_piloting:
		_apply_assisted_velocity(desired_vel_solo, delta)
	else:
		velocity = velocity.lerp(desired_vel_solo, horiz_t)

	# Never rise above the ocean surface
	if global_position.y >= sea_surface_y - 2.2 and velocity.y > 0.0:
		velocity.y = 0.0
		global_position.y = minf(global_position.y, sea_surface_y - 2.2)
		if state.emergency_blow:
			state.emergency_blow = false
			state.depth_hold = true
			_target_hold_y = global_position.y
			_show_toast("SURFACED — BALLAST TANKS VENTED")

	var prev_speed_solo: float = velocity.length()
	move_and_slide()

	# Detect solid collisions against seafloor/cliffs/wrecks for realistic hull feedback
	if get_slide_collision_count() > 0 and prev_speed_solo > 2.8:
		var dmg: float = clampf((prev_speed_solo - 2.5) * 2.4, 1.0, 12.0)
		state.hull_pct = maxf(0.0, state.hull_pct - dmg)
		_show_toast("HULL IMPACT! INTEGRITY %d%%" % roundi(state.hull_pct))
		if not _sfx_alarm.playing:
			_sfx_alarm.play()

	# Update telemetry
	state.depth_m = maxf(0.0, sea_surface_y - global_position.y)
	state.speed_mps = Vector2(velocity.x, velocity.z).length()
	state.vertical_speed_mps = velocity.y
	state.heading_deg = fposmod(-rad_to_deg(_heading_rad), 360.0)


func _assisted_body_pitch() -> float:
	if absf(_direct_vertical) > .01:
		return _direct_vertical * deg_to_rad(18.0)
	if absf(state.throttle_lever) > .01:
		return _aim_pitch
	if absf(_vertical_command) > .01:
		return _vertical_command * deg_to_rad(18.0)
	return 0.0 if state.auto_level else _aim_pitch


func _assisted_vertical_speed(speed_mult: float) -> float:
	if absf(_vertical_command) > .01:
		return _vertical_command * max_vertical_speed * minf(speed_mult, 1.0)
	if state.depth_hold and state.is_propulsion_active():
		return clampf((_target_hold_y - global_position.y) * 1.4, -max_vertical_speed, max_vertical_speed)
	return 0.0


func _apply_assisted_velocity(desired: Vector3, delta: float) -> void:
	var target_h := Vector2(desired.x, desired.z)
	var current_h := Vector2(velocity.x, velocity.z)
	current_h = current_h.move_toward(target_h, delta * (max_forward_speed * 3.0 if target_h.length_squared() < .001 else max_forward_speed * 2.4))
	velocity.x = current_h.x
	velocity.z = current_h.y
	velocity.y = move_toward(velocity.y, desired.y, max_vertical_speed * 5.0 * delta)


func _update_surface_wave_attitude(delta: float, scale: float) -> void:
	if _ocean == null:
		return
	var yaw_basis := Basis(Vector3.UP, _heading_rad)
	var c_xz := Vector3(global_position.x, 0.0, global_position.z)
	var h_bow: float = _ocean.get_wave_height(c_xz + yaw_basis * Vector3(0.0, 0.0, -2.6))
	var h_stern: float = _ocean.get_wave_height(c_xz + yaw_basis * Vector3(0.0, 0.0, 2.6))
	var h_port: float = _ocean.get_wave_height(c_xz + yaw_basis * Vector3(-2.2, 0.0, 0.0))
	var h_stbd: float = _ocean.get_wave_height(c_xz + yaw_basis * Vector3(2.2, 0.0, 0.0))
	var target_pitch: float = clampf(atan2(h_bow - h_stern, 5.2) * 0.52 * scale, deg_to_rad(-10.0), deg_to_rad(10.0))
	var target_roll: float = clampf(atan2(h_stbd - h_port, 4.4) * 0.48 * scale, deg_to_rad(-10.0), deg_to_rad(10.0))
	var smooth_t: float = clampf(delta * 4.5, 0.0, 1.0)
	_surf_pitch = lerpf(_surf_pitch, target_pitch, smooth_t)
	_surf_roll = lerpf(_surf_roll, target_roll, smooth_t)


func _update_systems_and_resources(delta: float) -> void:
	# Gentle realistic power consumption based on active subsystems
	var drain: float = 0.025
	if state.floodlights_on:
		drain += 0.045
	if state.aux_spot_on:
		drain += 0.055
	if state.is_camera_powered():
		drain += 0.025
	if state.is_sonar_powered() and state.sonar_mode == 2:
		drain += 0.04
	if state.overdrive_enabled or Input.is_key_pressed(KEY_SHIFT):
		drain += 0.14
	drain += absf(state.throttle_lever) * 0.06
	state.battery_pct = maxf(0.0, state.battery_pct - drain * delta)

	# Oxygen depletes slowly at depth, refills automatically near surface (< 6 m)
	if state.depth_m < 6.0:
		state.oxygen_pct = minf(100.0, state.oxygen_pct + 8.0 * delta)
		state.battery_pct = minf(100.0, state.battery_pct + 2.5 * delta)
	else:
		state.oxygen_pct = maxf(0.0, state.oxygen_pct - 0.045 * delta)

	# Crush depth hull stress beyond 320 m
	if state.depth_m > state.max_safe_depth_m + 20.0:
		var excess: float = (state.depth_m - (state.max_safe_depth_m + 20.0)) / 60.0
		state.hull_pct = maxf(0.0, state.hull_pct - (1.8 + excess * 4.0) * delta)

	# Periodic caution chime if depth or hull critical
	if state.is_master_caution():
		_alarm_timer += delta
		if _alarm_timer >= 3.2:
			_alarm_timer = 0.0
			_sfx_alarm.volume_db = -9.0 + linear_to_db(maxf(state.audio_level, 0.05))
			_sfx_alarm.play()
	else:
		_alarm_timer = 0.0


func _update_pilot_camera(delta: float) -> void:
	var target_pos: Vector3
	var target_rot: Vector3
	var target_fov: float

	_update_overhead_visibility()
	_crt_rig.set_inspecting(_focus_mode == "crt")
	match _focus_mode:
		"crt":
			# Look squarely at the glass. Leave room for the camera buttons at right.
			var panel := global_transform.affine_inverse() * _monitor.global_transform
			var size := get_viewport().get_visible_rect().size
			var aspect := size.x / maxf(size.y, 1.0)
			var width := maxf(.252 * aspect, .31)
			var offset := clampf((width - .31) * .5, 0, .04)
			target_pos = panel * Vector3(offset, 0, .33)
			target_rot = panel.basis.get_euler()
			target_fov = rad_to_deg(2.0 * atan(width / (aspect * .66)))
		"sonar":
			target_pos = Vector3(0.34, -0.22, -0.38)
			target_rot = Vector3(deg_to_rad(-24.0), deg_to_rad(-30.0), 0.0)
			target_fov = 44.0
		"overhead":
			target_pos = Vector3(0.0, 0.25, -0.44)
			target_rot = Vector3(deg_to_rad(20.0), 0.0, 0.0)
			target_fov = 52.0
		_:
			# Subtle underwater motion sway adds immersion without nausea
			var bob: float = sin(Time.get_ticks_msec() * 0.0014) * 0.005
			target_pos = (_normal_eye()) + Vector3.UP * bob
			target_rot = Vector3(_head_pitch, _head_yaw, 0.0)
			target_fov = _normal_fov()

	var t: float = clampf(delta * 9.0, 0.0, 1.0)
	_pilot_cam.position = _pilot_cam.position.lerp(target_pos, t)
	_pilot_cam.rotation.x = lerpf(_pilot_cam.rotation.x, target_rot.x, t)
	_pilot_cam.rotation.y = lerpf(_pilot_cam.rotation.y, target_rot.y, t)
	_pilot_cam.fov = lerpf(_pilot_cam.fov, target_fov, t)


func _update_cockpit_raycast(point := get_viewport().get_mouse_position()) -> void:
	if assisted_piloting and _rmb_looking:
		_set_hovered(null)
		return
	if _dragging_ctrl != null:
		_set_hovered(_dragging_ctrl)
		return
	if _crosshair_mode:
		point = get_viewport().get_visible_rect().get_center()
	_set_hovered(_control_at(point))


# Test the existing boxes in their own coordinates. This works during input
# dispatch even when the physics space is locked or the helm has just moved.
func _control_at(point: Vector2) -> CockpitInteractable:
	var origin := _pilot_cam.project_ray_origin(point)
	var end := origin + _pilot_cam.project_ray_normal(point) * 3.0
	var closest := 9.0
	var selected: CockpitInteractable
	for target in _targets:
		if target.disabled or not target.is_visible_in_tree():
			continue
		var size := (target.shape as BoxShape3D).size
		var local := target.global_transform.affine_inverse()
		var hit: Variant = AABB(-size * 0.5, size).intersects_segment(local * origin, local * end)
		if hit != null:
			var distance := origin.distance_squared_to(target.to_global(hit))
			if distance < closest:
				closest = distance
				selected = target.get_parent() as CockpitInteractable
	return selected


func _set_hovered(ctrl: CockpitInteractable) -> void:
	if _hovered != ctrl:
		if _hovered != null:
			_hovered.set_hovered(false)
		_hovered = ctrl
		if _hovered != null:
			_hovered.set_hovered(true)

	if _tooltip_panel != null and _tooltip_label != null:
		if _hovered != null and not (_focus_mode == "crt" and _hovered.control_id == "crt_focus"):
			_tooltip_label.text = _hovered.get_tooltip()
			_tooltip_panel.visible = true
		else:
			_tooltip_panel.visible = false


func _update_audio_and_hud(delta: float) -> void:
	# Modulate submarine ambient hum pitch & loudness with speed & silent running
	if _ambience != null:
		var spd_f: float = clampf(state.speed_mps / max_forward_speed, 0.0, 1.5)
		var target_pitch: float = lerpf(0.86, 1.32, spd_f) * (0.78 if state.silent_running else 1.0)
		_ambience.pitch_scale = lerpf(_ambience.pitch_scale, target_pitch, clampf(delta * 4.0, 0.0, 1.0))
		var silent_db: float = -7.0 if state.silent_running else 0.0
		var vol: float = -15.0 + spd_f * 4.5 + silent_db + linear_to_db(maxf(state.audio_level, 0.03))
		_ambience.volume_db = lerpf(_ambience.volume_db, vol, clampf(delta * 4.0, 0.0, 1.0))

	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and _toast_panel != null:
			_toast_panel.visible = false

	var floor_alt: float = -1.0
	var biome_str: String = ""
	if _seafloor != null:
		var floor_y: float = _seafloor.sample_height(global_position.x, global_position.z)
		floor_alt = maxf(0.0, global_position.y - floor_y)
		biome_str = _seafloor.get_biome_name_at(global_position.x, global_position.z)
		if _silt_kickup != null:
			var speed_factor: float = clampf((velocity.length() + absf(state.throttle_lever) * 2.5) / 5.0, 0.0, 1.0)
			var near_floor: float = 1.0 - smoothstep(1.2, 5.2, floor_alt)
			var kick: float = near_floor * speed_factor
			_silt_kickup.emitting = (not _is_surfaced) and kick > 0.08
			_silt_kickup.amount_ratio = clampf(kick, 0.1, 1.0)

	if _status_label != null:
		var fps: int = int(Engine.get_frames_per_second())
		var dep_str: String = "SURFACE" if _is_surfaced else "DEP %.1fm" % state.depth_m
		var extra: String = ""
		if floor_alt >= 0.0:
			extra = "  |  ALT %.0fm (%s)" % [floor_alt, biome_str]
		_status_label.text = (
			"SUBMERSIBLE MK-II  |  %d FPS  |  %s%s  |  HDG %03d°  |  SPD %.1f m/s  |  %s" % [
				fps,
				dep_str,
				extra,
				int(round(state.heading_deg)) % 360,
				state.speed_mps,
				SubmarineState.CAMERA_NAMES[state.active_camera],
			]
		)


func _show_toast(msg: String) -> void:
	if _toast_label != null and _toast_panel != null:
		_toast_label.text = msg
		_toast_panel.visible = true
		_toast_timer = 2.8


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "CockpitHUD"
	add_child(_hud_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(root)

	# Tiny center crosshair (only shown in Tab Crosshair Mode)
	_crosshair_dot = ColorRect.new()
	_crosshair_dot.size = Vector2(5, 5)
	_crosshair_dot.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair_dot.offset_left = -2.5
	_crosshair_dot.offset_top = -2.5
	_crosshair_dot.color = Color(0.62, 0.95, 0.85, 0.85)
	_crosshair_dot.visible = false
	_crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_crosshair_dot)

	# Compact top-left status + quick Surface Ship toggle button
	var top_bar := HBoxContainer.new()
	top_bar.position = Vector2(14, 12)
	top_bar.add_theme_constant_override("separation", 10)
	root.add_child(top_bar)

	var status_panel := _make_panel()
	top_bar.add_child(status_panel)
	var sm := MarginContainer.new()
	sm.add_theme_constant_override("margin_left", 10)
	sm.add_theme_constant_override("margin_right", 10)
	sm.add_theme_constant_override("margin_top", 5)
	sm.add_theme_constant_override("margin_bottom", 5)
	status_panel.add_child(sm)
	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 12)
	_status_label.add_theme_color_override("font_color", Color(0.76, 0.90, 0.92))
	sm.add_child(_status_label)

	_surf_btn = Button.new()
	_surf_btn.focus_mode = Control.FOCUS_NONE
	_surf_btn.text = "Recover to Ship [F9]" if _ocean != null else "Surface Ship [F9]"
	_surf_btn.add_theme_font_size_override("font_size", 12)
	_surf_btn.pressed.connect(_request_recover)
	top_bar.add_child(_surf_btn)

	# Center-bottom diegetic hover tooltip for cockpit controls
	_tooltip_panel = _make_panel()
	_tooltip_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tooltip_panel.offset_left = -230
	_tooltip_panel.offset_right = 230
	_tooltip_panel.offset_top = -94
	_tooltip_panel.offset_bottom = -60
	_tooltip_panel.visible = false
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_tooltip_panel)

	var tm := MarginContainer.new()
	tm.add_theme_constant_override("margin_left", 12)
	tm.add_theme_constant_override("margin_right", 12)
	tm.add_theme_constant_override("margin_top", 5)
	tm.add_theme_constant_override("margin_bottom", 5)
	_tooltip_panel.add_child(tm)
	_tooltip_label = Label.new()
	_tooltip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tooltip_label.add_theme_font_size_override("font_size", 13)
	_tooltip_label.add_theme_color_override("font_color", Color(0.95, 0.92, 0.72))
	tm.add_child(_tooltip_label)

	# Top-center transient status toast
	_toast_panel = _make_panel()
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast_panel.offset_left = -240
	_toast_panel.offset_right = 240
	_toast_panel.offset_top = 54
	_toast_panel.offset_bottom = 86
	_toast_panel.visible = false
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_toast_panel)

	var tsm := MarginContainer.new()
	tsm.add_theme_constant_override("margin_left", 12)
	tsm.add_theme_constant_override("margin_right", 12)
	tsm.add_theme_constant_override("margin_top", 5)
	tsm.add_theme_constant_override("margin_bottom", 5)
	_toast_panel.add_child(tsm)
	_toast_label = Label.new()
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 13)
	_toast_label.add_theme_color_override("font_color", Color(0.62, 0.98, 0.78))
	tsm.add_child(_toast_label)

	# Bottom compact keybind strip (toggle with H)
	_hints_panel = _make_panel()
	_hints_panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hints_panel.offset_left = -520
	_hints_panel.offset_right = 520
	_hints_panel.offset_top = -42
	_hints_panel.offset_bottom = -12
	_hints_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hints_panel)

	var hm := MarginContainer.new()
	hm.add_theme_constant_override("margin_left", 12)
	hm.add_theme_constant_override("margin_right", 12)
	hm.add_theme_constant_override("margin_top", 5)
	hm.add_theme_constant_override("margin_bottom", 5)
	_hints_panel.add_child(hm)
	var hlbl := Label.new()
	hlbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hints_label = hlbl
	_update_hint_text()
	hlbl.add_theme_font_size_override("font_size", 11)
	hlbl.add_theme_color_override("font_color", Color(0.68, 0.80, 0.84))
	hm.add_child(hlbl)

	# Text and decorative margins must pass mouse events to the cockpit.
	for child in root.find_children("*", "Control", true, false):
		if child != _surf_btn:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _update_hint_text() -> void:
	if _hints_label == null:
		return
	_hints_label.text = ("Hold RMB + Mouse to Drive • Release to Hold View • Q/E Dive/Rise • C Cockpit • V Focus • F8 Manual • H Hide" if assisted_piloting else "W/S Throttle • A/D Turn • Q/E Ballast • Tab Aim • RMB Look • C Cockpit • V Focus • F8 Assist • H Hide")


func _make_panel() -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.03, 0.06, 0.08, 0.76)
	s.border_color = Color(0.32, 0.50, 0.56, 0.38)
	s.set_border_width_all(1)
	s.set_corner_radius_all(5)
	p.add_theme_stylebox_override("panel", s)
	return p

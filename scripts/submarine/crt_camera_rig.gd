class_name CrtCameraRig
extends Node3D

## All four cameras share one 4:3 render target. Reserve full resolution
## for the inspection view and for the frame recorded by the shutter.
const PREVIEW_SIZE := Vector2i(640, 480)
const INSPECTION_SIZE := Vector2i(1440, 1080)
const UPDATE_INTERVAL: float = 1.0 / 30.0

var state: SubmarineState
var crt_material: ShaderMaterial

var _viewport: SubViewport
var _cameras: Array[Camera3D] = []
var _mounts: Array[Node3D] = []
var _overlay_label: Label
var _rec_dot: ColorRect
var _update_accum: float = 0.0
var _snap_flash: float = 0.0
var _reticle_h: ColorRect
var _reticle_v: ColorRect
var _inspecting := false
var _pending_number := 0
var _rec_blink: float = 0.0
var _active: bool = true


func setup(sub_state: SubmarineState, mat: ShaderMaterial, mount_parent: Node3D, exclude_layers: int = 0) -> void:
	state = sub_state
	crt_material = mat

	# Create 4 exterior camera mount nodes on the submarine hull
	_mounts.clear()
	_mounts.append(_make_mount(mount_parent, "ExtCamBow", Vector3(0.0, -0.35, -1.95), Vector3(-6.0, 0.0, 0.0)))
	_mounts.append(_make_mount(mount_parent, "ExtCamBelly", Vector3(0.0, -1.15, -0.35), Vector3(-84.0, 0.0, 0.0)))
	_mounts.append(_make_mount(mount_parent, "ExtCamStern", Vector3(0.0, 0.45, 2.35), Vector3(-8.0, 180.0, 0.0)))
	_mounts.append(_make_mount(mount_parent, "ExtCamMastZoom", Vector3(0.0, 1.35, -0.85), Vector3(-4.0, 0.0, 0.0)))

	_viewport = SubViewport.new()
	_viewport.name = "CrtSubViewport"
	_viewport.size = PREVIEW_SIZE
	_viewport.gui_disable_input = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.use_debanding = false
	add_child(_viewport)

	var fovs: Array[float] = [74.0, 82.0, 76.0, 34.0] # Cam 4 is telephoto zoom!
	_cameras.clear()
	for i in range(4):
		var cam := Camera3D.new()
		cam.name = "CrtCam%d" % i
		# Never sample this viewport's own monitor in an exterior feed.
		cam.cull_mask &= ~exclude_layers
		cam.fov = fovs[i]
		cam.near = 0.15
		cam.far = 1200.0
		cam.current = (i == state.active_camera)
		_viewport.add_child(cam)
		cam.global_transform = _mounts[i].global_transform
		_cameras.append(cam)

	_build_crt_overlay()

	if crt_material != null:
		crt_material.set_shader_parameter("feed_texture", _viewport.get_texture())

	state.state_changed.connect(_on_state_changed)
	state.photo_snap_requested.connect(_capture_evidence_photo)
	_apply_active_camera()


func _make_mount(parent: Node3D, node_name: String, pos: Vector3, rot_deg: Vector3) -> Node3D:
	var m := Node3D.new()
	m.name = node_name
	m.position = pos
	m.rotation_degrees = rot_deg
	parent.add_child(m)
	return m


func _build_crt_overlay() -> void:
	var ui := Control.new()
	ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	_viewport.add_child(ui)

	# Subtle corner framing brackets inside the CCTV feed
	_overlay_label = Label.new()
	_overlay_label.add_theme_color_override("font_outline_color", Color(0,0,0,.8))
	_overlay_label.add_theme_color_override("font_color", Color(0.86, 1.0, 0.92, 0.92))
	ui.add_child(_overlay_label)

	_rec_dot = ColorRect.new()
	_rec_dot.color = Color(1.0, 0.22, 0.18, 0.95)
	ui.add_child(_rec_dot)
	_reticle_h = ColorRect.new()
	_reticle_v = ColorRect.new()
	for line in [_reticle_h, _reticle_v]:
		line.color = Color(0.75, 1.0, 0.85, 0.45)
		ui.add_child(line)
	_layout_overlay()


func _layout_overlay() -> void:
	var size := Vector2(_viewport.size)
	var large := _viewport.size == INSPECTION_SIZE
	var margin := 44 if large else 22
	var dot := 16 if large else 9
	_overlay_label.position = Vector2(margin, margin)
	_overlay_label.add_theme_font_size_override("font_size", 28 if large else 16)
	_overlay_label.add_theme_constant_override("outline_size", 5 if large else 3)
	_rec_dot.position = Vector2(size.x - margin - dot, margin)
	_rec_dot.size = Vector2.ONE * dot
	_reticle_h.size = Vector2(60, 2) if large else Vector2(30, 2)
	_reticle_v.size = Vector2(_reticle_h.size.y, _reticle_h.size.x)
	for line in [_reticle_h, _reticle_v]:
		line.position = (size - line.size) * .5


func set_active(enabled: bool) -> void:
	_active = enabled
	set_process(enabled)
	if _viewport == null:
		return
	if enabled:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	else:
		_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED


func set_inspecting(enabled: bool) -> void:
	if enabled == _inspecting:
		return
	_inspecting = enabled
	_sync_resolution()


func _sync_resolution() -> void:
	var size := INSPECTION_SIZE if _inspecting or _pending_number > 0 else PREVIEW_SIZE
	if size != _viewport.size:
		_viewport.size = size
		_layout_overlay()
		if _active:
			_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _on_state_changed(key: String) -> void:
	if key == "active_camera":
		_apply_active_camera()


func _apply_active_camera() -> void:
	var idx: int = clampi(state.active_camera, 0, _cameras.size() - 1)
	for i in range(_cameras.size()):
		_cameras[i].current = (i == idx)
	if _viewport != null and _active:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _process(delta: float) -> void:
	if not _active or state == null or _viewport == null:
		return

	# Keep SubViewport cameras locked onto the submarine's exterior mount transforms
	for i in range(mini(_cameras.size(), _mounts.size())):
		_cameras[i].global_transform = _mounts[i].global_transform

	var powered: bool = state.is_camera_powered()
	if _snap_flash > 0.0:
		_snap_flash = maxf(0.0, _snap_flash - delta * 4.5)

	if crt_material != null:
		crt_material.set_shader_parameter("power_on", 1.0 if powered else 0.0)
		crt_material.set_shader_parameter("display_mode", state.crt_display_mode)
		crt_material.set_shader_parameter("snap_flash", _snap_flash)
		var depth_static: float = lerpf(.008, .028, clampf(state.depth_m / 400.0, 0.0, 1.0))
		crt_material.set_shader_parameter("static_amount", depth_static)

	if not powered:
		return

	_rec_blink += delta
	if _rec_dot != null:
		_rec_dot.visible = fmod(_rec_blink, 1.2) < 0.72

	if _overlay_label != null:
		var cam_name: String = SubmarineState.CAMERA_NAMES[state.active_camera]
		var mode_name: String = SubmarineState.CRT_MODE_NAMES[state.crt_display_mode]
		_overlay_label.text = "%s  [%s]\nDEP %5.1fm  HDG %03d°  IMG #%02d" % [
			cam_name,
			mode_name,
			state.depth_m,
			int(round(state.heading_deg)) % 360,
			maxi(state.photo_count, _pending_number),
		]

	# Refresh CRT at 30 Hz (smooth CCTV look while keeping laptop GPU fast)
	_update_accum += delta
	if _update_accum >= UPDATE_INTERVAL:
		_update_accum = fmod(_update_accum, UPDATE_INTERVAL)
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _capture_evidence_photo() -> void:
	if _viewport == null or not state.is_camera_powered() or _pending_number > 0:
		return
	var dir := "user://photos"
	var number := state.photo_count + 1
	var path := "%s/dive_img_%03d_cam%d.png" % [dir, number, state.active_camera + 1]
	while FileAccess.file_exists(path):
		number += 1
		path = "%s/dive_img_%03d_cam%d.png" % [dir, number, state.active_camera + 1]
	_pending_number = number
	var camera := state.active_camera
	_snap_flash = 1.0
	_sync_resolution()
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	# Resizing invalidates the previous frame. Read only after the camera drew.
	await RenderingServer.frame_post_draw
	var image: Image = _viewport.get_texture().get_image()
	_pending_number = 0
	_sync_resolution()
	if camera != state.active_camera or image == null or image.get_size() != INSPECTION_SIZE:
		state.status_toast.emit("CAMERA FRAME UNAVAILABLE")
		return
	var err := DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	if err == OK:
		err = image.save_png(path)
	if err != OK:
		state.status_toast.emit("PHOTO SAVE FAILED — " + error_string(err))
		return
	state.photo_count = number
	state.status_toast.emit("EVIDENCE SAVED: IMG #%03d (%s)" % [
		number, SubmarineState.CAMERA_NAMES[state.active_camera]])

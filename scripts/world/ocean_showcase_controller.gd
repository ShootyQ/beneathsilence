class_name OceanShowcaseController
extends Node3D

## Coordinates sky atmosphere, sun/moon lighting, compact bathymetric seabed,
## sea-state/time-of-day/quality presets, FPS readout, and collapsible nautical HUD.

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $SunLight
@onready var ocean: OceanSystem = $OceanSystem
@onready var ship: ResearchShip = $ResearchShip
@onready var submarine: SubmarineController = $Submarine
@onready var orbit_cam: OceanOrbitCamera = $OrbitCamera

var _sky: Sky
var _sky_material: ShaderMaterial
var _env: Environment
var _seafloor: SeafloorChunkManager
var _sun_shafts: UnderwaterSunShafts
var _audio_mgr: AtmosphereAudioManager
var _fish_schools: FishSchoolManager
var _beacon_lights: Array[OmniLight3D] = []
var _sub_active: bool = false
var _last_submersion_t: float = 0.0

# Cached surface atmosphere state for seamless surface <-> underwater transitions
var _surface_fog_density: float = 0.00055
var _surface_fog_color: Color = Color(0.54, 0.68, 0.80)
var _surface_fog_aerial: float = 0.90
var _surface_fog_sky_affect: float = 0.15
var _surface_fog_sun_scatter: float = 0.30
var _surface_sun_dir: Vector3 = Vector3(0.45, 0.36, -0.82)
var _surface_sun_color: Color = Color(1.0, 0.97, 0.92)
var _surface_sun_energy: float = 1.9
var _surface_shadow_enabled: bool = true
var _godray_quality_scale: float = 1.0

# HUD nodes
var _hud_layer: CanvasLayer
var _hud_root: Control
var _telemetry_label: Label
var _wave_slider: HSlider
var _chop_slider: HSlider
var _sun_slider: HSlider
var _waterline_slider: HSlider
var _scale_slider: HSlider
var _fog_slider: HSlider
var _hud_visible: bool = true

var _current_sea_state: String = "atlantic"
var _current_lighting: String = "atlantic"
var _current_quality: String = "balanced"
var _sun_azimuth_deg: float = -34.0
var _sun_elevation_deg: float = 21.0
var _fog_thickness: float = 0.16
var _is_fog_sea_state: bool = false
var _updating_sliders: bool = false


func _ready() -> void:
	_setup_environment()
	_setup_sun()
	_setup_seafloor_streamer()

	_sun_shafts = UnderwaterSunShafts.new()
	_sun_shafts.name = "UnderwaterSunShafts"
	add_child(_sun_shafts)

	_audio_mgr = AtmosphereAudioManager.new()
	_audio_mgr.name = "AtmosphereAudioManager"
	add_child(_audio_mgr)

	_fish_schools = FishSchoolManager.new()
	_fish_schools.name = "FishSchoolManager"
	add_child(_fish_schools)

	# Wire cross-references cleanly
	ship.set_ocean(ocean)
	ocean.set_ship_target(ship)
	ocean.set_mesh_focus_target(ship)
	orbit_cam.set_target_and_ocean(ship, ocean)

	if _seafloor != null:
		_seafloor.set_focus_target(ship)
		_seafloor.set_collision_enabled(false)

	if submarine != null:
		submarine.set_ocean(ocean)
		if _seafloor != null:
			submarine.set_seafloor(_seafloor)
		submarine.recover_requested.connect(_recover_submarine)
		submarine.set_active_control(false)

	if _fish_schools != null:
		_fish_schools.setup(submarine, _seafloor, ocean)
		_fish_schools.set_active(false)

	_build_hud()

	# Start in laptop-friendly Balanced quality with dramatic North Atlantic swell
	_apply_quality_preset("balanced")
	_apply_sea_state("atlantic")
	_apply_lighting_preset("atlantic")


func _process(delta: float) -> void:
	if _sub_active:
		_update_submarine_ocean_state()
		_update_poi_beacons()
		_update_atmosphere_audio(delta)
		return

	_last_submersion_t = 0.0
	_update_atmosphere_audio(delta)

	if _telemetry_label != null and ship != null:
		var fps: int = int(Engine.get_frames_per_second())
		var kts: float = ship.get_speed_knots()
		var hdg: float = ship.get_heading_degrees()
		var thr_pct: int = roundi(ship.throttle * 100.0)
		var cam_name: String = orbit_cam.get_current_preset_name()
		var depth_here: float = 0.0
		var biome_here: String = ""
		if _seafloor != null:
			depth_here = maxf(0.0, -_seafloor.sample_height(ship.global_position.x, ship.global_position.z))
			biome_here = _seafloor.get_biome_name_at(ship.global_position.x, ship.global_position.z)
		_telemetry_label.text = (
			"R/V SAVVY  |  %d FPS  |  %s\n" % [fps, _current_quality.to_upper()]
			+ "SPD  %5.1f kts    HDG  %03d°    THR  %+d%%\n" % [kts, int(round(hdg)) % 360, thr_pct]
			+ "CAM  %s    DEPTH  %.0fm  (%s)" % [
				cam_name,
				depth_here,
				biome_here,
			]
		)


func _update_atmosphere_audio(delta: float) -> void:
	if _audio_mgr == null:
		return
	var ship_thr: float = ship.throttle if ship != null else 0.0
	var ship_spd_r: float = clampf(absf(ship.get_forward_speed()) / maxf(ship.max_ahead_speed, 0.1), 0.0, 1.0) if ship != null else 0.0
	var cam_dist: float = orbit_cam.global_position.distance_to(ship.global_position) if (orbit_cam != null and ship != null) else 44.0
	var sub_ship_dist: float = submarine.global_position.distance_to(ship.global_position) if (submarine != null and ship != null) else 999.0
	var depth_m: float = submarine.state.depth_m if submarine != null else 0.0
	var sub_audio_lvl: float = submarine.state.audio_level if submarine != null else 0.75
	var silent_run: bool = submarine.state.silent_running if submarine != null else false

	_audio_mgr.update_ocean_world(
		delta,
		_sub_active,
		ship_thr,
		ship_spd_r,
		cam_dist,
		sub_ship_dist,
		_last_submersion_t,
		depth_m,
		sub_audio_lvl,
		silent_run
	)


func _unhandled_input(event: InputEvent) -> void:
	if _sub_active:
		# While inside the submarine, allow F1-F4 sky/lighting changes; 1-4, H, and F9 belong to Cockpit 07
		if event is InputEventKey:
			var sub_ke := event as InputEventKey
			if not sub_ke.pressed or sub_ke.echo:
				return
			match sub_ke.keycode:
				KEY_F1:
					_apply_lighting_preset("atlantic")
				KEY_F2:
					_apply_lighting_preset("golden")
				KEY_F3:
					_apply_lighting_preset("noon")
				KEY_F4:
					_apply_lighting_preset("night")
		return

	if event.is_action_pressed("toggle_hud"):
		_hud_visible = not _hud_visible
		if _hud_root != null:
			_hud_root.visible = _hud_visible
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed or ke.echo:
			return
		match ke.keycode:
			KEY_1:
				_apply_sea_state("calm")
			KEY_2:
				_apply_sea_state("atlantic")
			KEY_3:
				_apply_sea_state("gale")
			KEY_4:
				_apply_sea_state("fog")
			KEY_F1:
				_apply_lighting_preset("atlantic")
			KEY_F2:
				_apply_lighting_preset("golden")
			KEY_F3:
				_apply_lighting_preset("noon")
			KEY_F4:
				_apply_lighting_preset("night")
			KEY_F9:
				get_viewport().set_input_as_handled()
				_launch_submarine()


func _launch_submarine() -> void:
	if submarine == null or _sub_active:
		return
	_sub_active = true
	ship.set_controls_enabled(false)
	orbit_cam.set_active(false)
	if _hud_layer != null:
		_hud_layer.visible = false
	ocean.set_mesh_focus_target(submarine)
	if _seafloor != null:
		_seafloor.set_focus_target(submarine)
		_seafloor.set_collision_enabled(true)
	submarine.launch_from_ship(ship)
	if _fish_schools != null:
		_fish_schools.recenter_around(submarine.global_position)
		_fish_schools.set_active(true)
	_update_submarine_ocean_state()


func _recover_submarine() -> void:
	if submarine == null or not _sub_active:
		return
	_sub_active = false
	submarine.set_active_control(false)
	ocean.set_submarine_cutout(Vector3(0.0, -999.0, 0.0), 0.0, 0.0)
	ocean.set_mesh_focus_target(ship)
	if _seafloor != null:
		_seafloor.set_focus_target(ship)
		_seafloor.set_collision_enabled(false)
	if _sun_shafts != null:
		_sun_shafts.visible = false
	if _fish_schools != null:
		_fish_schools.set_active(false)
	_restore_surface_environment()
	ship.set_controls_enabled(true)
	orbit_cam.set_active(true)
	if _hud_layer != null:
		_hud_layer.visible = true


func _restore_surface_environment() -> void:
	if _env == null:
		return
	_env.background_mode = Environment.BG_SKY
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.ambient_light_energy = 1.0
	_env.tonemap_exposure = 1.0
	_env.tonemap_white = 8.0
	_env.fog_density = _surface_fog_density
	_env.fog_light_color = _surface_fog_color
	_env.fog_aerial_perspective = _surface_fog_aerial
	_env.fog_sky_affect = _surface_fog_sky_affect
	_env.fog_sun_scatter = _surface_fog_sun_scatter
	if sun_light != null:
		sun_light.light_color = _surface_sun_color
		sun_light.light_energy = _surface_sun_energy
		sun_light.shadow_enabled = _surface_shadow_enabled


func _update_submarine_ocean_state() -> void:
	if submarine == null or ocean == null or _env == null:
		return

	var eye_pos: Vector3 = submarine.get_pilot_eye_world_position()
	var wave_y: float = ocean.get_wave_height(eye_pos)
	var eye_submersion: float = wave_y - eye_pos.y
	var sub_t: float = clampf((eye_submersion + 0.08) / 0.55, 0.0, 1.0)
	_last_submersion_t = sub_t

	# Keep the first-person cabin dry while riding/crossing waves, then restore full unbroken
	# Snell's Window ceiling once submerged well below the troughs.
	var cabin_center: Vector3 = submarine.to_global(Vector3(0.0, 0.0, -0.15))
	var cutout_radius: float = 0.0
	if absf(eye_pos.y - wave_y) < 3.4 and eye_submersion < 1.85:
		var fade_out: float = 1.0 - smoothstep(1.15, 1.85, eye_submersion)
		cutout_radius = 1.38 * fade_out
	ocean.set_submarine_cutout(cabin_center, cutout_radius, sub_t)

	if _sun_shafts != null:
		_sun_shafts.update_lighting(
			eye_pos,
			wave_y,
			_surface_sun_dir,
			_surface_sun_color,
			_surface_sun_energy,
			sub_t,
			_fog_thickness,
			_godray_quality_scale
		)

	if sub_t <= 0.02:
		_restore_surface_environment()
		return

	var depth: float = maxf(0.0, eye_submersion)
	var sun_day: float = smoothstep(-0.06, 0.22, _surface_sun_dir.y) * clampf(_surface_sun_energy * 0.58, 0.15, 1.15)
	var shallow_t: float = 1.0 - smoothstep(4.0, 32.0, depth)
	var twilight_t: float = clampf(depth / 115.0, 0.0, 1.0)
	var abyss_t: float = clampf((depth - 85.0) / 165.0, 0.0, 1.0)

	# Rich sunlit shallow emerald-teal -> moody twilight navy -> pitch-black abyss
	var sunlit_col := Color(0.030, 0.135, 0.175).lerp(Color(0.045, 0.145, 0.165), clampf((10.0 - _sun_elevation_deg) / 14.0, 0.0, 0.5))
	var night_shallow := Color(0.008, 0.026, 0.040)
	var shallow_col: Color = night_shallow.lerp(sunlit_col, sun_day)
	var mid_col := Color(0.008, 0.032, 0.050)
	var deep_col := Color(0.002, 0.007, 0.014)
	var uw_col: Color = shallow_col.lerp(mid_col, twilight_t).lerp(deep_col, abyss_t)
	var uw_fog_density: float = lerpf(0.014, 0.032, abyss_t)
	var uw_ambient_energy: float = lerpf(lerpf(0.24, 0.68, sun_day), 0.08, clampf(depth / 170.0, 0.0, 1.0))

	if sub_t > 0.45:
		_env.background_mode = Environment.BG_COLOR
		_env.background_color = uw_col
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_env.ambient_light_color = uw_col.lightened(0.16)
		_env.ambient_light_energy = uw_ambient_energy
	else:
		_env.background_mode = Environment.BG_SKY
		_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		_env.ambient_light_energy = lerpf(1.0, uw_ambient_energy, sub_t / 0.45)

	_env.fog_density = lerpf(_surface_fog_density, uw_fog_density, sub_t)
	_env.fog_light_color = _surface_fog_color.lerp(uw_col.lightened(0.07), sub_t)
	_env.fog_aerial_perspective = lerpf(_surface_fog_aerial, 0.0, sub_t)
	_env.fog_sky_affect = lerpf(_surface_fog_sky_affect, 1.0, sub_t)
	# Zero-cost native Tyndall sun halo when looking toward the sunlit surface underwater!
	var uw_sun_scatter: float = 0.62 * sun_day * (1.0 - smoothstep(10.0, 75.0, depth))
	_env.fog_sun_scatter = lerpf(_surface_fog_sun_scatter, uw_sun_scatter, sub_t)

	if sun_light != null:
		# Warm golden-cyan right below waves -> vivid oceanic cyan -> dim twilight cobalt -> abyss
		var shallow_sun := _surface_sun_color.lerp(Color(0.38, 0.84, 0.92), 0.58)
		var deep_sun := Color(0.18, 0.46, 0.62)
		var uw_sun_col: Color = deep_sun.lerp(shallow_sun, shallow_t)
		var uw_sun_energy: float = lerpf(lerpf(0.18, 1.15, sun_day), 0.02, clampf(depth / 135.0, 0.0, 1.0))
		sun_light.light_color = _surface_sun_color.lerp(uw_sun_col, sub_t)
		sun_light.light_energy = lerpf(_surface_sun_energy, uw_sun_energy, sub_t)
		sun_light.shadow_enabled = _surface_shadow_enabled and (sub_t < 0.5)


func _update_poi_beacons() -> void:
	if _beacon_lights.is_empty():
		return
	var t_sec: float = Time.get_ticks_msec() * 0.001
	for i in range(_beacon_lights.size()):
		var b: OmniLight3D = _beacon_lights[i]
		var pulse: float = 0.25 + 0.75 * pow(maxf(0.0, sin(t_sec * 2.2 + float(i) * 1.9)), 4.0)
		b.light_energy = pulse * 3.8


func _setup_environment() -> void:
	var sky_shader: Shader = load("res://shaders/ocean_sky.gdshader") as Shader
	_sky_material = ShaderMaterial.new()
	_sky_material.shader = sky_shader

	_sky = Sky.new()
	_sky.sky_material = _sky_material
	# INCREMENTAL + 128 radiance avoids re-baking a 6-face HDR cubemap every frame (massive laptop GPU win)
	_sky.radiance_size = Sky.RADIANCE_SIZE_128
	_sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	_env = Environment.new()
	_env.background_mode = Environment.BG_SKY
	_env.sky = _sky
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	_env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	_env.ambient_light_sky_contribution = 1.0
	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 1.0
	_env.tonemap_white = 8.0

	_env.ssao_enabled = false
	_env.ssao_radius = 1.8
	_env.ssao_intensity = 1.15

	_env.glow_enabled = true
	_env.glow_intensity = 0.28
	_env.glow_strength = 0.68
	_env.glow_bloom = 0.06
	_env.glow_hdr_threshold = 1.2

	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_density = 0.00055
	_env.fog_aerial_perspective = 0.90
	_env.fog_sky_affect = 0.15

	world_env.environment = _env


func _setup_sun() -> void:
	sun_light.shadow_enabled = true
	# Exclude Cockpit 07 interior layer so its tuned cabin lighting stays atmospheric on the surface
	sun_light.light_cull_mask &= ~CockpitBuilder.Lighting.INTERIOR
	# 2 shadow cascades cover the ship cleanly at half the shadow render cost of 4 splits
	sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun_light.directional_shadow_max_distance = 180.0
	sun_light.shadow_bias = 0.05
	sun_light.shadow_normal_bias = 1.2


func _setup_seafloor_streamer() -> void:
	_seafloor = SeafloorChunkManager.new()
	_seafloor.name = "SeafloorChunkManager"
	add_child(_seafloor)
	_beacon_lights = _seafloor.get_beacon_lights()


func _apply_quality_preset(preset: String) -> void:
	_current_quality = preset
	var vp: Viewport = get_viewport()

	match preset:
		"laptop":
			vp.scaling_3d_scale = 0.65
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			_env.ssao_enabled = false
			_env.glow_enabled = false
			_surface_shadow_enabled = false
			_godray_quality_scale = 0.65
			sun_light.shadow_enabled = false
			_sky.radiance_size = Sky.RADIANCE_SIZE_128
		"balanced":
			vp.scaling_3d_scale = 0.85
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			_env.ssao_enabled = false
			_env.glow_enabled = true
			_surface_shadow_enabled = true
			_godray_quality_scale = 1.0
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
			_sky.radiance_size = Sky.RADIANCE_SIZE_128
		"high":
			vp.scaling_3d_scale = 1.0
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			_env.ssao_enabled = true
			_env.glow_enabled = true
			_surface_shadow_enabled = true
			_godray_quality_scale = 1.25
			sun_light.shadow_enabled = true
			sun_light.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			_sky.radiance_size = Sky.RADIANCE_SIZE_256

	_sync_sliders_from_state()


func _apply_sea_state(preset: String) -> void:
	_current_sea_state = preset
	_is_fog_sea_state = (preset == "fog")
	match preset:
		"calm":
			_fog_thickness = 0.12
		"atlantic":
			_fog_thickness = 0.18
		"gale":
			_fog_thickness = 0.42
		"fog":
			_fog_thickness = 0.88
	ocean.apply_sea_state(preset)
	_sync_atmosphere_and_sun()
	_sync_sliders_from_state()


func _apply_lighting_preset(preset: String) -> void:
	_current_lighting = preset
	match preset:
		"atlantic":
			_sun_elevation_deg = 21.0
			_sun_azimuth_deg = -34.0
			_sky_material.set_shader_parameter("cloud_coverage", 0.54)
			_sky_material.set_shader_parameter("cloud_density", 0.95)
			_sky_material.set_shader_parameter("haze_strength", 0.42)
			ocean.set_water_palette(
				Color(0.005, 0.022, 0.044),
				Color(0.022, 0.125, 0.155),
				Color(0.03, 0.34, 0.31),
				0.036
			)
		"golden":
			_sun_elevation_deg = 6.5
			_sun_azimuth_deg = -26.0
			_sky_material.set_shader_parameter("cloud_coverage", 0.48)
			_sky_material.set_shader_parameter("cloud_density", 0.88)
			_sky_material.set_shader_parameter("haze_strength", 0.58)
			ocean.set_water_palette(
				Color(0.006, 0.018, 0.036),
				Color(0.028, 0.115, 0.135),
				Color(0.06, 0.38, 0.28),
				0.032
			)
		"noon":
			_sun_elevation_deg = 54.0
			_sun_azimuth_deg = -45.0
			_sky_material.set_shader_parameter("cloud_coverage", 0.36)
			_sky_material.set_shader_parameter("cloud_density", 0.85)
			_sky_material.set_shader_parameter("haze_strength", 0.26)
			ocean.set_water_palette(
				Color(0.004, 0.028, 0.065),
				Color(0.02, 0.18, 0.22),
				Color(0.02, 0.38, 0.38),
				0.042
			)
		"night":
			_sun_elevation_deg = -14.0
			_sun_azimuth_deg = -20.0
			_sky_material.set_shader_parameter("cloud_coverage", 0.42)
			_sky_material.set_shader_parameter("cloud_density", 0.78)
			_sky_material.set_shader_parameter("haze_strength", 0.35)
			ocean.set_water_palette(
				Color(0.003, 0.010, 0.022),
				Color(0.010, 0.045, 0.065),
				Color(0.015, 0.11, 0.14),
				0.030
			)

	_sync_atmosphere_and_sun()
	_sync_sliders_from_state()


func _sync_atmosphere_and_sun() -> void:
	var elev_rad: float = deg_to_rad(_sun_elevation_deg)
	var azim_rad: float = deg_to_rad(_sun_azimuth_deg)

	# Vector pointing FROM the world TOWARD the sun
	var to_sun := Vector3(
		cos(elev_rad) * sin(azim_rad),
		sin(elev_rad),
		-cos(elev_rad) * cos(azim_rad)
	).normalized()
	_sky_material.set_shader_parameter("sky_sun_dir", to_sun)

	var is_night: bool = _sun_elevation_deg < -3.0
	var sunset_t: float = clampf(1.0 - absf(_sun_elevation_deg - 6.0) / 16.0, 0.0, 1.0)
	var day_t: float = clampf((_sun_elevation_deg + 4.0) / 24.0, 0.0, 1.0)
	var fog_t: float = clampf(_fog_thickness, 0.0, 1.0)

	if is_night:
		var moon_to := Vector3(-0.35, 0.32, -0.88).normalized()
		sun_light.look_at_from_position(moon_to * 50.0, Vector3.ZERO, Vector3.UP)
		_surface_sun_color = Color(0.58, 0.72, 0.96)
		_surface_sun_energy = lerpf(0.28, 0.12, fog_t)
	else:
		sun_light.look_at_from_position(to_sun * 50.0, Vector3.ZERO, Vector3.UP)
		var noon_col := Color(1.0, 0.97, 0.92)
		var warm_col := Color(1.0, 0.62, 0.34)
		_surface_sun_color = noon_col.lerp(warm_col, sunset_t)
		var base_energy: float = lerpf(0.95, 2.35, day_t)
		# Dense marine fog diffuses and dims direct sunlight
		base_energy *= lerpf(1.0, 0.32, pow(fog_t, 1.3))
		if _current_sea_state == "gale":
			base_energy *= 0.82
		_surface_sun_energy = base_energy

	# Nonlinear curve: 0.0 = crystal clear, 0.88 = dense horror mist (~85 m vis), 1.0 = pea-soup wall (~40 m)
	var fog_density: float = lerpf(0.00018, 0.036, pow(fog_t, 2.5))
	var overcast: float = clampf(maxf(0.12 if _current_sea_state != "gale" else 0.52, fog_t * 1.05), 0.0, 1.0)

	if fog_t > 0.55:
		_sky_material.set_shader_parameter("cloud_coverage", lerpf(0.54, 0.96, (fog_t - 0.55) / 0.45))
	_sky_material.set_shader_parameter("fog_overcast", overcast)

	_surface_fog_density = fog_density
	# Drop aerial perspective as fog gets thick so mist turns into an opaque ghostly blanket
	_surface_fog_aerial = lerpf(0.90, 0.04, smoothstep(0.35, 0.90, fog_t))
	_surface_fog_sky_affect = lerpf(0.16, 0.97, smoothstep(0.25, 0.88, fog_t))
	# Zero-cost golden/silver sun bloom through surface mist and fog
	_surface_fog_sun_scatter = 0.14 if is_night else lerpf(0.26, 0.56, maxf(sunset_t * 0.85, fog_t * 0.55))

	var fog_col: Color
	if is_night:
		fog_col = Color(0.030, 0.048, 0.072).lerp(Color(0.065, 0.088, 0.112), fog_t)
	else:
		var clear_col: Color = Color(0.54, 0.68, 0.80).lerp(Color(0.86, 0.56, 0.38), sunset_t * 0.75)
		var soup_col: Color = Color(0.46, 0.53, 0.58).lerp(Color(0.58, 0.50, 0.46), sunset_t * 0.45)
		fog_col = clear_col.lerp(soup_col, smoothstep(0.25, 0.80, fog_t))
	_surface_fog_color = fog_col

	var night_lamp_factor: float = clampf((10.0 - _sun_elevation_deg) / 16.0, 0.0, 1.0)
	# Automatically switch on navigation beacons and deck floodlights in thick fog
	night_lamp_factor = maxf(night_lamp_factor, smoothstep(0.45, 0.85, fog_t))
	ship.set_night_lights_factor(night_lamp_factor)

	var effective_sun_dir: Vector3 = Vector3(-0.35, 0.32, -0.88).normalized() if is_night else to_sun
	_surface_sun_dir = to_sun if not is_night else Vector3(0.0, -0.35, -0.94).normalized()
	ocean.set_sun_state(effective_sun_dir, _surface_sun_color, _surface_sun_energy)
	if _seafloor != null:
		_seafloor.set_sun_state(_surface_sun_dir, _surface_sun_color, _surface_sun_energy)

	if _sub_active:
		_update_submarine_ocean_state()
	else:
		_restore_surface_environment()


func _sync_sliders_from_state() -> void:
	_updating_sliders = true
	if _wave_slider != null:
		_wave_slider.value = ocean.wave_height_scale
	if _chop_slider != null:
		_chop_slider.value = ocean.wave_choppiness
	if _sun_slider != null:
		_sun_slider.value = _sun_elevation_deg
	if _waterline_slider != null:
		_waterline_slider.value = ship.waterline_offset
	if _scale_slider != null:
		_scale_slider.value = get_viewport().scaling_3d_scale
	if _fog_slider != null:
		_fog_slider.value = _fog_thickness
	_updating_sliders = false


func _build_hud() -> void:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "OceanHUD"
	add_child(_hud_layer)

	_hud_root = Control.new()
	_hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.add_child(_hud_root)

	# Top-left telemetry & FPS card
	var tele_panel := _make_glass_panel()
	tele_panel.position = Vector2(18, 18)
	tele_panel.custom_minimum_size = Vector2(360, 74)
	_hud_root.add_child(tele_panel)

	var tele_margin := MarginContainer.new()
	tele_margin.add_theme_constant_override("margin_left", 14)
	tele_margin.add_theme_constant_override("margin_right", 14)
	tele_margin.add_theme_constant_override("margin_top", 10)
	tele_margin.add_theme_constant_override("margin_bottom", 10)
	tele_panel.add_child(tele_margin)

	_telemetry_label = Label.new()
	_telemetry_label.add_theme_font_size_override("font_size", 13)
	_telemetry_label.add_theme_color_override("font_color", Color(0.86, 0.93, 0.98))
	tele_margin.add_child(_telemetry_label)

	var dive_btn := Button.new()
	dive_btn.focus_mode = Control.FOCUS_NONE
	dive_btn.text = "Launch Sub [F9]"
	dive_btn.position = Vector2(390, 18)
	dive_btn.custom_minimum_size = Vector2(138, 34)
	dive_btn.add_theme_font_size_override("font_size", 12)
	dive_btn.pressed.connect(_launch_submarine)
	_hud_root.add_child(dive_btn)

	# Top-right Ocean, Atmosphere & Performance controls panel
	var ctrl_panel := _make_glass_panel()
	ctrl_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	ctrl_panel.offset_left = -298
	ctrl_panel.offset_top = 18
	ctrl_panel.offset_right = -18
	ctrl_panel.offset_bottom = 496
	_hud_root.add_child(ctrl_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	ctrl_panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	margin.add_child(vbox)

	vbox.add_child(_make_section_label("PERFORMANCE QUALITY"))
	var qual_row := HBoxContainer.new()
	qual_row.add_theme_constant_override("separation", 6)
	vbox.add_child(qual_row)
	_add_preset_button(qual_row, "Laptop", func(): _apply_quality_preset("laptop"))
	_add_preset_button(qual_row, "Balanced", func(): _apply_quality_preset("balanced"))
	_add_preset_button(qual_row, "High", func(): _apply_quality_preset("high"))

	_scale_slider = _add_labeled_slider(vbox, "Render Scale", 0.50, 1.00, 0.05, 0.85, func(v: float):
		if not _updating_sliders:
			get_viewport().scaling_3d_scale = v
	)

	vbox.add_child(_make_section_label("SEA STATE (1-4)"))
	var sea_row := HBoxContainer.new()
	sea_row.add_theme_constant_override("separation", 6)
	vbox.add_child(sea_row)
	_add_preset_button(sea_row, "Calm", func(): _apply_sea_state("calm"))
	_add_preset_button(sea_row, "Atlantic", func(): _apply_sea_state("atlantic"))
	_add_preset_button(sea_row, "Gale", func(): _apply_sea_state("gale"))
	_add_preset_button(sea_row, "Fog", func(): _apply_sea_state("fog"))

	vbox.add_child(_make_section_label("ATMOSPHERE (F1-F4)"))
	var sky_row := HBoxContainer.new()
	sky_row.add_theme_constant_override("separation", 6)
	vbox.add_child(sky_row)
	_add_preset_button(sky_row, "Morning", func(): _apply_lighting_preset("atlantic"))
	_add_preset_button(sky_row, "Sunset", func(): _apply_lighting_preset("golden"))
	_add_preset_button(sky_row, "Noon", func(): _apply_lighting_preset("noon"))
	_add_preset_button(sky_row, "Night", func(): _apply_lighting_preset("night"))

	_fog_slider = _add_labeled_slider(vbox, "Fog Thickness", 0.0, 1.0, 0.02, _fog_thickness, func(v: float):
		if not _updating_sliders:
			_fog_thickness = v
			_sync_atmosphere_and_sun()
	)
	_wave_slider = _add_labeled_slider(vbox, "Wave Height", 0.0, 2.2, 0.05, ocean.wave_height_scale, func(v: float):
		if not _updating_sliders:
			ocean.wave_height_scale = v
	)
	_chop_slider = _add_labeled_slider(vbox, "Choppiness", 0.0, 1.5, 0.05, ocean.wave_choppiness, func(v: float):
		if not _updating_sliders:
			ocean.wave_choppiness = v
	)
	_sun_slider = _add_labeled_slider(vbox, "Sun Elevation", -16.0, 70.0, 0.5, _sun_elevation_deg, func(v: float):
		if not _updating_sliders:
			_sun_elevation_deg = v
			_sync_atmosphere_and_sun()
	)
	_waterline_slider = _add_labeled_slider(vbox, "Ship Waterline", 1.2, 4.2, 0.05, ship.waterline_offset, func(v: float):
		if not _updating_sliders:
			ship.waterline_offset = v
	)

	# Bottom-left controls hint
	var hint_panel := _make_glass_panel()
	hint_panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint_panel.offset_left = 18
	hint_panel.offset_top = -48
	hint_panel.offset_right = 680
	hint_panel.offset_bottom = -16
	_hud_root.add_child(hint_panel)

	var hint_margin := MarginContainer.new()
	hint_margin.add_theme_constant_override("margin_left", 12)
	hint_margin.add_theme_constant_override("margin_right", 12)
	hint_margin.add_theme_constant_override("margin_top", 6)
	hint_margin.add_theme_constant_override("margin_bottom", 6)
	hint_panel.add_child(hint_margin)

	var hint := Label.new()
	hint.text = "W/S Throttle  •  A/D Rudder  •  Space Stop  •  Drag Orbit  •  Scroll Zoom  •  C Camera  •  H Hide HUD"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.85, 0.92))
	hint_margin.add_child(hint)


func _make_glass_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.04, 0.08, 0.12, 0.74)
	style.border_color = Color(0.32, 0.50, 0.64, 0.35)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_section_label(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.56, 0.76, 0.88))
	return lbl


func _add_preset_button(parent: HBoxContainer, label: String, callback: Callable) -> void:
	var btn := Button.new()
	btn.text = label
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 12)
	btn.pressed.connect(callback)
	parent.add_child(btn)


func _add_labeled_slider(
	parent: VBoxContainer,
	title: String,
	min_v: float,
	max_v: float,
	step_v: float,
	initial: float,
	on_change: Callable
) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = title
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.84, 0.91, 0.96))
	row.add_child(lbl)

	var val_lbl := Label.new()
	val_lbl.text = "%.2f" % initial
	val_lbl.add_theme_font_size_override("font_size", 12)
	val_lbl.add_theme_color_override("font_color", Color(0.62, 0.82, 0.92))
	row.add_child(val_lbl)

	var slider := HSlider.new()
	slider.min_value = min_v
	slider.max_value = max_v
	slider.step = step_v
	slider.value = initial
	slider.value_changed.connect(func(v: float):
		val_lbl.text = "%.2f" % v
		on_change.call(v)
	)
	parent.add_child(slider)
	return slider

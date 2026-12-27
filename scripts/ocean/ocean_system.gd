@tool
class_name OceanSystem
extends Node3D

## Manages the procedural GeoClipmap ocean mesh, Gerstner simulation clock, procedural
## micro-ripple normal/foam maps, sea-state presets, and live ship Kelvin wake trail.

const WAKE_CAPACITY: int = 12
const WAKE_LIFETIME: float = 14.0
const WAKE_MIN_SAMPLE_DIST: float = 6.0
const WAKE_MAX_SAMPLE_INTERVAL: float = 0.75

@export_range(0.0, 2.5, 0.05) var wave_height_scale: float = 1.0:
	set(value):
		wave_height_scale = value
		_sync_material_params()

@export_range(0.0, 1.6, 0.05) var wave_choppiness: float = 1.0:
	set(value):
		wave_choppiness = value
		_sync_material_params()

@export_range(0.0, 2.0, 0.05) var whitecap_intensity: float = 1.05:
	set(value):
		whitecap_intensity = value
		_sync_material_params()

@export_range(0.2, 1.2, 0.02) var whitecap_threshold: float = 0.64:
	set(value):
		whitecap_threshold = value
		_sync_material_params()

@export_range(0.0, 1.5, 0.05) var detail_normal_strength: float = 0.58:
	set(value):
		detail_normal_strength = value
		_sync_material_params()

@export_range(0.0, 2.5, 0.05) var sss_strength: float = 0.95:
	set(value):
		sss_strength = value
		_sync_material_params()

@export var ship_target_path: NodePath

var ocean_time: float = 0.0

var _mesh_instance: MeshInstance3D
var _material: ShaderMaterial
var _ship_node: Node3D
var _mesh_focus_target: Node3D
var _wake_entries: Array[Dictionary] = []
var _last_wake_pos: Vector2 = Vector2.ZERO
var _wake_timer: float = 0.0
var _has_last_wake: bool = false


func _ready() -> void:
	_setup_ocean_mesh()
	_setup_material()
	if not ship_target_path.is_empty():
		_ship_node = get_node_or_null(ship_target_path) as Node3D


func _process(delta: float) -> void:
	ocean_time += delta
	if _material == null:
		return

	_material.set_shader_parameter("ocean_time", ocean_time)

	if Engine.is_editor_hint():
		return

	if _ship_node == null and not ship_target_path.is_empty():
		_ship_node = get_node_or_null(ship_target_path) as Node3D

	var snap_target: Node3D = _mesh_focus_target if _mesh_focus_target != null else _ship_node
	if snap_target != null:
		_snap_mesh_to_target(snap_target.global_position)

	if _ship_node != null:
		_update_ship_wake(delta)


func set_ship_target(ship: Node3D) -> void:
	_ship_node = ship
	_wake_entries.clear()
	_has_last_wake = false


func set_mesh_focus_target(target: Node3D) -> void:
	_mesh_focus_target = target


func set_submarine_cutout(sub_transform: Transform3D, enabled: bool, cam_underwater: float) -> void:
	if _material == null:
		return
	var basis := sub_transform.basis.orthonormalized()
	_material.set_shader_parameter("sub_cabin_pos", sub_transform.origin)
	_material.set_shader_parameter("sub_cabin_right", basis.x)
	_material.set_shader_parameter("sub_cabin_up", basis.y)
	_material.set_shader_parameter("sub_cabin_back", basis.z)
	_material.set_shader_parameter("sub_cabin_enabled", enabled)
	_material.set_shader_parameter("cam_underwater", cam_underwater)


func set_sun_state(sun_dir: Vector3, sun_col: Color, energy: float) -> void:
	if _material == null:
		return
	_material.set_shader_parameter("sun_direction", sun_dir.normalized())
	_material.set_shader_parameter("sun_color", Vector3(sun_col.r, sun_col.g, sun_col.b))
	_material.set_shader_parameter("sun_energy", energy)


func set_water_palette(deep_col: Color, shallow_col: Color, sss_col: Color, roughness_val: float) -> void:
	if _material == null:
		return
	_material.set_shader_parameter("deep_water_color", Vector3(deep_col.r, deep_col.g, deep_col.b))
	_material.set_shader_parameter("shallow_water_color", Vector3(shallow_col.r, shallow_col.g, shallow_col.b))
	_material.set_shader_parameter("sss_color", Vector3(sss_col.r, sss_col.g, sss_col.b))
	_material.set_shader_parameter("base_roughness", roughness_val)


func set_water_optics(clarity: float, daylight: float) -> void:
	if _material == null:
		return
	var clear := clampf(clarity, 0.0, 1.0)
	_material.set_shader_parameter("water_clarity", clear)
	_material.set_shader_parameter("marine_daylight", clampf(daylight, 0.0, 1.0))
	_material.set_shader_parameter("absorption_coeff", Vector3(0.32, 0.15, 0.10).lerp(Vector3(0.075, 0.035, 0.026), clear))


func apply_sea_state(preset: String) -> void:
	match preset:
		"calm":
			wave_height_scale = 0.35
			wave_choppiness = 0.45
			whitecap_intensity = 0.25
			whitecap_threshold = 0.56
			detail_normal_strength = 0.32
			sss_strength = 0.65
		"atlantic":
			wave_height_scale = 1.0
			wave_choppiness = 1.0
			whitecap_intensity = 1.05
			whitecap_threshold = 0.64
			detail_normal_strength = 0.58
			sss_strength = 0.95
		"gale":
			wave_height_scale = 1.75
			wave_choppiness = 1.35
			whitecap_intensity = 1.55
			whitecap_threshold = 0.74
			detail_normal_strength = 0.88
			sss_strength = 1.15
		"fog":
			wave_height_scale = 0.78
			wave_choppiness = 0.85
			whitecap_intensity = 0.72
			whitecap_threshold = 0.62
			detail_normal_strength = 0.48
			sss_strength = 0.45
	_sync_material_params()


func sample_wave_height_and_normal(world_xz: Vector2) -> Dictionary:
	return OceanWaves.sample_height_and_normal(
		world_xz,
		ocean_time,
		wave_height_scale,
		wave_choppiness
	)


func get_wave_height(world_pos: Vector3) -> float:
	var res: Dictionary = sample_wave_height_and_normal(Vector2(world_pos.x, world_pos.z))
	return res["height"]


func _setup_ocean_mesh() -> void:
	_mesh_instance = get_node_or_null("OceanSurfaceMesh") as MeshInstance3D
	if _mesh_instance == null:
		_mesh_instance = MeshInstance3D.new()
		_mesh_instance.name = "OceanSurfaceMesh"
		add_child(_mesh_instance)

	_mesh_instance.mesh = OceanMeshBuilder.build_clipmap_mesh()
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Oversized AABB prevents frustum culling when large waves displace vertically
	_mesh_instance.custom_aabb = AABB(Vector3(-1650.0, -30.0, -1650.0), Vector3(3300.0, 60.0, 3300.0))


func _setup_material() -> void:
	var shader: Shader = load("res://shaders/ocean_water.gdshader") as Shader
	if shader == null:
		push_error("OceanSystem: Could not load res://shaders/ocean_water.gdshader")
		return

	_material = ShaderMaterial.new()
	_material.shader = shader

	# Seamless procedural normal & foam textures (256x256 keeps GPU cache & load times fast)
	_material.set_shader_parameter("normal_map_a", _make_normal_noise(101, 0.024, 4, 7.5))
	_material.set_shader_parameter("normal_map_b", _make_normal_noise(207, 0.052, 3, 5.5))
	_material.set_shader_parameter("foam_noise_tex", _make_foam_noise(319))

	_sync_material_params()
	_mesh_instance.material_override = _material


func _sync_material_params() -> void:
	if _material == null:
		return
	_material.set_shader_parameter("wave_height_scale", wave_height_scale)
	_material.set_shader_parameter("wave_choppiness", wave_choppiness)
	_material.set_shader_parameter("whitecap_intensity", whitecap_intensity)
	_material.set_shader_parameter("whitecap_threshold", whitecap_threshold)
	_material.set_shader_parameter("detail_normal_strength", detail_normal_strength)
	_material.set_shader_parameter("sss_strength", sss_strength)


func _make_normal_noise(seed_val: int, freq: float, octaves: int, bump: float) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = freq
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = octaves
	noise.fractal_lacunarity = 2.15
	noise.fractal_gain = 0.52

	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.seamless_blend_skirt = 0.25
	tex.as_normal_map = true
	tex.bump_strength = bump
	tex.generate_mipmaps = true
	tex.noise = noise
	return tex


func _make_foam_noise(seed_val: int) -> NoiseTexture2D:
	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_CELLULAR
	noise.cellular_distance_function = FastNoiseLite.DISTANCE_EUCLIDEAN
	noise.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	noise.frequency = 0.048
	noise.fractal_type = FastNoiseLite.FRACTAL_FBM
	noise.fractal_octaves = 3
	noise.fractal_lacunarity = 2.2
	noise.fractal_gain = 0.55

	var tex := NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.seamless_blend_skirt = 0.25
	tex.invert = true
	tex.generate_mipmaps = true
	tex.noise = noise
	return tex


func _snap_mesh_to_target(target_pos: Vector3) -> void:
	var snap: float = OceanMeshBuilder.SNAP_UNIT
	var sx: float = floor(target_pos.x / snap) * snap
	var sz: float = floor(target_pos.z / snap) * snap
	_mesh_instance.global_position = Vector3(sx, 0.0, sz)


func _update_ship_wake(delta: float) -> void:
	var ship_pos: Vector3 = _ship_node.global_position
	var fwd3: Vector3 = -_ship_node.global_transform.basis.z
	var fwd2 := Vector2(fwd3.x, fwd3.z)
	if fwd2.length_squared() > 0.0001:
		fwd2 = fwd2.normalized()
	else:
		fwd2 = Vector2(0.0, -1.0)

	var spd: float = 0.0
	if _ship_node.has_method("get_forward_speed"):
		spd = float(_ship_node.call("get_forward_speed"))

	_material.set_shader_parameter("ship_pos", ship_pos)
	_material.set_shader_parameter("ship_forward", fwd2)
	_material.set_shader_parameter("ship_speed", spd)

	# Age existing wake trail samples
	for i in range(_wake_entries.size() - 1, -1, -1):
		_wake_entries[i]["age"] += delta / WAKE_LIFETIME
		if _wake_entries[i]["age"] >= 1.0:
			_wake_entries.remove_at(i)

	# Drop a new wake sample at the stern when the ship moves
	var stern_xz := Vector2(ship_pos.x, ship_pos.z) - fwd2 * 16.5
	_wake_timer += delta
	var speed_norm: float = clampf(absf(spd) / 6.5, 0.0, 1.25)

	if speed_norm > 0.05:
		var moved_enough: bool = (not _has_last_wake) or (stern_xz.distance_to(_last_wake_pos) >= WAKE_MIN_SAMPLE_DIST)
		if moved_enough or _wake_timer >= WAKE_MAX_SAMPLE_INTERVAL:
			_wake_entries.push_front({
				"pos": stern_xz,
				"age": 0.0,
				"speed": speed_norm,
			})
			if _wake_entries.size() > WAKE_CAPACITY:
				_wake_entries.resize(WAKE_CAPACITY)
			_last_wake_pos = stern_xz
			_has_last_wake = true
			_wake_timer = 0.0

	# Pack wake buffer into uniform array of Vector4
	var packed: Array[Vector4] = []
	packed.resize(WAKE_CAPACITY)
	for i in range(WAKE_CAPACITY):
		if i < _wake_entries.size():
			var e: Dictionary = _wake_entries[i]
			var p: Vector2 = e["pos"]
			packed[i] = Vector4(p.x, p.y, float(e["age"]), float(e["speed"]))
		else:
			packed[i] = Vector4.ZERO

	_material.set_shader_parameter("wake_count", _wake_entries.size())
	_material.set_shader_parameter("wake_trail", packed)

class_name UnderwaterTestWorld
extends Node3D

## Compact, atmospheric underwater dive site for testing Cockpit 07:
##   - Hybrid smooth / domain-warped / ridged-jagged procedural seafloor with collision (for sub & sonar)
##   - Plunging abyssal trench (> 320 m depth) to test crush-depth gauge & warning alarms
##   - 4 sonar-detectable landmarks: Sunken Outpost Wreck, Ancient Monoliths, Hydrothermal Vents, Lost Probe
##   - Depth-graded exponential underwater fog

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var sun_light: DirectionalLight3D = $SurfaceLight
@onready var submarine: SubmarineController = $Submarine

var _env: Environment
var _sun_shafts: UnderwaterSunShafts
var _audio_mgr: AtmosphereAudioManager
var _fish_schools: FishSchoolManager
var _beacon_lights: Array[OmniLight3D] = []
var _noise_smooth := FastNoiseLite.new()
var _noise_warp := FastNoiseLite.new()
var _noise_ridge := FastNoiseLite.new()


func _ready() -> void:
	# Render at native window resolution, even after returning from the surface.
	var vp := get_viewport()
	vp.scaling_3d_scale = 1.0
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA

	_init_noise()
	_setup_underwater_environment()
	_build_seafloor_terrain()
	_build_sunken_wreck_outpost()
	_build_ancient_monoliths()
	_build_hydrothermal_vents()
	_build_lost_research_probe()
	_build_surface_ceiling()

	_sun_shafts = UnderwaterSunShafts.new()
	_sun_shafts.name = "UnderwaterSunShafts"
	add_child(_sun_shafts)

	_audio_mgr = AtmosphereAudioManager.new()
	_audio_mgr.name = "AtmosphereAudioManager"
	add_child(_audio_mgr)

	# Position submarine facing the looming sunken wreck silhouette through the underwater haze
	submarine.global_position = Vector3(0.0, -34.0, 0.0)

	_fish_schools = FishSchoolManager.new()
	_fish_schools.name = "FishSchoolManager"
	add_child(_fish_schools)
	_fish_schools.setup(submarine)
	_fish_schools.recenter_around(Vector3(0.0, -28.0, -22.0))


func _process(delta: float) -> void:
	if submarine == null or _env == null:
		return

	# Depth-graded underwater lighting & fog (surface teal -> twilight navy -> pitch-black abyss)
	var depth: float = submarine.state.depth_m
	var twilight_t: float = clampf(depth / 120.0, 0.0, 1.0)
	var abyss_t: float = clampf((depth - 90.0) / 170.0, 0.0, 1.0)

	var shallow_col := Color(0.024, 0.095, 0.125)
	var mid_col := Color(0.008, 0.032, 0.048)
	var deep_col := Color(0.002, 0.007, 0.014)

	var bg_col: Color = shallow_col.lerp(mid_col, twilight_t).lerp(deep_col, abyss_t)
	_env.background_color = bg_col
	_env.fog_light_color = bg_col.lightened(0.06)
	_env.fog_density = lerpf(0.016, 0.032, abyss_t)
	_env.fog_sun_scatter = 0.55 * (1.0 - smoothstep(10.0, 75.0, depth))
	_env.ambient_light_color = bg_col.lightened(0.14)
	_env.ambient_light_energy = lerpf(0.58, 0.09, clampf(depth / 180.0, 0.0, 1.0))

	if sun_light != null:
		sun_light.light_energy = lerpf(0.85, 0.02, clampf(depth / 140.0, 0.0, 1.0))

	if _sun_shafts != null:
		_sun_shafts.update_lighting(
			submarine.get_pilot_eye_world_position(),
			0.0,
			Vector3(0.35, 0.72, -0.58).normalized(),
			Color(0.88, 0.96, 1.0),
			1.4,
			1.0,
			0.15,
			1.0
		)

	if _audio_mgr != null:
		_audio_mgr.update_underwater_only(delta, depth, submarine.state.audio_level, submarine.state.silent_running)

	# Slow eerie pulse on submerged emergency beacons
	var t_sec: float = Time.get_ticks_msec() * 0.001
	for i in range(_beacon_lights.size()):
		var b: OmniLight3D = _beacon_lights[i]
		var pulse: float = 0.25 + 0.75 * pow(maxf(0.0, sin(t_sec * 2.2 + float(i) * 1.9)), 4.0)
		b.light_energy = pulse * 3.8


func _init_noise() -> void:
	_noise_smooth.seed = 7701
	_noise_smooth.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_smooth.frequency = 0.0065
	_noise_smooth.fractal_octaves = 4

	_noise_warp.seed = 7702
	_noise_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_warp.frequency = 0.012
	_noise_warp.fractal_octaves = 3

	_noise_ridge.seed = 7703
	_noise_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_ridge.frequency = 0.014
	_noise_ridge.fractal_octaves = 4


## Smooth curved terrain height function (rounded shelves, flowing swells, sweeping canyon).
func _sample_seafloor_y(x: float, z: float) -> float:
	# 1. Gentle domain warp creates organic flowing seabed curves
	var wx: float = x + _noise_warp.get_noise_2d(x, z) * 32.0
	var wz: float = z + _noise_warp.get_noise_2d(x + 140.0, z - 90.0) * 32.0

	# 2. Broad rounded rolling shelf
	var rounded: float = sin(_noise_smooth.get_noise_2d(wx, wz) * PI * 0.5) * 12.0

	# 3. Smoothly rounded rock mounds around outer basin (no sharp jagged ridges)
	var mound_raw: float = clampf(_noise_ridge.get_noise_2d(wx * 0.6, wz * 0.6) * 0.5 + 0.5, 0.0, 1.0)
	var mound: float = (smoothstep(0.22, 0.88, mound_raw) - 0.35) * 22.0

	var dist_center: float = Vector2(x, z + 50.0).length()
	var outer_mask: float = smoothstep(34.0, 138.0, dist_center)

	var y: float = -52.0 + rounded + mound * outer_mask

	# 4. Sweeping U-shaped abyssal canyon in the northern quadrant (z < -115)
	var trench_z: float = smoothstep(-105.0, -230.0, z)
	var trench_x: float = exp(-pow((x - 20.0) / 88.0, 2.0))
	y -= trench_z * trench_x * 285.0

	# Smooth curved silt pocket under the sunken wreck at (0, -56)
	var wreck_d: float = Vector2(x, z + 56.0).length()
	var wreck_flat: float = 1.0 - smoothstep(16.0, 44.0, wreck_d)
	y = lerpf(y, -50.0, wreck_flat)

	return y


func _setup_underwater_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.012, 0.042, 0.060)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.05, 0.14, 0.18)
	_env.ambient_light_energy = 0.42

	_env.tonemap_mode = Environment.TONE_MAPPER_AGX
	_env.tonemap_exposure = 1.05
	_env.tonemap_white = 6.0

	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	_env.fog_density = 0.020
	_env.fog_light_color = Color(0.018, 0.058, 0.078)
	_env.fog_sky_affect = 1.0

	_env.glow_enabled = true
	_env.glow_intensity = 0.35
	_env.glow_bloom = 0.08
	_env.glow_hdr_threshold = 1.0

	world_env.environment = _env

	if sun_light != null:
		sun_light.light_color = Color(0.32, 0.62, 0.72)
		sun_light.light_energy = 0.45
		sun_light.shadow_enabled = false


func _build_seafloor_terrain() -> void:
	var grid_n: int = 88
	var half_ext: float = 230.0
	var step: float = (half_ext * 2.0) / float(grid_n)

	var verts: Array[Vector3] = []
	var colors: Array[Color] = []
	verts.resize((grid_n + 1) * (grid_n + 1))
	colors.resize((grid_n + 1) * (grid_n + 1))

	for iz in range(grid_n + 1):
		var z: float = -half_ext + float(iz) * step
		for ix in range(grid_n + 1):
			var x: float = -half_ext + float(ix) * step
			var y: float = _sample_seafloor_y(x, z)
			var idx: int = iz * (grid_n + 1) + ix
			verts[idx] = Vector3(x, y, z)

			# Pack biome weights for seafloor_terrain.gdshader (r=sand, g=basalt, b=abyss, a=ao)
			var hx: float = _sample_seafloor_y(x + 2.5, z) - y
			var hz: float = _sample_seafloor_y(x, z + 2.5) - y
			var slope: float = clampf(Vector2(hx, hz).length() / 2.8, 0.0, 1.0)
			var depth_dark: float = clampf((-y - 45.0) / 190.0, 0.0, 1.0)
			colors[idx] = Color(1.0 - slope, slope, depth_dark, 0.90)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz in range(grid_n):
		for ix in range(grid_n):
			var i00: int = iz * (grid_n + 1) + ix
			var i10: int = i00 + 1
			var i01: int = i00 + (grid_n + 1)
			var i11: int = i01 + 1

			st.set_color(colors[i00]); st.add_vertex(verts[i00])
			st.set_color(colors[i10]); st.add_vertex(verts[i10])
			st.set_color(colors[i11]); st.add_vertex(verts[i11])

			st.set_color(colors[i00]); st.add_vertex(verts[i00])
			st.set_color(colors[i11]); st.add_vertex(verts[i11])
			st.set_color(colors[i01]); st.add_vertex(verts[i01])

	st.generate_normals()
	var mesh: ArrayMesh = st.commit()

	var body := StaticBody3D.new()
	body.name = "SeafloorTerrain"
	body.collision_layer = 1
	body.collision_mask = 0

	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/seafloor_terrain.gdshader") as Shader
	mat.set_shader_parameter("sand_albedo_tex", load("res://assets/textures/seafloor/sand_albedo.png"))
	mat.set_shader_parameter("sand_normal_tex", load("res://assets/textures/seafloor/sand_normal.png"))
	mat.set_shader_parameter("basalt_albedo_tex", load("res://assets/textures/seafloor/basalt_albedo.png"))
	mat.set_shader_parameter("basalt_normal_tex", load("res://assets/textures/seafloor/basalt_normal.png"))
	mat.set_shader_parameter("caustics_tex", load("res://assets/textures/seafloor/caustics.png"))
	mat.set_shader_parameter("sun_direction", Vector3(0.35, 0.72, -0.58).normalized())
	mat.set_shader_parameter("sun_energy", 1.1)
	mi.material_override = mat
	body.add_child(mi)

	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)


func _build_sunken_wreck_outpost() -> void:
	# Eerie rusted sunken structure/wreck looming ahead of the submarine just like the Cockpit 07 concept!
	var wreck := StaticBody3D.new()
	wreck.name = "POI_SunkenWreck"
	wreck.add_to_group("sonar_poi")
	wreck.collision_layer = 1
	wreck.position = Vector3(2.0, -49.5, -56.0)
	wreck.rotation_degrees = Vector3(4.0, -24.0, -9.0)
	add_child(wreck)

	var rust_mat := StandardMaterial3D.new()
	rust_mat.albedo_texture = load("res://assets/textures/cockpit/canopy_steel_albedo.png") as Texture2D
	rust_mat.albedo_color = Color(0.62, 0.50, 0.44)
	rust_mat.roughness = 0.88
	rust_mat.metallic = 0.45
	rust_mat.uv1_triplanar = true

	# Main hull deckhouse, upper bridge tower, broken crane mast, and support legs
	_add_solid_box(wreck, Vector3(0.0, 4.5, 0.0), Vector3(18.0, 9.0, 9.5), rust_mat)
	_add_solid_box(wreck, Vector3(-2.5, 11.5, -0.5), Vector3(8.5, 5.5, 7.0), rust_mat)
	_add_solid_box(wreck, Vector3(5.8, 10.2, 0.0), Vector3(2.4, 3.0, 6.0), rust_mat)
	_add_solid_box(wreck, Vector3(-3.0, 17.5, -1.0), Vector3(0.7, 8.0, 0.7), rust_mat)
	_add_solid_box(wreck, Vector3(0.5, 16.0, -1.0), Vector3(6.5, 0.5, 0.5), rust_mat)
	# Flanking rocky boulders around the wreck base
	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.14, 0.17, 0.18)
	rock_mat.roughness = 0.96
	_add_solid_box(wreck, Vector3(-11.0, 2.0, 5.0), Vector3(6.0, 4.8, 5.5), rock_mat)
	_add_solid_box(wreck, Vector3(11.5, 2.5, 3.5), Vector3(5.5, 5.4, 6.2), rock_mat)

	# Faint flickering red emergency beacon inside the sunken bridge
	_add_poi_beacon(wreck, Vector3(-2.2, 12.2, 3.4), Color(1.0, 0.18, 0.10), 22.0)


func _build_ancient_monoliths() -> void:
	var site := StaticBody3D.new()
	site.name = "POI_AncientMonoliths"
	site.add_to_group("sonar_poi")
	site.collision_layer = 1
	var gx: float = -78.0
	var gz: float = -82.0
	site.position = Vector3(gx, _sample_seafloor_y(gx, gz), gz)
	add_child(site)

	var stone_mat := StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.16, 0.19, 0.19)
	stone_mat.roughness = 0.92
	stone_mat.metallic = 0.08

	for i in range(6):
		var a: float = (float(i) / 6.0) * TAU
		var px: float = cos(a) * 14.0
		var pz: float = sin(a) * 14.0
		var h: float = 12.0 + float(i % 3) * 4.5
		var pillar := _add_solid_box(site, Vector3(px, h * 0.45, pz), Vector3(2.8, h, 2.4), stone_mat)
		pillar.rotation_degrees = Vector3(float((i % 3) - 1) * 7.0, rad_to_deg(-a), float(((i + 1) % 3) - 1) * 6.0)

	# Central carved altar slab with faint bioluminescent cyan-green moss glow
	_add_solid_box(site, Vector3(0.0, 1.4, 0.0), Vector3(5.0, 2.8, 5.0), stone_mat)
	_add_poi_beacon(site, Vector3(0.0, 3.4, 0.0), Color(0.18, 0.92, 0.78), 18.0)


func _build_hydrothermal_vents() -> void:
	var vents := StaticBody3D.new()
	vents.name = "POI_HydrothermalVents"
	vents.add_to_group("sonar_poi")
	vents.collision_layer = 1
	var gx: float = 76.0
	var gz: float = -72.0
	vents.position = Vector3(gx, _sample_seafloor_y(gx, gz), gz)
	add_child(vents)

	var vent_mat := StandardMaterial3D.new()
	vent_mat.albedo_color = Color(0.12, 0.11, 0.11)
	vent_mat.roughness = 0.95

	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(6.5, 0.0, -4.0),
		Vector3(-5.5, 0.0, 3.5),
	]
	for i in range(offsets.size()):
		var h: float = 8.5 + float(i) * 2.8
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.9
		cm.bottom_radius = 2.8
		cm.height = h
		cm.radial_segments = 10
		mi.mesh = cm
		mi.position = offsets[i] + Vector3(0.0, h * 0.45, 0.0)
		mi.material_override = vent_mat
		vents.add_child(mi)

	_add_poi_beacon(vents, Vector3(0.0, 9.2, 0.0), Color(1.0, 0.42, 0.10), 26.0)


func _build_lost_research_probe() -> void:
	var probe := StaticBody3D.new()
	probe.name = "POI_LostResearchProbe"
	probe.add_to_group("sonar_poi")
	probe.collision_layer = 1
	var gx: float = -34.0
	var gz: float = -126.0
	probe.position = Vector3(gx, _sample_seafloor_y(gx, gz) + 2.0, gz)
	add_child(probe)

	var yellow_mat := StandardMaterial3D.new()
	yellow_mat.albedo_color = Color(0.76, 0.56, 0.12)
	yellow_mat.roughness = 0.52
	yellow_mat.metallic = 0.35

	_add_solid_box(probe, Vector3(0.0, 0.0, 0.0), Vector3(2.2, 3.2, 2.2), yellow_mat)
	_add_poi_beacon(probe, Vector3(0.0, 2.4, 0.0), Color(1.0, 0.78, 0.18), 24.0)


func _build_surface_ceiling() -> void:
	# Subtle translucent glowing ocean surface ceiling far above at y = 0 so looking up feels underwater
	var mi := MeshInstance3D.new()
	mi.name = "OceanSurfaceUnderside"
	var plane := PlaneMesh.new()
	plane.size = Vector2(520.0, 520.0)
	mi.mesh = plane
	mi.position = Vector3(0.0, 0.0, 0.0)
	mi.rotation_degrees = Vector3(180.0, 0.0, 0.0)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.14, 0.42, 0.52, 0.55)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _add_solid_box(parent: Node3D, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)

	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = size
	cs.shape = sh
	cs.position = pos
	parent.add_child(cs)
	return mi


func _add_poi_beacon(parent: Node3D, pos: Vector3, col: Color, light_range: float) -> void:
	var light := OmniLight3D.new()
	light.position = pos
	light.light_color = col
	light.light_energy = 3.2
	light.omni_range = light_range
	light.omni_attenuation = 1.4
	light.shadow_enabled = false
	parent.add_child(light)
	_beacon_lights.append(light)

	var bulb := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.35
	sph.height = 0.70
	bulb.mesh = sph
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = col
	bulb.material_override = bmat
	light.add_child(bulb)

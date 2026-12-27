class_name SeafloorWorldBuilder
extends RefCounted

## Builds the shared procedural underwater seafloor and sonar points of interest:
##   - Hybrid smooth / domain-warped / ridged-jagged seafloor terrain with trimesh collision
##   - Plunging abyssal trench (> 320 m depth) for crush-depth & deep-dive testing
##   - 4 sonar-detectable landmarks: Sunken Outpost Wreck, Ancient Monoliths,
##     Hydrothermal Vents, and Lost Research Probe (zero square particles)

var _noise_smooth := FastNoiseLite.new()
var _noise_warp := FastNoiseLite.new()
var _noise_ridge := FastNoiseLite.new()
var _beacon_lights: Array[OmniLight3D] = []


func build_into(parent: Node3D, origin_offset: Vector3 = Vector3.ZERO) -> Dictionary:
	_beacon_lights.clear()
	_init_noise()

	var root := Node3D.new()
	root.name = "UnderwaterWorld"
	root.position = origin_offset
	parent.add_child(root)

	_build_seafloor_terrain(root)
	_build_sunken_wreck_outpost(root)
	_build_ancient_monoliths(root)
	_build_hydrothermal_vents(root)
	_build_lost_research_probe(root)

	return {
		"root": root,
		"beacons": _beacon_lights.duplicate(),
	}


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


func sample_seafloor_y(x: float, z: float) -> float:
	# 1. Domain warp offsets bend ridges organically
	var wx: float = x + _noise_warp.get_noise_2d(x, z) * 28.0
	var wz: float = z + _noise_warp.get_noise_2d(x + 140.0, z - 90.0) * 28.0

	# 2. Rounded rolling shelf
	var rounded: float = _noise_smooth.get_noise_2d(x, z) * 14.0

	# 3. Ridged multifractal for jagged basalt ridges & spires
	var r_raw: float = 1.0 - absf(_noise_ridge.get_noise_2d(wx, wz))
	var jagged: float = pow(clampf(r_raw, 0.0, 1.0), 3.0) * 26.0

	# Blend jagged spires more strongly toward outer canyon walls, smoother basin near center wreck
	var dist_center: float = Vector2(x, z + 50.0).length()
	var jagged_mask: float = smoothstep(32.0, 130.0, dist_center)

	var y: float = -54.0 + rounded + jagged * jagged_mask

	# 4. Carve a dramatic plunging abyssal trench in the northern quadrant (z < -130)
	var trench_t: float = smoothstep(-115.0, -215.0, z) * (1.0 - smoothstep(40.0, 160.0, absf(x - 20.0)))
	y -= trench_t * 285.0

	# Keep a clean flat silt pocket under the sunken wreck at (0, -56)
	var wreck_d: float = Vector2(x, z + 56.0).length()
	var wreck_flat: float = 1.0 - smoothstep(14.0, 38.0, wreck_d)
	y = lerpf(y, -50.0, wreck_flat)

	# Keep the immediate launch basin beneath R/V Savvy safely clear (~44 m deep)
	var launch_d: float = Vector2(x, z - 25.0).length()
	var launch_flat: float = 1.0 - smoothstep(18.0, 48.0, launch_d)
	y = lerpf(y, -44.0, launch_flat)

	return y


func _build_seafloor_terrain(root: Node3D) -> void:
	var grid_n: int = 88
	var half_ext: float = 250.0
	var step: float = (half_ext * 2.0) / float(grid_n)

	var verts: Array[Vector3] = []
	var colors: Array[Color] = []
	verts.resize((grid_n + 1) * (grid_n + 1))
	colors.resize((grid_n + 1) * (grid_n + 1))

	for iz in range(grid_n + 1):
		var z: float = -half_ext + float(iz) * step
		for ix in range(grid_n + 1):
			var x: float = -half_ext + float(ix) * step
			var y: float = sample_seafloor_y(x, z)
			var idx: int = iz * (grid_n + 1) + ix
			verts[idx] = Vector3(x, y, z)

			var hx: float = sample_seafloor_y(x + 2.5, z) - y
			var hz: float = sample_seafloor_y(x, z + 2.5) - y
			var slope: float = clampf(Vector2(hx, hz).length() / 2.8, 0.0, 1.0)
			var depth_dark: float = clampf((-y - 45.0) / 200.0, 0.0, 1.0)

			var silt := Color(0.24, 0.28, 0.29)
			var basalt := Color(0.11, 0.13, 0.15)
			var abyss := Color(0.05, 0.06, 0.08)
			colors[idx] = silt.lerp(basalt, smoothstep(0.25, 0.75, slope)).lerp(abyss, depth_dark * 0.7)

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
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.94
	mat.metallic = 0.05
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)

	var cs := CollisionShape3D.new()
	cs.shape = mesh.create_trimesh_shape()
	body.add_child(cs)
	root.add_child(body)


func _build_sunken_wreck_outpost(root: Node3D) -> void:
	var wreck := StaticBody3D.new()
	wreck.name = "POI_SunkenWreck"
	wreck.add_to_group("sonar_poi")
	wreck.collision_layer = 1
	wreck.position = Vector3(2.0, -49.5, -56.0)
	wreck.rotation_degrees = Vector3(4.0, -24.0, -9.0)
	root.add_child(wreck)

	var rust_mat := StandardMaterial3D.new()
	rust_mat.albedo_texture = load("res://assets/textures/cockpit/canopy_steel_albedo.png") as Texture2D
	rust_mat.albedo_color = Color(0.62, 0.50, 0.44)
	rust_mat.roughness = 0.88
	rust_mat.metallic = 0.45
	rust_mat.uv1_triplanar = true

	_add_solid_box(wreck, Vector3(0.0, 4.5, 0.0), Vector3(18.0, 9.0, 9.5), rust_mat)
	_add_solid_box(wreck, Vector3(-2.5, 11.5, -0.5), Vector3(8.5, 5.5, 7.0), rust_mat)
	_add_solid_box(wreck, Vector3(5.8, 10.2, 0.0), Vector3(2.4, 3.0, 6.0), rust_mat)
	_add_solid_box(wreck, Vector3(-3.0, 17.5, -1.0), Vector3(0.7, 8.0, 0.7), rust_mat)
	_add_solid_box(wreck, Vector3(0.5, 16.0, -1.0), Vector3(6.5, 0.5, 0.5), rust_mat)

	var rock_mat := StandardMaterial3D.new()
	rock_mat.albedo_color = Color(0.14, 0.17, 0.18)
	rock_mat.roughness = 0.96
	_add_solid_box(wreck, Vector3(-11.0, 2.0, 5.0), Vector3(6.0, 4.8, 5.5), rock_mat)
	_add_solid_box(wreck, Vector3(11.5, 2.5, 3.5), Vector3(5.5, 5.4, 6.2), rock_mat)

	_add_poi_beacon(wreck, Vector3(-2.2, 12.2, 3.4), Color(1.0, 0.18, 0.10), 22.0)


func _build_ancient_monoliths(root: Node3D) -> void:
	var site := StaticBody3D.new()
	site.name = "POI_AncientMonoliths"
	site.add_to_group("sonar_poi")
	site.collision_layer = 1
	var gx: float = -78.0
	var gz: float = -82.0
	site.position = Vector3(gx, sample_seafloor_y(gx, gz), gz)
	root.add_child(site)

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

	_add_solid_box(site, Vector3(0.0, 1.4, 0.0), Vector3(5.0, 2.8, 5.0), stone_mat)
	_add_poi_beacon(site, Vector3(0.0, 3.4, 0.0), Color(0.18, 0.92, 0.78), 18.0)


func _build_hydrothermal_vents(root: Node3D) -> void:
	var vents := StaticBody3D.new()
	vents.name = "POI_HydrothermalVents"
	vents.add_to_group("sonar_poi")
	vents.collision_layer = 1
	var gx: float = 76.0
	var gz: float = -72.0
	vents.position = Vector3(gx, sample_seafloor_y(gx, gz), gz)
	root.add_child(vents)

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


func _build_lost_research_probe(root: Node3D) -> void:
	var probe := StaticBody3D.new()
	probe.name = "POI_LostResearchProbe"
	probe.add_to_group("sonar_poi")
	probe.collision_layer = 1
	var gx: float = -34.0
	var gz: float = -126.0
	probe.position = Vector3(gx, sample_seafloor_y(gx, gz) + 2.0, gz)
	root.add_child(probe)

	var yellow_mat := StandardMaterial3D.new()
	yellow_mat.albedo_color = Color(0.76, 0.56, 0.12)
	yellow_mat.roughness = 0.52
	yellow_mat.metallic = 0.35

	_add_solid_box(probe, Vector3(0.0, 0.0, 0.0), Vector3(2.2, 3.2, 2.2), yellow_mat)
	_add_poi_beacon(probe, Vector3(0.0, 2.4, 0.0), Color(1.0, 0.78, 0.18), 24.0)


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

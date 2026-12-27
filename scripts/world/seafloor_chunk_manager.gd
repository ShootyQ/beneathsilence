class_name SeafloorChunkManager
extends Node3D

## Streams deterministic seeded seafloor chunks around the active ship/submarine:
##   - 2-tier LOD (32x32 near ring with collision + GPU MultiMesh scatter; 12x12 mid ring silhouettes)
##   - Analytical normals + border skirts guarantee zero visible chunk seams
##   - Triplanar PBR seafloor shader with animated shallow-water caustics
##   - Starter expedition sonar POIs + soft rising hydrothermal vent plumes (zero square particles)

const CHUNK_SIZE: float = 128.0
const NEAR_RADIUS: int = 1      # 3x3 high-res chunks (384 x 384 m) around player
const MID_RADIUS: int = 3       # 7x7 total streamed footprint (896 x 896 m)
const NEAR_GRID: int = 64       # 2.0 m vertex spacing for smooth curved hills
const MID_GRID: int = 16        # 8.0 m vertex spacing for curved distant silhouettes
const SKIRT_DROP: float = 14.0  # Vertical skirt hides LOD border transitions
const MAX_CHUNKS_PER_FRAME: int = 2

var terrain_math := SeafloorTerrainMath.new(7701)
var _focus_target: Node3D
var _collision_enabled: bool = false

var _terrain_material: ShaderMaterial
var _rock_material: StandardMaterial3D
var _kelp_material: ShaderMaterial
var _boulder_mesh: ArrayMesh
var _spire_mesh: ArrayMesh
var _kelp_mesh: ArrayMesh
var _plume_texture: Texture2D
var _reefs := preload("res://scripts/world/reef_scatter.gd").new()

# Key: Vector2i(cx, cz) -> {node: Node3D, lod: int, body: StaticBody3D, col_shape: CollisionShape3D}
var _chunks: Dictionary = {}
var _pending_queue: Array[Dictionary] = []
var _last_center_chunk := Vector2i(999999, 999999)

var _beacon_lights: Array[OmniLight3D] = []
var _poi_root: Node3D
var _outer_skirt: MeshInstance3D


func _ready() -> void:
	_create_shared_resources()
	_build_outer_abyss_skirt()
	_build_starter_landmarks()
	# Preload the immediate 3x3 launch basin synchronously so frame 1 is solid & seamless
	_preload_initial_chunks(Vector2i.ZERO)


func set_focus_target(target: Node3D) -> void:
	_focus_target = target


func set_collision_enabled(enabled: bool) -> void:
	if _collision_enabled == enabled:
		return
	_collision_enabled = enabled
	for key in _chunks:
		var entry: Dictionary = _chunks[key]
		var cs: CollisionShape3D = entry["col_shape"]
		if cs != null:
			cs.disabled = not _collision_enabled
		var body: StaticBody3D = entry["body"]
		if body != null:
			var arch_collision := body.get_node_or_null("ReefArchCollision") as CollisionShape3D
			if arch_collision != null:
				arch_collision.disabled = not _collision_enabled


func set_sun_state(sun_dir: Vector3, sun_col: Color, energy: float) -> void:
	_reefs.set_sun_state(sun_dir, sun_col, energy)
	if _kelp_material != null:
		_kelp_material.set_shader_parameter("marine_daylight", OceanLightingProfile.daylight(sun_dir, energy))
	if _terrain_material == null:
		return
	_terrain_material.set_shader_parameter("sun_direction", sun_dir.normalized())
	_terrain_material.set_shader_parameter("sun_color", Vector3(sun_col.r, sun_col.g, sun_col.b))
	_terrain_material.set_shader_parameter("sun_energy", energy)


func sample_height(x: float, z: float) -> float:
	return terrain_math.sample_height(x, z)


func get_biome_name_at(x: float, z: float) -> String:
	return terrain_math.get_biome_name_at(x, z)


func get_beacon_lights() -> Array[OmniLight3D]:
	return _beacon_lights


func _process(_delta: float) -> void:
	if _focus_target != null:
		var pos: Vector3 = _focus_target.global_position
		var cx: int = int(floor(pos.x / CHUNK_SIZE))
		var cz: int = int(floor(pos.z / CHUNK_SIZE))
		var center := Vector2i(cx, cz)
		if center != _last_center_chunk:
			_last_center_chunk = center
			_refresh_chunk_plan(center)
		if _outer_skirt != null:
			_outer_skirt.global_position = Vector3(float(cx) * CHUNK_SIZE, 0.0, float(cz) * CHUNK_SIZE)

	_drain_pending_chunks(MAX_CHUNKS_PER_FRAME)


func _preload_initial_chunks(center: Vector2i) -> void:
	_last_center_chunk = center
	for dz in range(-NEAR_RADIUS, NEAR_RADIUS + 1):
		for dx in range(-NEAR_RADIUS, NEAR_RADIUS + 1):
			var coord := Vector2i(center.x + dx, center.y + dz)
			_spawn_or_replace_chunk(coord, 0)
	_refresh_chunk_plan(center)


func _refresh_chunk_plan(center: Vector2i) -> void:
	var wanted: Dictionary = {}
	for dz in range(-MID_RADIUS, MID_RADIUS + 1):
		for dx in range(-MID_RADIUS, MID_RADIUS + 1):
			var coord := Vector2i(center.x + dx, center.y + dz)
			var cheb: int = maxi(absi(dx), absi(dz))
			var target_lod: int = 0 if cheb <= NEAR_RADIUS else 1
			wanted[coord] = target_lod

	# Remove chunks outside the active footprint
	var to_remove: Array[Vector2i] = []
	for coord in _chunks:
		if not wanted.has(coord):
			to_remove.append(coord)
	for coord in to_remove:
		var entry: Dictionary = _chunks[coord]
		var node: Node3D = entry["node"]
		if is_instance_valid(node):
			node.queue_free()
		_chunks.erase(coord)

	# Queue missing or LOD-changed chunks sorted nearest-first
	_pending_queue.clear()
	for coord in wanted:
		var target_lod: int = wanted[coord]
		var needs_build: bool = (not _chunks.has(coord)) or (int(_chunks[coord]["lod"]) != target_lod)
		if needs_build:
			var dist2: int = (coord.x - center.x) * (coord.x - center.x) + (coord.y - center.y) * (coord.y - center.y)
			_pending_queue.append({"coord": coord, "lod": target_lod, "dist2": dist2})

	_pending_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["dist2"]) < int(b["dist2"])
	)


func _drain_pending_chunks(budget: int) -> void:
	var built: int = 0
	while built < budget and not _pending_queue.is_empty():
		var item: Dictionary = _pending_queue.pop_front()
		var coord: Vector2i = item["coord"]
		var lod: int = int(item["lod"])
		if _chunks.has(coord) and int(_chunks[coord]["lod"]) == lod:
			continue
		_spawn_or_replace_chunk(coord, lod)
		built += 1


func _spawn_or_replace_chunk(coord: Vector2i, lod: int) -> void:
	if _chunks.has(coord):
		var old_node: Node3D = _chunks[coord]["node"]
		if is_instance_valid(old_node):
			old_node.queue_free()
		_chunks.erase(coord)

	var chunk_root := Node3D.new()
	chunk_root.name = "SeafloorChunk_%d_%d_L%d" % [coord.x, coord.y, lod]
	var world_x0: float = float(coord.x) * CHUNK_SIZE
	var world_z0: float = float(coord.y) * CHUNK_SIZE
	chunk_root.position = Vector3(world_x0, 0.0, world_z0)

	var grid_n: int = NEAR_GRID if lod == 0 else MID_GRID
	var mesh_res: Dictionary = _build_chunk_mesh(world_x0, world_z0, grid_n)
	var terrain_mesh: ArrayMesh = mesh_res["mesh"]

	var body: StaticBody3D = null
	var col_shape: CollisionShape3D = null

	if lod == 0:
		body = StaticBody3D.new()
		body.name = "TerrainBody"
		body.collision_layer = 1
		body.collision_mask = 0
		chunk_root.add_child(body)

		var mi := MeshInstance3D.new()
		mi.mesh = terrain_mesh
		mi.material_override = _terrain_material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)

		col_shape = CollisionShape3D.new()
		col_shape.shape = terrain_mesh.create_trimesh_shape()
		col_shape.disabled = not _collision_enabled
		body.add_child(col_shape)

		_populate_chunk_scatter(chunk_root, coord, world_x0, world_z0)
		_reefs.populate(chunk_root, terrain_math, coord, CHUNK_SIZE)
		_reefs.populate_showcase_arch(chunk_root, body, terrain_math, coord, CHUNK_SIZE, _terrain_material, _collision_enabled)
	else:
		var mi_mid := MeshInstance3D.new()
		mi_mid.mesh = terrain_mesh
		mi_mid.material_override = _terrain_material
		mi_mid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		chunk_root.add_child(mi_mid)

	add_child(chunk_root)
	_chunks[coord] = {
		"node": chunk_root,
		"lod": lod,
		"body": body,
		"col_shape": col_shape,
	}


func _build_chunk_mesh(x0: float, z0: float, grid_n: int) -> Dictionary:
	var step: float = CHUNK_SIZE / float(grid_n)
	var stride: int = grid_n + 1
	var count: int = stride * stride

	var verts: PackedVector3Array = PackedVector3Array()
	var norms: PackedVector3Array = PackedVector3Array()
	var cols: PackedColorArray = PackedColorArray()
	verts.resize(count)
	norms.resize(count)
	cols.resize(count)

	for iz in range(stride):
		var lz: float = float(iz) * step
		var wz: float = z0 + lz
		for ix in range(stride):
			var lx: float = float(ix) * step
			var wx: float = x0 + lx
			var y: float = terrain_math.sample_height(wx, wz)
			var n: Vector3 = terrain_math.sample_normal(wx, wz, 1.8)
			var idx: int = iz * stride + ix
			verts[idx] = Vector3(lx, y, lz)
			norms[idx] = n
			cols[idx] = terrain_math.sample_vertex_biome_color(wx, wz, y, n)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for iz in range(grid_n):
		for ix in range(grid_n):
			var i00: int = iz * stride + ix
			var i10: int = i00 + 1
			var i01: int = i00 + stride
			var i11: int = i01 + 1

			st.set_normal(norms[i00]); st.set_color(cols[i00]); st.add_vertex(verts[i00])
			st.set_normal(norms[i10]); st.set_color(cols[i10]); st.add_vertex(verts[i10])
			st.set_normal(norms[i11]); st.set_color(cols[i11]); st.add_vertex(verts[i11])

			st.set_normal(norms[i00]); st.set_color(cols[i00]); st.add_vertex(verts[i00])
			st.set_normal(norms[i11]); st.set_color(cols[i11]); st.add_vertex(verts[i11])
			st.set_normal(norms[i01]); st.set_color(cols[i01]); st.add_vertex(verts[i01])

	# Border skirts eliminate LOD seam cracks completely
	_add_skirt_edge(st, verts, norms, cols, 0, 1, grid_n, false)                          # North edge (iz = 0)
	_add_skirt_edge(st, verts, norms, cols, grid_n * stride, 1, grid_n, true)             # South edge (iz = grid_n)
	_add_skirt_edge(st, verts, norms, cols, 0, stride, grid_n, true)                      # West edge  (ix = 0)
	_add_skirt_edge(st, verts, norms, cols, grid_n, stride, grid_n, false)                # East edge  (ix = grid_n)

	return {"mesh": st.commit()}


func _add_skirt_edge(
	st: SurfaceTool,
	verts: PackedVector3Array,
	norms: PackedVector3Array,
	cols: PackedColorArray,
	start_idx: int,
	step_idx: int,
	segs: int,
	flip_winding: bool
) -> void:
	var drop := Vector3(0.0, -SKIRT_DROP, 0.0)
	for i in range(segs):
		var a: int = start_idx + i * step_idx
		var b: int = a + step_idx
		var va: Vector3 = verts[a]
		var vb: Vector3 = verts[b]
		var va_d: Vector3 = va + drop
		var vb_d: Vector3 = vb + drop
		if flip_winding:
			st.set_normal(norms[a]); st.set_color(cols[a]); st.add_vertex(va)
			st.set_normal(norms[b]); st.set_color(cols[b]); st.add_vertex(vb)
			st.set_normal(norms[b]); st.set_color(cols[b]); st.add_vertex(vb_d)

			st.set_normal(norms[a]); st.set_color(cols[a]); st.add_vertex(va)
			st.set_normal(norms[b]); st.set_color(cols[b]); st.add_vertex(vb_d)
			st.set_normal(norms[a]); st.set_color(cols[a]); st.add_vertex(va_d)
		else:
			st.set_normal(norms[a]); st.set_color(cols[a]); st.add_vertex(va)
			st.set_normal(norms[b]); st.set_color(cols[b]); st.add_vertex(vb_d)
			st.set_normal(norms[b]); st.set_color(cols[b]); st.add_vertex(vb)

			st.set_normal(norms[a]); st.set_color(cols[a]); st.add_vertex(va)
			st.set_normal(norms[a]); st.set_color(cols[a]); st.add_vertex(va_d)
			st.set_normal(norms[b]); st.set_color(cols[b]); st.add_vertex(vb_d)


func _populate_chunk_scatter(chunk_root: Node3D, coord: Vector2i, x0: float, z0: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, terrain_math.world_seed))

	var boulder_xforms: Array[Transform3D] = []
	var spire_xforms: Array[Transform3D] = []
	var kelp_xforms: Array[Transform3D] = []

	# 1. Basalt boulders (36 candidates per chunk)
	for _i in range(36):
		var lx: float = rng.randf_range(4.0, CHUNK_SIZE - 4.0)
		var lz: float = rng.randf_range(4.0, CHUNK_SIZE - 4.0)
		var wx: float = x0 + lx
		var wz: float = z0 + lz
		if Vector2(wx - 2.0, wz + 56.0).length() < 16.0:
			continue # Keep sunken wreck footprint clear
		var wy: float = terrain_math.sample_height(wx, wz)
		if wy < -240.0 or terrain_math.reef_habitat_at(wx, wz, wy) != SeafloorTerrainMath.ReefHabitat.BARE:
			continue
		var n: Vector3 = terrain_math.sample_normal(wx, wz, 2.0)
		if n.y < 0.58:
			continue
		var s: float = rng.randf_range(0.75, 2.75)
		var basis := Basis.from_euler(Vector3(
			rng.randf_range(-0.35, 0.35),
			rng.randf_range(0.0, TAU),
			rng.randf_range(-0.35, 0.35)
		)).scaled(Vector3(s * rng.randf_range(0.85, 1.35), s * rng.randf_range(0.55, 1.05), s * rng.randf_range(0.85, 1.35)))
		boulder_xforms.append(Transform3D(basis, Vector3(lx, wy - s * 0.28, lz)))

	# 2. Smooth water-worn curved basalt mounds nestled into hills & slopes (14 candidates)
	for _i in range(14):
		var lx: float = rng.randf_range(8.0, CHUNK_SIZE - 8.0)
		var lz: float = rng.randf_range(8.0, CHUNK_SIZE - 8.0)
		var wx: float = x0 + lx
		var wz: float = z0 + lz
		if Vector2(wx - 2.0, wz + 56.0).length() < 22.0:
			continue
		var wy: float = terrain_math.sample_height(wx, wz)
		if wy < -240.0 or terrain_math.reef_habitat_at(wx, wz, wy) != SeafloorTerrainMath.ReefHabitat.BARE:
			continue
		var n: Vector3 = terrain_math.sample_normal(wx, wz, 2.4)
		if n.y < 0.65:
			continue
		var sx: float = rng.randf_range(2.6, 5.4)
		var sy: float = rng.randf_range(1.1, 2.5)
		var basis := Basis.from_euler(Vector3(
			rng.randf_range(-0.14, 0.14),
			rng.randf_range(0.0, TAU),
			rng.randf_range(-0.14, 0.14)
		)).scaled(Vector3(sx, sy, sx * rng.randf_range(0.75, 1.35)))
		spire_xforms.append(Transform3D(basis, Vector3(lx, wy - sy * 0.42, lz)))

	# 3. Swaying underwater kelp clusters on sunlit shallow shelves (depth < 44 m, 80 candidates)
	for _i in range(80):
		var lx: float = rng.randf_range(3.0, CHUNK_SIZE - 3.0)
		var lz: float = rng.randf_range(3.0, CHUNK_SIZE - 3.0)
		var wx: float = x0 + lx
		var wz: float = z0 + lz
		var wy: float = terrain_math.sample_height(wx, wz)
		if terrain_math.reef_habitat_at(wx, wz, wy) != SeafloorTerrainMath.ReefHabitat.KELP:
			continue
		var n: Vector3 = terrain_math.sample_normal(wx, wz, 1.6)
		if n.y < 0.78:
			continue
		var h_scale: float = rng.randf_range(0.75, 1.85)
		var w_scale: float = rng.randf_range(0.85, 1.35)
		var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(w_scale, h_scale, w_scale))
		kelp_xforms.append(Transform3D(basis, Vector3(lx, ReefScatter.sample_chunk_surface(terrain_math, Vector2(wx, wz), Vector2(x0, z0), CHUNK_SIZE, NEAR_GRID) - 0.12, lz)))

	_add_multimesh_batch(chunk_root, "BouldersMM", _boulder_mesh, _rock_material, boulder_xforms)
	_add_multimesh_batch(chunk_root, "MoundsMM", _spire_mesh, _rock_material, spire_xforms)
	_add_multimesh_batch(chunk_root, "KelpMM", _kelp_mesh, _kelp_material, kelp_xforms)


func _add_multimesh_batch(
	parent: Node3D,
	node_name: String,
	mesh: Mesh,
	mat: Material,
	xforms: Array[Transform3D]
) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)


func _create_shared_resources() -> void:
	_reefs.setup()
	# Triplanar PBR seafloor shader material
	var shader := load("res://shaders/seafloor_terrain.gdshader") as Shader
	_terrain_material = ShaderMaterial.new()
	_terrain_material.shader = shader
	_terrain_material.set_shader_parameter("sand_albedo_tex", load("res://assets/textures/seafloor/sand_albedo.png"))
	_terrain_material.set_shader_parameter("sand_normal_tex", load("res://assets/textures/seafloor/sand_normal.png"))
	_terrain_material.set_shader_parameter("basalt_albedo_tex", load("res://assets/textures/seafloor/basalt_albedo.png"))
	_terrain_material.set_shader_parameter("basalt_normal_tex", load("res://assets/textures/seafloor/basalt_normal.png"))
	_terrain_material.set_shader_parameter("reef_crust_tex", load("res://assets/textures/seafloor/reef_crust.png"))
	_terrain_material.set_shader_parameter("caustics_tex", load("res://assets/textures/seafloor/caustics.png"))

	# Wet dark basalt material for instanced boulders & curved rock mounds
	_rock_material = StandardMaterial3D.new()
	_rock_material.albedo_texture = load("res://assets/textures/seafloor/basalt_albedo.png") as Texture2D
	_rock_material.normal_enabled = true
	_rock_material.normal_texture = load("res://assets/textures/seafloor/basalt_normal.png") as Texture2D
	_rock_material.normal_scale = 1.05
	_rock_material.albedo_color = Color(0.76, 0.80, 0.84)
	_rock_material.roughness = 0.84
	_rock_material.metallic = 0.06
	_rock_material.uv1_triplanar = true
	_rock_material.uv1_scale = Vector3(0.45, 0.45, 0.45)

	# GPU-swaying kelp material
	var kelp_shader := load("res://shaders/seafloor_kelp.gdshader") as Shader
	_kelp_material = ShaderMaterial.new()
	_kelp_material.shader = kelp_shader

	_plume_texture = load("res://assets/textures/seafloor/plume_puff.png") as Texture2D

	_boulder_mesh = _make_procedural_rock_mesh(111, 1.0, 0.16)
	_spire_mesh = _make_procedural_mound_mesh(222)
	_kelp_mesh = _make_kelp_cluster_mesh()


## Generates a smooth-shaded, water-worn organic boulder mesh.
func _make_procedural_rock_mesh(seed_val: int, radius: float, crag: float) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 1.65
	sphere.radial_segments = 14
	sphere.rings = 8

	var mdt := MeshDataTool.new()
	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sphere.get_mesh_arrays())
	mdt.create_from_surface(arr_mesh, 0)

	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.15
	noise.fractal_octaves = 2

	for i in range(mdt.get_vertex_count()):
		var v: Vector3 = mdt.get_vertex(i)
		var n: float = noise.get_noise_3dv(v * 1.2)
		v *= (1.0 + n * crag)
		if v.y < 0.0:
			v.y *= 0.65 # Gently bedded underside
		mdt.set_vertex(i, v)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in range(mdt.get_face_count()):
		st.add_vertex(mdt.get_vertex(mdt.get_face_vertex(f, 0)))
		st.add_vertex(mdt.get_vertex(mdt.get_face_vertex(f, 1)))
		st.add_vertex(mdt.get_vertex(mdt.get_face_vertex(f, 2)))
	st.index()
	st.generate_normals()
	return st.commit()


## Generates a broad, low, current-worn curved rock dome (replaces sharp spires).
func _make_procedural_mound_mesh(seed_val: int) -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 1.25
	sphere.height = 1.35
	sphere.radial_segments = 16
	sphere.rings = 8

	var mdt := MeshDataTool.new()
	var arr_mesh := ArrayMesh.new()
	arr_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, sphere.get_mesh_arrays())
	mdt.create_from_surface(arr_mesh, 0)

	var noise := FastNoiseLite.new()
	noise.seed = seed_val
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 0.95
	noise.fractal_octaves = 2

	for i in range(mdt.get_vertex_count()):
		var v: Vector3 = mdt.get_vertex(i)
		var n: float = noise.get_noise_3dv(v * 1.1)
		v.x *= (1.0 + n * 0.18)
		v.z *= (1.0 - n * 0.16)
		v.y = (v.y + 0.52) * (0.85 + n * 0.14)
		if v.y < 0.0:
			v.y *= 0.55
		mdt.set_vertex(i, v)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for f in range(mdt.get_face_count()):
		st.add_vertex(mdt.get_vertex(mdt.get_face_vertex(f, 0)))
		st.add_vertex(mdt.get_vertex(mdt.get_face_vertex(f, 1)))
		st.add_vertex(mdt.get_vertex(mdt.get_face_vertex(f, 2)))
	st.index()
	st.generate_normals()
	return st.commit()


## Generates a 3-blade crossed underwater kelp frond tuft (zero alpha-overdraw cost).
func _make_kelp_cluster_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var blades: int = 3
	var segs: int = 4
	for b in range(blades):
		var ang: float = (float(b) / float(blades)) * PI + 0.35
		var tilt_x: float = cos(ang + 1.2) * 0.22
		var tilt_z: float = sin(ang + 1.2) * 0.22
		var right := Vector3(cos(ang), 0.0, sin(ang))
		var h_max: float = 2.6 + float(b % 2) * 0.65

		for s in range(segs):
			var t0: float = float(s) / float(segs)
			var t1: float = float(s + 1) / float(segs)
			var y0: float = t0 * h_max
			var y1: float = t1 * h_max
			var w0: float = lerpf(0.24, 0.04, t0) * (1.0 + sin(t0 * PI) * 0.35)
			var w1: float = lerpf(0.24, 0.02, t1) * (1.0 + sin(t1 * PI) * 0.35)
			var c0 := Vector3(tilt_x * t0 * t0, y0, tilt_z * t0 * t0)
			var c1 := Vector3(tilt_x * t1 * t1, y1, tilt_z * t1 * t1)

			var a0: Vector3 = c0 - right * w0
			var b0: Vector3 = c0 + right * w0
			var a1: Vector3 = c1 - right * w1
			var b1: Vector3 = c1 + right * w1

			st.add_vertex(a0); st.add_vertex(b0); st.add_vertex(b1)
			st.add_vertex(a0); st.add_vertex(b1); st.add_vertex(a1)

	st.generate_normals()
	return st.commit()


func _build_outer_abyss_skirt() -> void:
	# Distant outer ocean floor ring well beyond the 896 m streamed chunks so Beer-Lambert
	# surface water depth coloring remains continuous out to the horizon without clipping the trench.
	_outer_skirt = MeshInstance3D.new()
	_outer_skirt.name = "OuterAbyssSkirt"

	var inner_r: float = 430.0
	var outer_r: float = 1750.0
	var segs: int = 36
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for i in range(segs):
		var a0: float = (float(i) / float(segs)) * TAU
		var a1: float = (float(i + 1) / float(segs)) * TAU
		var p_in0 := Vector3(cos(a0) * inner_r, -165.0, sin(a0) * inner_r)
		var p_in1 := Vector3(cos(a1) * inner_r, -165.0, sin(a1) * inner_r)
		var p_out0 := Vector3(cos(a0) * outer_r, -180.0, sin(a0) * outer_r)
		var p_out1 := Vector3(cos(a1) * outer_r, -180.0, sin(a1) * outer_r)

		st.set_normal(Vector3.UP); st.add_vertex(p_in0)
		st.set_normal(Vector3.UP); st.add_vertex(p_out0)
		st.set_normal(Vector3.UP); st.add_vertex(p_out1)

		st.set_normal(Vector3.UP); st.add_vertex(p_in0)
		st.set_normal(Vector3.UP); st.add_vertex(p_out1)
		st.set_normal(Vector3.UP); st.add_vertex(p_in1)

	_outer_skirt.mesh = st.commit()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.06, 0.08, 0.10)
	mat.roughness = 0.96
	_outer_skirt.material_override = mat
	_outer_skirt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_outer_skirt)


func _build_starter_landmarks() -> void:
	_poi_root = Node3D.new()
	_poi_root.name = "StarterLandmarks"
	add_child(_poi_root)

	_build_sunken_wreck_outpost(_poi_root)
	_build_ancient_monoliths(_poi_root)
	_build_hydrothermal_vents(_poi_root)
	_build_lost_research_probe(_poi_root)


func _build_sunken_wreck_outpost(root: Node3D) -> void:
	var wreck := StaticBody3D.new()
	wreck.name = "POI_SunkenWreck"
	wreck.add_to_group("sonar_poi")
	wreck.collision_layer = 1
	var wy: float = terrain_math.sample_height(2.0, -56.0)
	wreck.position = Vector3(2.0, wy + 0.4, -56.0)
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
	_add_poi_beacon(wreck, Vector3(-2.2, 12.2, 3.4), Color(1.0, 0.18, 0.10), 24.0)


func _build_ancient_monoliths(root: Node3D) -> void:
	var site := StaticBody3D.new()
	site.name = "POI_AncientMonoliths"
	site.add_to_group("sonar_poi")
	site.collision_layer = 1
	var gx: float = -78.0
	var gz: float = -82.0
	site.position = Vector3(gx, terrain_math.sample_height(gx, gz), gz)
	root.add_child(site)

	for i in range(6):
		var a: float = (float(i) / 6.0) * TAU
		var px: float = cos(a) * 14.0
		var pz: float = sin(a) * 14.0
		var h: float = 12.0 + float(i % 3) * 4.5
		var pillar := _add_solid_box(site, Vector3(px, h * 0.45, pz), Vector3(2.8, h, 2.4), _rock_material)
		pillar.rotation_degrees = Vector3(float((i % 3) - 1) * 7.0, rad_to_deg(-a), float(((i + 1) % 3) - 1) * 6.0)

	_add_solid_box(site, Vector3(0.0, 1.4, 0.0), Vector3(5.0, 2.8, 5.0), _rock_material)
	_add_poi_beacon(site, Vector3(0.0, 3.4, 0.0), Color(0.18, 0.92, 0.78), 20.0)


func _build_hydrothermal_vents(root: Node3D) -> void:
	var vents := StaticBody3D.new()
	vents.name = "POI_HydrothermalVents"
	vents.add_to_group("sonar_poi")
	vents.collision_layer = 1
	var gx: float = 76.0
	var gz: float = -72.0
	vents.position = Vector3(gx, terrain_math.sample_height(gx, gz), gz)
	root.add_child(vents)

	var offsets: Array[Vector3] = [
		Vector3(0.0, 0.0, 0.0),
		Vector3(6.5, 0.0, -4.0),
		Vector3(-5.5, 0.0, 3.5),
	]
	for i in range(offsets.size()):
		var h: float = 8.5 + float(i) * 2.8
		var mi := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.95
		cm.bottom_radius = 2.9
		cm.height = h
		cm.radial_segments = 10
		mi.mesh = cm
		mi.position = offsets[i] + Vector3(0.0, h * 0.45, 0.0)
		mi.material_override = _rock_material
		vents.add_child(mi)

		# Soft rising mineral smoke plume (textured radial puff — zero squares!)
		_attach_vent_plume(vents, offsets[i] + Vector3(0.0, h * 0.90, 0.0), 18 + i * 4)

	_add_poi_beacon(vents, Vector3(0.0, 9.2, 0.0), Color(1.0, 0.42, 0.10), 28.0)


func _attach_vent_plume(parent: Node3D, pos: Vector3, amount: int) -> void:
	var p := GPUParticles3D.new()
	p.name = "VentPlume"
	p.position = pos
	p.amount = amount
	p.lifetime = 6.5
	p.preprocess = 4.0
	p.visibility_aabb = AABB(Vector3(-12.0, -2.0, -12.0), Vector3(24.0, 36.0, 24.0))

	var proc := ParticleProcessMaterial.new()
	proc.direction = Vector3(0.0, 1.0, 0.0)
	proc.spread = 14.0
	proc.initial_velocity_min = 2.2
	proc.initial_velocity_max = 3.8
	proc.gravity = Vector3(0.18, 0.15, -0.08)
	proc.scale_min = 1.6
	proc.scale_max = 5.4
	proc.damping_min = 0.35
	proc.damping_max = 0.65
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.18, 0.72, 1.0])
	grad.colors = PackedColorArray([
		Color(0.14, 0.13, 0.13, 0.0),
		Color(0.10, 0.11, 0.12, 0.52),
		Color(0.12, 0.15, 0.17, 0.28),
		Color(0.12, 0.16, 0.18, 0.0),
	])
	var ramp := GradientTexture1D.new()
	ramp.gradient = grad
	proc.color_ramp = ramp
	p.process_material = proc

	var quad := QuadMesh.new()
	quad.size = Vector2(2.2, 2.2)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _plume_texture
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	quad.material = mat
	p.draw_pass_1 = quad

	parent.add_child(p)


func _build_lost_research_probe(root: Node3D) -> void:
	var probe := StaticBody3D.new()
	probe.name = "POI_LostResearchProbe"
	probe.add_to_group("sonar_poi")
	probe.collision_layer = 1
	var gx: float = -34.0
	var gz: float = -126.0
	probe.position = Vector3(gx, terrain_math.sample_height(gx, gz) + 2.0, gz)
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

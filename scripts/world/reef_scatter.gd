class_name ReefScatter
extends RefCounted

## Seeded reef habitats and small benthic details. GPU batches are spatially
## subdivided so distant colonies can be culled without individual nodes.
const SPECIES: Array[String] = [
	"blossom_reef_rock", "bubble_coral", "pink_coral", "crimson_sponge",
	"golden_kelp", "golden_tubes", "maze_coral", "turquoise_coral", "violet_coral",
	"plate_coral", "sea_fan", "seagrass", "sea_star", "limestone_rubble"
]
const SHALLOW_LIMIT := -44.0
const CELL_SIZE := 12.8
const HASH_SIZE := 3.0
const DETAIL_START := 11
const SCALE_MIN := 0.8
const SCALE_MAX := 1.2

var meshes: Array[Mesh] = []
var radii: Array[float] = []
var _materials: Array[ShaderMaterial] = []

func setup() -> void:
	meshes.clear()
	radii.clear()
	_materials.clear()
	for i in range(4):
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/reef_colony.gdshader")
		material.set_shader_parameter("caustics_tex", load("res://assets/textures/seafloor/caustics.png"))
		material.set_shader_parameter("sway_strength", [0.0, 0.15, 0.045, 0.10][i])
		material.set_shader_parameter("sway_height", [2.1, 2.1, 1.6, 0.72][i])
		_materials.append(material)
	for species in SPECIES:
		var resource := load("res://assets/models/reef/%s.glb" % species) as PackedScene
		var mesh: Mesh
		if resource != null:
			var root := resource.instantiate()
			var instance := root as MeshInstance3D
			if instance == null:
				for child in root.find_children("*", "MeshInstance3D", true, false):
					instance = child as MeshInstance3D
					break
			if instance != null:
				mesh = instance.mesh
			root.free()
		meshes.append(mesh)
		if mesh == null:
			push_warning("Missing reef mesh: " + species)
			radii.append(0.6)
		else:
			var bounds := mesh.get_aabb()
			radii.append(maxf(bounds.size.x, bounds.size.z) * 0.54)

	
func set_sun_state(direction: Vector3, color: Color, energy: float) -> void:
	for material in _materials:
		material.set_shader_parameter("sun_direction", direction.normalized())
		material.set_shader_parameter("sun_color", Vector3(color.r, color.g, color.b))
		material.set_shader_parameter("sun_energy", energy)


func _palette(habitat: int) -> Array:
	match habitat:
		SeafloorTerrainMath.ReefHabitat.RIDGE:
			return [0, 0, 9, 9, 6, 5, 10, 2, 7]
		SeafloorTerrainMath.ReefHabitat.SPONGE:
			return [3, 3, 5, 5, 1, 6, 9, 0, 10]
		SeafloorTerrainMath.ReefHabitat.KELP:
			return [4, 4, 4, 10, 10, 0, 9, 1, 8]
		_:
			return [1, 2, 2, 6, 7, 7, 8, 9, 9, 10, 0]


# Match the diagonal used by the near terrain mesh, not the underlying
# continuous noise surface. This keeps small details rooted on the actual floor.
static func sample_chunk_surface(terrain: SeafloorTerrainMath, world: Vector2, origin: Vector2, chunk_size: float, grid_n: int = 64) -> float:
	var step := chunk_size / float(grid_n)
	var cell := (world - origin) / step
	var ix := clampi(floori(cell.x), 0, grid_n - 1)
	var iz := clampi(floori(cell.y), 0, grid_n - 1)
	var x := origin.x + ix * step
	var z := origin.y + iz * step
	var u := clampf(cell.x - ix, 0.0, 1.0)
	var v := clampf(cell.y - iz, 0.0, 1.0)
	var a := terrain.sample_height(x, z)
	var d := terrain.sample_height(x + step, z + step)
	if u >= v:
		return (1.0 - u) * a + (u - v) * terrain.sample_height(x + step, z) + v * d
	return (1.0 - v) * a + (v - u) * terrain.sample_height(x, z + step) + u * d


func _can_place(occupied: Dictionary, p: Vector2, radius: float) -> bool:
	var key := Vector2i(floor(p.x / HASH_SIZE), floor(p.y / HASH_SIZE))
	for z in range(-2, 3):
		for x in range(-2, 3):
			for old: Vector3 in occupied.get(key + Vector2i(x, z), []):
				if p.distance_squared_to(Vector2(old.x, old.y)) < pow((old.z + radius) * .90, 2.0):
					return false
	if not occupied.has(key):
		occupied[key] = []
	occupied[key].append(Vector3(p.x, p.y, radius))
	return true


func build_layout(terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float) -> Array:
	var batches: Array = []
	for species in SPECIES:
		var transforms: Array[Transform3D] = []
		batches.append(transforms)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, terrain.world_seed + 11987))
	var origin := Vector2(coord) * chunk_size
	var occupied: Dictionary = {}
	var cells := maxi(1, int(round(chunk_size / CELL_SIZE)))
	var cell := chunk_size / float(cells)
	for cz in range(cells):
		for cx in range(cells):
			var center := Vector2((cx + rng.randf_range(.30, .70)) * cell, (cz + rng.randf_range(.30, .70)) * cell)
			var world_center := origin + center
			if terrain.showcase_weight(world_center.x, world_center.y) > .35:
				continue
			var height := terrain.sample_height(world_center.x, world_center.y)
			var habitat := terrain.reef_habitat_at(world_center.x, world_center.y, height)
			if habitat <= SeafloorTerrainMath.ReefHabitat.SAND_CHANNEL:
				continue
			var density := lerpf(.58, .99, smoothstep(SHALLOW_LIMIT, -24.0, height))
			if rng.randf() > density:
				continue
			var palette := _palette(habitat)
			var dominant: int = palette[rng.randi_range(0, palette.size() - 1)]
			var patch_radius := rng.randf_range(4.8, 6.7)
			# Big coral first; then fill the gaps with much cheaper detail geometry.
			for detail_pass in range(2):
				var count := rng.randi_range(10, 15) if detail_pass == 0 else rng.randi_range(8, 13)
				var placed := 0
				for i in range(count * 4):
					if placed >= count:
						break
					var angle := rng.randf_range(0.0, TAU)
					var local := center + Vector2(cos(angle), sin(angle)) * sqrt(rng.randf()) * patch_radius
					var world := origin + local
					if terrain.showcase_weight(world.x, world.y) > .35:
						continue
					var floor_y := terrain.sample_height(world.x, world.y)
					var actual_habitat := terrain.reef_habitat_at(world.x, world.y, floor_y)
					if actual_habitat <= SeafloorTerrainMath.ReefHabitat.SAND_CHANNEL:
						continue
					var normal := terrain.sample_normal(world.x, world.y, 1.6)
					if normal.y < .82:
						continue
					var kind: int
					if detail_pass == 0:
						var actual_palette := _palette(actual_habitat)
						kind = dominant if actual_habitat == habitat and rng.randf() < .40 else actual_palette[rng.randi_range(0, actual_palette.size() - 1)]
					else:
						var details := [11, 11, 12, 13, 13] if actual_habitat == SeafloorTerrainMath.ReefHabitat.KELP else [11, 12, 13, 13, 13]
						kind = details[rng.randi_range(0, details.size() - 1)]
					var size := rng.randf_range(SCALE_MIN, SCALE_MAX)
					var radius := (radii[kind] if radii.size() == SPECIES.size() else .65) * size
					var margin := radius + .30
					if local.x < margin or local.y < margin or local.x > chunk_size - margin or local.y > chunk_size - margin:
						continue
					if not _can_place(occupied, local, radius):
						continue
					var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
					if kind == 12:
						basis = Basis(Vector3.UP.cross(normal).normalized(), Vector3.UP.angle_to(normal)) * basis if normal.y < .9999 else basis
					basis = basis.scaled(Vector3.ONE * size)
					var mesh_height := meshes[kind].get_aabb().size.y if meshes.size() == SPECIES.size() and meshes[kind] != null else 1.0
					var embed := clampf(mesh_height * .10, .008, .15) * size
					var surface := sample_chunk_surface(terrain, world, origin, chunk_size)
					batches[kind].append(Transform3D(basis, Vector3(local.x, surface - embed, local.y)))
					placed += 1
	_append_showcase(batches, terrain, coord, chunk_size)
	return batches


# Dense, seeded clusters. Unlike open-ocean scatter, coral branches may
# touch and interlock. The 1 m lattice with irregular offsets fills the reef
# face; small colonies are interspersed rather than left isolated on sand.
func _append_showcase(batches: Array, terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float) -> void:
	var origin := Vector2(coord) * chunk_size
	var low := SeafloorTerrainMath.SHOWCASE_CENTER - Vector2.ONE * SeafloorTerrainMath.SHOWCASE_HALF_SIZE
	var high := SeafloorTerrainMath.SHOWCASE_CENTER + Vector2.ONE * SeafloorTerrainMath.SHOWCASE_HALF_SIZE
	if origin.x > high.x or origin.y > high.y or origin.x + chunk_size < low.x or origin.y + chunk_size < low.y:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, terrain.world_seed + 81927))
	var spacing := 1.04
	var steps := ceili(chunk_size / spacing)
	for iz in range(steps):
		for ix in range(steps):
			var local := Vector2((ix + .5 + rng.randf_range(-.33, .33)) * spacing, (iz + .5 + rng.randf_range(-.33, .33)) * spacing)
			if local.x >= chunk_size or local.y >= chunk_size:
				continue
			var world := origin + local
			var zone := terrain.showcase_weight(world.x, world.y)
			if zone <= .35:
				continue
			var mask := terrain.showcase_reef_mask(world.x, world.y)
			if mask < .12:
				continue
			var y := terrain.sample_height(world.x, world.y)
			if y < SHALLOW_LIMIT or y > -11.0:
				continue
			var normal := terrain.sample_normal(world.x, world.y, .85)
			# A slope has more actual surface area than its XZ footprint.
			# Prioritize steep banks, including their lower faces, instead
			# of leaving a bare strip underneath the reef.
			var coverage := maxf(smoothstep(.19, .62, mask), smoothstep(.12, .36, mask) * (1.0 - smoothstep(.65, .95, normal.y)))
			if rng.randf() > coverage * smoothstep(.35, .7, zone) * .99:
				continue
			var habitat := terrain.reef_habitat_at(world.x, world.y, y)
			var palette := _palette(habitat)
			# Dense branching colonies, plates and sponges. No giant rock
			# under each coral: the limestone walls are the rock themselves.
			var kind: int = palette[rng.randi_range(0, palette.size() - 1)]
			if kind == 0 or kind == 4:
				kind = [1, 2, 6, 7, 8, 9, 10][rng.randi_range(0, 6)]
			if mask > .70 and rng.randf() < .04:
				kind = 0
			elif rng.randf() < .06:
				kind = [11, 12, 13][rng.randi_range(0, 2)]
			var size := rng.randf_range(SCALE_MIN, SCALE_MAX)
			var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
			# Side-growing colonies and plates cover the steep walls instead
			# of only decorating the horizontal tops.
			var axis := Vector3.UP.cross(normal)
			if axis.length_squared() > .00001:
				var tilt := Vector3.UP.angle_to(normal)
				basis = Basis(axis.normalized(), tilt * (1.0 if kind in [9, 12, 13] else .86)) * basis
			basis = basis.scaled(Vector3.ONE * size)
			var surface := sample_chunk_surface(terrain, world, origin, chunk_size)
			var mesh_height := meshes[kind].get_aabb().size.y
			var embed := clampf(mesh_height * .12, .012, .15) * size
			batches[kind].append(Transform3D(basis, Vector3(local.x, surface - embed, local.y)))


func populate(parent: Node3D, terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float) -> void:
	var layout := build_layout(terrain, coord, chunk_size)
	var origin := Vector2(coord) * chunk_size
	var dense := origin.x < 93.0 and origin.x + chunk_size > -57.0 and origin.y < 103.0 and origin.y + chunk_size > -47.0
	var tile_count := 4 if dense else 2
	var tile_size := chunk_size / tile_count
	for kind in range(SPECIES.size()):
		if layout[kind].is_empty() or meshes[kind] == null:
			continue
		var tiles: Array = []
		for i in range(tile_count * tile_count):
			tiles.append([])
		for transform: Transform3D in layout[kind]:
			var tile := clampi(int(transform.origin.x / tile_size), 0, tile_count - 1) + tile_count * clampi(int(transform.origin.z / tile_size), 0, tile_count - 1)
			tiles[tile].append(transform)
		for tile in range(tile_count * tile_count):
			var transforms: Array = tiles[tile]
			if transforms.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[kind]
			mm.use_custom_data = true
			mm.instance_count = transforms.size()
			for i in range(transforms.size()):
				mm.set_instance_transform(i, transforms[i])
				var p: Vector3 = transforms[i].origin
				var color_seed := absi(hash(Vector3i(roundi((p.x + origin.x) * 31), roundi(p.y * 31), roundi((p.z + origin.y) * 31))))
				var variant := color_seed % 8
				# Same variant everywhere a colony is rendered, including with LOD.
				var in_showcase := terrain.showcase_weight(p.x + origin.x, p.z + origin.y) > .35
				mm.set_instance_custom_data(i, Color(float(variant) / 7.0, .68 + float(color_seed % 29) / 100.0, 0.82 if in_showcase and kind < DETAIL_START else 0.0, 1.0))
			var node := MultiMeshInstance3D.new()
			node.name = "Reef_%s_%d" % [SPECIES[kind], tile]
			node.multimesh = mm
			node.material_override = _materials[1 if kind == 4 else (2 if kind == 10 else (3 if kind == 11 else 0))]
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.lod_bias = .65 if dense else 1.0
			node.visibility_range_end = (95.0 if dense else 105.0) if kind < DETAIL_START else 55.0
			node.visibility_range_end_margin = 12.0
			node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			parent.add_child(node)


# A single hand-composed, irregular limestone arch crossing the lagoon's main
# route. The mesh has an actual navigable opening, not a heightfield bump.
func populate_showcase_arch(parent: Node3D, body: StaticBody3D, terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float, rock_material: ShaderMaterial, collision_enabled: bool) -> void:
	if coord != Vector2i.ZERO:
		return
	var z := 42.0
	var x_center := 18.0 + 8.0 * sin((z - 28.0) * .055) + 5.0 * sin((z - 28.0) * .11 + .8)
	var span := 16.0
	var left_y := sample_chunk_surface(terrain, Vector2(x_center - span, z), Vector2.ZERO, chunk_size)
	var right_y := sample_chunk_surface(terrain, Vector2(x_center + span, z), Vector2.ZERO, chunk_size)
	var apex := minf(-15.1, maxf(left_y, right_y) + 8.0)
	var rows := 40
	var sides := 20
	var vertices: Array[Vector3] = []
	var norms: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = terrain.world_seed + 72509
	var colonies: Array = []
	for kind in SPECIES:
		colonies.append([])
	for i in range(rows + 1):
		var t := float(i) / rows
		var a := t * PI
		var x := x_center - span * cos(a)
		var y := lerpf(left_y - 1.1, right_y - 1.1, t) * (1.0 - sin(a)) + apex * sin(a)
		var center := Vector3(x, y, z + sin(a * 2.0) * 1.6)
		var tangent := Vector3(span * sin(a), (apex - lerpf(left_y - 1.1, right_y - 1.1, t)) * cos(a), 3.2 * cos(a * 2.0)).normalized()
		var side := tangent.cross(Vector3.FORWARD).normalized()
		var across := side.cross(tangent).normalized()
		var r := 1.9 + .66 * pow(absf(cos(a)), 2.0) + .25 * sin(a * 7.0)
		for j in range(sides):
			var angle := TAU * float(j) / sides
			var normal := side * cos(angle) + across * sin(angle)
			var rough := 1.0 + .12 * sin(a * 27.0 + angle * 3.0) + .08 * cos(angle * 5.0 - a * 19.0)
			var p := center + normal * r * rough
			vertices.append(p)
			norms.append(normal)
			# Attach coral to the actual arch skin, including the underside.
			if i > 1 and i < rows - 1 and j % 2 == i % 2 and rng.randf() < .95:
				var kind: int = [1, 2, 3, 5, 6, 7, 8, 9, 10][rng.randi_range(0, 8)]
				var size := rng.randf_range(.8, 1.2)
				var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU))
				var axis := Vector3.UP.cross(normal)
				if axis.length_squared() > .00001:
					basis = Basis(axis.normalized(), Vector3.UP.angle_to(normal)) * basis
				elif normal.y < 0.0:
					basis = Basis(Vector3.RIGHT, PI) * basis
				colonies[kind].append(Transform3D(basis.scaled(Vector3.ONE * size), p - normal * .12))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(rows):
		for j in range(sides):
			var a := i * sides + j
			var b := i * sides + (j + 1) % sides
			var c := (i + 1) * sides + j
			var d := (i + 1) * sides + (j + 1) % sides
			for index: int in [a, b, d, a, d, c]:
				st.set_normal(norms[index])
				st.set_color(Color(.025, .99, .0, .85))
				st.add_vertex(vertices[index])
	var arch_mesh := st.commit()
	var arch := MeshInstance3D.new()
	arch.name = "LivingReefArch"
	arch.mesh = arch_mesh
	arch.material_override = rock_material
	arch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(arch)
	var col := CollisionShape3D.new()
	col.name = "ReefArchCollision"
	col.shape = arch_mesh.create_trimesh_shape()
	col.disabled = not collision_enabled
	body.add_child(col)
	for kind in range(SPECIES.size()):
		if colonies[kind].is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[kind]
		mm.use_custom_data = true
		mm.instance_count = colonies[kind].size()
		for i in range(mm.instance_count):
			mm.set_instance_transform(i, colonies[kind][i])
			mm.set_instance_custom_data(i, Color(float(rng.randi_range(0, 7)) / 7.0, .9, .82, 1.0))
		var node := MultiMeshInstance3D.new()
		node.name = "ArchCoral_" + SPECIES[kind]
		node.multimesh = mm
		node.material_override = _materials[2 if kind == 10 else 0]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 100.0
		parent.add_child(node)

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
static func sample_chunk_surface(terrain: SeafloorTerrainMath, world: Vector2, origin: Vector2, chunk_size: float, grid_n: int = 40) -> float:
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
	return batches


func populate(parent: Node3D, terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float) -> void:
	var layout := build_layout(terrain, coord, chunk_size)
	var tile_size := chunk_size * .5
	for kind in range(SPECIES.size()):
		if layout[kind].is_empty() or meshes[kind] == null:
			continue
		var tiles: Array = [[], [], [], []]
		for transform: Transform3D in layout[kind]:
			var tile := int(transform.origin.x >= tile_size) + 2 * int(transform.origin.z >= tile_size)
			tiles[tile].append(transform)
		for tile in range(4):
			var transforms: Array = tiles[tile]
			if transforms.is_empty():
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = meshes[kind]
			mm.instance_count = transforms.size()
			for i in range(transforms.size()):
				mm.set_instance_transform(i, transforms[i])
			var node := MultiMeshInstance3D.new()
			node.name = "Reef_%s_%d" % [SPECIES[kind], tile]
			node.multimesh = mm
			node.material_override = _materials[1 if kind == 4 else (2 if kind == 10 else (3 if kind == 11 else 0))]
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.visibility_range_end = 105.0 if kind < DETAIL_START else 72.0
			node.visibility_range_end_margin = 12.0
			node.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			parent.add_child(node)

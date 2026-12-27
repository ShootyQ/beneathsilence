class_name ReefScatter
extends RefCounted

## Seeded colonies of the nine original Meshy reef models. One GPU batch per
## species per near chunk; no individual scene nodes for every coral.
const SPECIES: Array[String] = [
	"blossom_reef_rock", "bubble_coral", "pink_coral", "crimson_sponge",
	"golden_kelp", "golden_tubes", "maze_coral", "turquoise_coral", "violet_coral"
]
const SHALLOW_LIMIT := -44.0
const CELL_SIZE := 18.0
const SCALE_MIN := 0.8
const SCALE_MAX := 1.2

var meshes: Array[Mesh] = []
var radii: Array[float] = []
var _materials: Array[ShaderMaterial] = []

func setup() -> void:
	meshes.clear()
	radii.clear()
	_materials.clear()
	for sway in [0.0, 0.15]:
		var material := ShaderMaterial.new()
		material.shader = preload("res://shaders/reef_colony.gdshader")
		material.set_shader_parameter("caustics_tex", load("res://assets/textures/seafloor/caustics.png"))
		material.set_shader_parameter("sway_strength", sway)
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


func build_layout(terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float) -> Array:
	var batches: Array = []
	for species in SPECIES:
		var transforms: Array[Transform3D] = []
		batches.append(transforms)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(coord.x, coord.y, terrain.world_seed + 11987))
	var origin := Vector2(coord) * chunk_size
	var occupied: Array[Vector3] = [] # local x, z, footprint radius
	var cells := int(floor(chunk_size / CELL_SIZE))
	var cell := chunk_size / float(cells)
	for cz in range(cells):
		for cx in range(cells):
			var center := Vector2((cx + rng.randf_range(.34, .66)) * cell, (cz + rng.randf_range(.34, .66)) * cell)
			var world_center := origin + center
			var height := terrain.sample_height(world_center.x, world_center.y)
			if height < SHALLOW_LIMIT or height > -11.0:
				continue
			# Mostly dense gardens on the sunlit launch shelf, progressively rarer as
			# the continental slope darkens. Bare sand channels remain between patches.
			var density := lerpf(.32, .94, smoothstep(SHALLOW_LIMIT, -24.0, height))
			if rng.randf() > density:
				continue
			var count := rng.randi_range(7, 13)
			var patch_radius := rng.randf_range(4.0, 6.7)
			var dominant := rng.randi_range(1, SPECIES.size() - 1)
			var placed := 0
			for i in range(count * 4):
				if placed >= count:
					break
				var local := center
				if i > 0:
					var angle := rng.randf_range(0.0, TAU)
					local += Vector2(cos(angle), sin(angle)) * sqrt(rng.randf()) * patch_radius
				var world := origin + local
				var floor_y := terrain.sample_height(world.x, world.y)
				if floor_y < SHALLOW_LIMIT or floor_y > -11.0:
					continue
				if world.distance_to(Vector2(2, -56)) < 20.0:
					continue
				var normal := terrain.sample_normal(world.x, world.y, 1.6)
				if normal.y < .88:
					continue
				# A larger reef rock frequently anchors a patch; favor a dominant
				# coral type with scattered different species in the same colony.
				var kind := 0 if i == 0 and rng.randf() < .55 else (dominant if rng.randf() < .55 else rng.randi_range(1, SPECIES.size() - 1))
				var size := rng.randf_range(SCALE_MIN, SCALE_MAX)
				var radius := (radii[kind] if radii.size() == SPECIES.size() else .65) * size
				var margin := radius + .35
				if local.x < margin or local.y < margin or local.x > chunk_size - margin or local.y > chunk_size - margin:
					continue
				var overlap := false
				for old in occupied:
					if local.distance_squared_to(Vector2(old.x, old.y)) < pow((old.z + radius) * .91, 2.0):
						overlap = true
						break
				if overlap:
					continue
				occupied.append(Vector3(local.x, local.y, radius))
				var basis := Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size)
				# Bury the bottom slightly to account for render mesh tessellation.
				var transform := Transform3D(basis, Vector3(local.x, floor_y - .16 * size, local.y))
				batches[kind].append(transform)
				placed += 1
	return batches


func populate(parent: Node3D, terrain: SeafloorTerrainMath, coord: Vector2i, chunk_size: float) -> void:
	var layout := build_layout(terrain, coord, chunk_size)
	for kind in range(SPECIES.size()):
		var transforms: Array = layout[kind]
		if transforms.is_empty() or meshes[kind] == null:
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[kind]
		mm.instance_count = transforms.size()
		for i in range(transforms.size()):
			mm.set_instance_transform(i, transforms[i])
		var node := MultiMeshInstance3D.new()
		node.name = "Reef_" + SPECIES[kind]
		node.multimesh = mm
		node.material_override = _materials[1 if SPECIES[kind] == "golden_kelp" else 0]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)

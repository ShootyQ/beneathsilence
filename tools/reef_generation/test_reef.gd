extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var reefs := ReefScatter.new()
	reefs.setup()
	assert(reefs.meshes.size() == 14)
	for mesh in reefs.meshes:
		assert(mesh != null)
		var arrays: Array = mesh.surface_get_arrays(0)
		assert(arrays[Mesh.ARRAY_COLOR] != null)
		assert(arrays[Mesh.ARRAY_INDEX].size() / 3 <= 2700)
		assert(absf(mesh.get_aabb().position.y) < .03)
	var terrain := SeafloorTerrainMath.new(7701)
	var habitats: Dictionary = {}
	var max_rise := 0.0
	for z in range(-256, 384, 4):
		for x in range(-256, 384, 4):
			var base := terrain.sample_base_height(x, z)
			var height := terrain.sample_height(x, z)
			var habitat := terrain.reef_habitat_at(x, z, height)
			habitats[habitat] = habitats.get(habitat, 0) + 1
			assert(height >= base - .0001 and height - base <= 5.21)
			max_rise = maxf(max_rise, height - base)
			if habitat == SeafloorTerrainMath.ReefHabitat.SAND_CHANNEL or Vector2(x - 2, z + 56).length() < 22.0:
				assert(is_equal_approx(base, height))
	assert(habitats.size() == 6 and max_rise > 2.0)
	print("PASS: all six habitat classes; maximum sampled relief ", max_rise, " m")
	var total := 0
	var per_species: Array[int] = []
	per_species.resize(14)
	per_species.fill(0)
	var deep_chunks := 0
	for z in range(-2, 3):
		for x in range(-2, 3):
			var coord := Vector2i(x, z)
			var layout := reefs.build_layout(terrain, coord, 128.0)
			assert(layout == reefs.build_layout(terrain, coord, 128.0))
			var chunk_count := 0
			for species_idx in range(layout.size()):
				for transform: Transform3D in layout[species_idx]:
					var p := transform.origin + Vector3(x * 128.0, 0, z * 128.0)
					var height := terrain.sample_height(p.x, p.z)
					assert(height >= ReefScatter.SHALLOW_LIMIT and height <= -11.0)
					var surface := ReefScatter.sample_chunk_surface(terrain, Vector2(p.x, p.z), Vector2(coord) * 128.0, 128.0)
					assert(absf(p.y - surface) < .2)
					assert(terrain.reef_habitat_at(p.x, p.z, height) > SeafloorTerrainMath.ReefHabitat.SAND_CHANNEL)
					var scale := transform.basis.get_scale()
					assert(scale.x >= .7999 and scale.x <= 1.2001)
					assert(is_equal_approx(scale.x, scale.y) and is_equal_approx(scale.x, scale.z))
					assert(Vector2(p.x - 2, p.z + 56).length() >= 22.0)
					per_species[species_idx] += 1
					chunk_count += 1
			total += chunk_count
			if chunk_count == 0:
				deep_chunks += 1
			if coord == Vector2i.ZERO:
				assert(chunk_count >= 375)
				print("Starter shelf colony count: ", chunk_count)
	for count in per_species:
		assert(count > 0)
	assert(deep_chunks > 0)
	var parent := Node3D.new()
	root.add_child(parent)
	reefs.populate(parent, terrain, Vector2i.ZERO, 128.0)
	assert(parent.get_child_count() <= 56 and parent.get_child_count() > 0)
	var rendered := 0
	for node in parent.get_children():
		assert(node is MultiMeshInstance3D)
		rendered += node.multimesh.instance_count
	print("PASS: ", total, " reef instances across 25 chunks; by species: ", per_species)
	print("PASS: ", rendered, " rendered starter-chunk instances in ", parent.get_child_count(), " GPU batches; deterministic, grounded, 20% scale variance, no deep placement")
	parent.queue_free()
	var manager := SeafloorChunkManager.new()
	root.add_child(manager)
	manager.set_process(false)
	var chunk: Node3D = manager._chunks[Vector2i.ZERO]["node"]
	assert(not chunk.find_children("Reef_*", "MultiMeshInstance3D", false, false).is_empty())
	manager.set_sun_state(Vector3.UP, Color.WHITE, 0.0)
	assert(manager._reefs._materials[0].get_shader_parameter("sun_energy") == 0.0)
	manager._spawn_or_replace_chunk(Vector2i.ZERO, 1)
	assert(manager._chunks[Vector2i.ZERO]["node"].find_children("Reef_*", "MultiMeshInstance3D", false, false).is_empty())
	manager._spawn_or_replace_chunk(Vector2i.ZERO, 0)
	chunk = manager._chunks[Vector2i.ZERO]["node"]
	var streamed := 0
	for child in chunk.get_children():
		if String(child.name).begins_with("Reef_"):
			streamed += child.multimesh.instance_count
	assert(streamed == rendered)
	print("PASS: real streamed terrain replaces and deterministically restores reef colonies; sunlight updates")
	manager.queue_free()
	await process_frame
	quit()

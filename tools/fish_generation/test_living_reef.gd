extends SceneTree

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var manager := SeafloorChunkManager.new()
	# We only need the deterministic height model, not the streamed reef nodes.
	var fish := FishSchoolManager.new()
	root.add_child(fish)
	fish.set_process(false)
	fish.setup(null, manager)
	fish.recenter_around(Vector3(4, -14, 26))
	assert(fish._batches.size() == 8)
	var count := 0
	var enabled_count := 0
	var pred := 0
	var groups := 0
	var before := []
	for batch in fish._batches:
		var cfg: Dictionary = batch["cfg"]
		var mm: MultiMesh = batch["multimesh"]
		assert(mm.instance_count == batch["fish"].size())
		var box := mm.mesh.get_aabb()
		assert(absf(box.size.z - 1.0) < .1)
		var active := 0
		for school in batch["schools"]:
			if school["enabled"]:
				groups += 1
				active += school["members"].size()
				var home: Vector3 = school["home"]
				assert(home.y > fish._sample_floor_y(home.x, home.z) and home.y < -3.0)
		assert(mm.visible_instance_count == active)
		if cfg["behavior"] in FishSchoolManager.PREDATOR_BEHAVIORS:
			assert(batch["mmi"].material_override.get_shader_parameter("use_vertex_colors"))
			assert(mm.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR] != null)
			pred += active
		count += mm.instance_count
		enabled_count += active
		before.append(batch["fish"][0]["pos"])
		print(cfg["name"], ": ", active, " active / ", mm.instance_count, " allocated; triangles ", mm.mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3)
	assert(enabled_count >= 600 and pred == 13)
	assert(groups > 75)
	# Same anchoring for repeated launch into the same reef.
	fish.recenter_around(Vector3(5, -13, 27))
	for i in range(fish._batches.size()):
		assert(fish._batches[i]["fish"][0]["pos"] == before[i])
	var elapsed := Time.get_ticks_msec()
	var hunted := false
	var fled := false
	var min_clearance := 1000.0
	for tick in range(240):
		fish._sim_time += FishSchoolManager.SIM_STEP
		fish._collect_ecology()
		for batch in fish._batches:
			fish._step_batch(batch, FishSchoolManager.SIM_STEP, Vector3(18, -17, 28), Vector3.FORWARD, false)
			if batch["cfg"]["behavior"] in FishSchoolManager.PREDATOR_BEHAVIORS:
				for school in batch["schools"]:
					hunted = hunted or float(school["hunt_time"]) > 0.0
			for f in batch["fish"]:
				if not batch["schools"][int(f["school"])]["enabled"]:
					continue
				var pos: Vector3 = f["pos"]
				assert(pos.is_finite() and (f["vel"] as Vector3).is_finite())
				var clearance := pos.y - fish._sample_floor_y(pos.x, pos.z)
				min_clearance = minf(min_clearance, clearance)
				assert(clearance >= .40 and pos.y < -1.9)
				if batch["cfg"]["behavior"] == "school":
					fled = fled or float(f["panic"]) > .10
		if tick % 4 == 0:
			for batch in fish._batches:
				fish._sync_batch_multimesh(batch, .5)
	var elapsed_ms := Time.get_ticks_msec() - elapsed
	assert(hunted and fled)
	assert((fish._batches[0]["fish"][0]["pos"] as Vector3).distance_to(before[0]) > .5)
	print("PASS: ", count, " fish, ", enabled_count, " active; ", groups, " groups and ", pred, " large predators")
	print("PASS: 12 simulated seconds, predator pursuit, prey panic and floor clearance ", min_clearance, " m; ", elapsed_ms, " ms headless")
	# Empty/deep areas should not spawn a ring of reef animals on an abyssal floor.
	var deep_pos := Vector3(0, -18, 0)
	for z in range(-1500, 1501, 100):
		for x in range(-1500, 1501, 100):
			if manager.sample_height(x, z) < -240.0:
				deep_pos = Vector3(x, -18, z)
				break
		if deep_pos.x != 0 or deep_pos.z != 0:
			break
	assert(deep_pos != Vector3(0,-18,0))
	fish.recenter_around(deep_pos)
	var deep_count := 0
	for batch in fish._batches:
		deep_count += batch["multimesh"].visible_instance_count
	assert(deep_count < enabled_count)
	print("PASS: distant deep zone populated only where suitable reef floor exists (", deep_count, " fish)")
	fish.queue_free()
	manager.free()
	await process_frame
	quit()

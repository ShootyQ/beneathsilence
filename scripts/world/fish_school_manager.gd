class_name FishSchoolManager
extends Node3D

## Biologically grounded GPU-instanced reef fish ecosystem (6 species, 6 draw calls total):
##   - Electric Coral Tang (Paracanthurus hepatus): 25-31 cm | synchronized mid-water schools (14 each)
##   - Starlight Moorish Idol (Zanclus cornutus): 20-24 cm | graceful school (12) + mated pairs (2)
##   - Threadfin Butterflyfish (Chaetodon auriga): 18-23 cm | loyal monogamous reef pairs (2 each)
##   - Ocellaris Clownfish (Amphiprion ocellaris): ~10-15 cm | tight home-bound family harems (4 each)
##   - Red Lionfish (Pterois volitans): 34-44 cm | bold solitary prowlers near rocks & wreck
##   - Mandarin Dragonet (Synchiropus splendidus): ~8-14 cm | shy bottom-hugging pairs (spooked by white floods)

const SPECIES_DEFS: Array[Dictionary] = [
	{
		"name": "ElectricCoralTang",
		"glb": "res://assets/models/fish/electric_coral_tang.glb",
		"tex": "res://assets/textures/fish/electric_coral_tang_albedo.png",
		"behavior": "school",
		"group_sizes": [14, 14],
		"size_min": 0.28,
		"size_max": 0.36,
		"cruise_speed": 2.4,
		"burst_speed": 6.2,
		"swim_freq": 7.4,
		"bend_amp": 1.05,
		"pref_depth_min": 6.5,
		"pref_depth_max": 26.0,
		"alt_min": 3.0,
		"alt_max": 18.0,
		"orbit_min": 10.0,
		"orbit_max": 19.0,
		"group_radius": 6.5,
		"sep_dist": 0.95,
		"react_dist": 9.5,
		"light_react_dist": 14.0,
		"boldness": 0.0,
	},
	{
		"name": "MoorishIdol",
		"glb": "res://assets/models/fish/moorish_idol.glb",
		"tex": "res://assets/textures/fish/moorish_idol_albedo.png",
		"behavior": "school",
		"group_sizes": [12, 2, 2],
		"size_min": 0.22,
		"size_max": 0.28,
		"cruise_speed": 1.9,
		"burst_speed": 5.0,
		"swim_freq": 6.6,
		"bend_amp": 0.95,
		"pref_depth_min": 6.5,
		"pref_depth_max": 28.0,
		"alt_min": 2.8,
		"alt_max": 16.0,
		"orbit_min": 9.0,
		"orbit_max": 17.0,
		"group_radius": 5.8,
		"sep_dist": 0.85,
		"react_dist": 8.5,
		"light_react_dist": 12.5,
		"boldness": 0.15,
	},
	{
		"name": "ThreadfinButterflyfish",
		"glb": "res://assets/models/fish/threadfin_butterflyfish.glb",
		"tex": "res://assets/textures/fish/threadfin_butterflyfish_albedo.png",
		"behavior": "reef_pair",
		"group_sizes": [2, 2, 2, 2, 2, 2],
		"size_min": 0.20,
		"size_max": 0.25,
		"cruise_speed": 1.35,
		"burst_speed": 4.0,
		"swim_freq": 7.8,
		"bend_amp": 0.95,
		"pref_depth_min": 6.0,
		"pref_depth_max": 34.0,
		"alt_min": 1.6,
		"alt_max": 6.5,
		"orbit_min": 5.5,
		"orbit_max": 11.0,
		"group_radius": 2.4,
		"sep_dist": 0.65,
		"react_dist": 7.5,
		"light_react_dist": 11.0,
		"boldness": 0.10,
	},
	{
		"name": "CoralClownfish",
		"glb": "res://assets/models/fish/coral_clownfish.glb",
		"tex": "res://assets/textures/fish/coral_clownfish_albedo.png",
		"behavior": "home_harem",
		"group_sizes": [4, 4, 4, 4],
		"size_min": 0.13,
		"size_max": 0.17,
		"cruise_speed": 0.85,
		"burst_speed": 2.6,
		"swim_freq": 9.6,
		"bend_amp": 1.25,
		"pref_depth_min": 6.0,
		"pref_depth_max": 28.0,
		"alt_min": 0.9,
		"alt_max": 3.0,
		"orbit_min": 1.0,
		"orbit_max": 2.2,
		"group_radius": 1.8,
		"sep_dist": 0.45,
		"react_dist": 6.0,
		"light_react_dist": 8.0,
		"boldness": 0.25,
	},
	{
		"name": "ReefLionfish",
		"glb": "res://assets/models/fish/reef_lionfish.glb",
		"tex": "res://assets/textures/fish/reef_lionfish_albedo.png",
		"behavior": "solitary_predator",
		"group_sizes": [1, 1, 1, 1, 1],
		"size_min": 0.36,
		"size_max": 0.46,
		"cruise_speed": 0.62,
		"burst_speed": 1.9,
		"swim_freq": 4.4,
		"bend_amp": 0.72,
		"pref_depth_min": 8.0,
		"pref_depth_max": 52.0,
		"alt_min": 1.4,
		"alt_max": 6.8,
		"orbit_min": 3.0,
		"orbit_max": 7.0,
		"group_radius": 3.0,
		"sep_dist": 1.5,
		"react_dist": 3.8,
		"light_react_dist": 4.8,
		"boldness": 0.75,
	},
	{
		"name": "MandarinDragonet",
		"glb": "res://assets/models/fish/mandarin_dragonet.glb",
		"tex": "res://assets/textures/fish/mandarin_dragonet_albedo.png",
		"behavior": "shy_bottom",
		"group_sizes": [2, 2, 2, 2, 2],
		"size_min": 0.11,
		"size_max": 0.15,
		"cruise_speed": 0.72,
		"burst_speed": 3.0,
		"swim_freq": 10.2,
		"bend_amp": 1.18,
		"pref_depth_min": 6.0,
		"pref_depth_max": 26.0,
		"alt_min": 0.65,
		"alt_max": 2.2,
		"orbit_min": 2.0,
		"orbit_max": 4.8,
		"group_radius": 2.0,
		"sep_dist": 0.42,
		"react_dist": 8.0,
		"light_react_dist": 15.5,
		"boldness": 0.0,
	},
]

# Each species batch holds: {cfg, mmi, multimesh, schools: Array[Dictionary], fish: Array[Dictionary]}
var _batches: Array[Dictionary] = []
var _submarine: SubmarineController
var _seafloor: SeafloorChunkManager
var _ocean: OceanSystem
var _active: bool = true
var _rng := RandomNumberGenerator.new()
var _sim_time: float = 0.0
var _anchor_center: Vector3 = Vector3(10.0, -16.0, 4.0)


func _ready() -> void:
	_rng.seed = 44771
	_build_species_batches()


func setup(sub: SubmarineController, sf: SeafloorChunkManager = null, ocean_sys: OceanSystem = null) -> void:
	_submarine = sub
	_seafloor = sf
	_ocean = ocean_sys
	if _submarine != null and not _submarine.state.sonar_ping_requested.is_connected(_on_sonar_ping):
		_submarine.state.sonar_ping_requested.connect(_on_sonar_ping)
	recenter_around(Vector3(10.0, -16.0, 4.0))


func set_active(enabled: bool) -> void:
	_active = enabled
	visible = enabled
	set_process(enabled)


## Re-anchors all species groups around the active dive zone while respecting each species'
## authentic depth band, seafloor altitude, and social grouping.
func recenter_around(world_pos: Vector3) -> void:
	_anchor_center = Vector3(world_pos.x, 0.0, world_pos.z)
	var group_global_idx: int = 0
	var total_groups: int = 0
	for b in _batches:
		total_groups += (b["schools"] as Array).size()
	total_groups = maxi(total_groups, 1)

	for batch in _batches:
		var cfg: Dictionary = batch["cfg"]
		var schools: Array = batch["schools"]
		var fish_list: Array = batch["fish"]
		var behavior: String = cfg["behavior"]

		for s_idx in range(schools.size()):
			var angle: float = (float(group_global_idx) / float(total_groups)) * TAU + _rng.randf_range(-0.22, 0.22)
			# Keep small benthic fish (clownfish, mandarins, pairs) closer to the dive point so you actually spot them!
			var dist_min: float = 7.0 if behavior in ["home_harem", "shy_bottom", "reef_pair"] else 11.0
			var dist_max: float = 24.0 if behavior in ["home_harem", "shy_bottom"] else 38.0
			var dist: float = _rng.randf_range(dist_min, dist_max)
			var sx: float = world_pos.x + cos(angle) * dist
			var sz: float = world_pos.z + sin(angle) * dist
			var floor_y: float = _sample_floor_y(sx, sz)
			var target_y: float = _pick_ecological_y(floor_y, cfg)

			var sch: Dictionary = schools[s_idx]
			sch["home"] = Vector3(sx, target_y, sz)
			sch["anchor"] = Vector3(sx, target_y, sz)
			sch["orbit_r"] = _rng.randf_range(float(cfg["orbit_min"]), float(cfg["orbit_max"]))
			var base_orb_spd: float = 0.08 if behavior in ["solitary_predator", "home_harem", "shy_bottom"] else 0.19
			sch["orbit_spd"] = _rng.randf_range(base_orb_spd * 0.75, base_orb_spd * 1.25) * (1.0 if (group_global_idx % 2 == 0) else -1.0)
			sch["orbit_phase"] = _rng.randf_range(0.0, TAU)
			group_global_idx += 1

		var spread_r: float = minf(float(cfg["group_radius"]) * 0.65, 4.2)
		for f in fish_list:
			var sch: Dictionary = schools[int(f["school"])]
			var home: Vector3 = sch["home"]
			var off := Vector3(
				_rng.randf_range(-spread_r, spread_r),
				_rng.randf_range(-minf(spread_r * 0.45, 1.4), minf(spread_r * 0.45, 1.4)),
				_rng.randf_range(-spread_r, spread_r)
			)
			var p: Vector3 = home + off
			var fy: float = _sample_floor_y(p.x, p.z)
			p.y = clampf(p.y, fy + float(cfg["alt_min"]), -3.2)
			f["pos"] = p
			var hdg: float = _rng.randf_range(0.0, TAU)
			f["vel"] = Vector3(cos(hdg), 0.0, sin(hdg)) * float(cfg["cruise_speed"])
			f["panic"] = 0.0

		_sync_batch_multimesh(batch)


func _on_sonar_ping() -> void:
	if not _active or _submarine == null:
		return
	var ping_pos: Vector3 = _submarine.global_position
	for batch in _batches:
		var cfg: Dictionary = batch["cfg"]
		var boldness: float = float(cfg["boldness"])
		var behavior: String = cfg["behavior"]
		for f in batch["fish"]:
			var d: float = (f["pos"] as Vector3).distance_to(ping_pos)
			if d < 32.0:
				var strength: float = (1.0 - smoothstep(7.0, 32.0, d)) * (1.0 - boldness * 0.8)
				if strength <= 0.05:
					continue
				f["panic"] = maxf(float(f["panic"]), strength * 0.95)
				if behavior == "home_harem":
					# Clownfish dart down toward their home reef patch rather than fleeing into open ocean
					var home: Vector3 = batch["schools"][int(f["school"])]["home"]
					var to_home: Vector3 = (home - (f["pos"] as Vector3) + Vector3(0.0, -0.8, 0.0)).normalized()
					f["vel"] = (f["vel"] as Vector3) + to_home * (2.0 * strength)
				else:
					var away: Vector3 = ((f["pos"] as Vector3) - ping_pos).normalized()
					f["vel"] = (f["vel"] as Vector3) + away * (2.4 * strength)


func _process(delta: float) -> void:
	if not _active or _batches.is_empty():
		return

	var dt: float = minf(delta, 0.05)
	_sim_time += dt

	var sub_pos := Vector3(0.0, -999.0, 0.0)
	var sub_fwd := Vector3(0.0, 0.0, -1.0)
	var lights_on: bool = false
	if _submarine != null and _submarine.visible:
		sub_pos = _submarine.global_position
		sub_fwd = -_submarine.global_transform.basis.z
		lights_on = _submarine.state.floodlights_on or _submarine.state.aux_spot_on

		var horiz_d: float = Vector2(sub_pos.x - _anchor_center.x, sub_pos.z - _anchor_center.z).length()
		if horiz_d > 110.0 and sub_pos.y > -75.0:
			recenter_around(sub_pos)

	for batch in _batches:
		_step_batch(batch, dt, sub_pos, sub_fwd, lights_on)
		_sync_batch_multimesh(batch)


func _step_batch(batch: Dictionary, dt: float, sub_pos: Vector3, sub_fwd: Vector3, lights_on: bool) -> void:
	var cfg: Dictionary = batch["cfg"]
	var schools: Array = batch["schools"]
	var fish_list: Array = batch["fish"]
	var behavior: String = cfg["behavior"]

	var cruise: float = float(cfg["cruise_speed"])
	var burst: float = float(cfg["burst_speed"])
	var sep_dist: float = float(cfg["sep_dist"])
	var sep_dist2: float = sep_dist * sep_dist
	var group_r: float = float(cfg["group_radius"])
	var alt_min: float = float(cfg["alt_min"])
	var alt_max: float = float(cfg["alt_max"])
	var react_r: float = float(cfg["light_react_dist"]) if lights_on else float(cfg["react_dist"])
	var boldness: float = float(cfg["boldness"])

	# Advance each group's patrol/hover anchor
	for sch in schools:
		var home: Vector3 = sch["home"]
		var t: float = _sim_time * float(sch["orbit_spd"]) + float(sch["orbit_phase"])
		var r: float = float(sch["orbit_r"])
		var ax: float = home.x + cos(t) * r
		var az: float = home.z + sin(t * (1.0 if behavior == "home_harem" else 2.0)) * (r * 0.60)
		var floor_y: float = _sample_floor_y(ax, az)
		var ay: float = _pick_ecological_y(floor_y, cfg) + sin(t * 1.4) * (0.55 if behavior in ["home_harem", "shy_bottom"] else 1.5)
		sch["anchor"] = Vector3(ax, ay, az)

	var count: int = fish_list.size()
	for i in range(count):
		var f: Dictionary = fish_list[i]
		var pos: Vector3 = f["pos"]
		var vel: Vector3 = f["vel"]
		var s_idx: int = int(f["school"])
		var sch: Dictionary = schools[s_idx]
		var anchor: Vector3 = sch["anchor"]
		var home: Vector3 = sch["home"]

		var panic: float = maxf(0.0, float(f["panic"]) - dt * 0.48)
		var steer := Vector3.ZERO

		# 1. Group cohesion / home-tether pull
		var target_pt: Vector3 = home if (behavior == "home_harem" and panic > 0.25) else anchor
		var to_anchor: Vector3 = target_pt - pos
		var dist_anchor: float = to_anchor.length()
		if dist_anchor > 0.12:
			var tether_mult: float = 3.8 if behavior == "home_harem" else (2.6 if behavior == "reef_pair" else 2.2)
			var pull_w: float = lerpf(0.65, tether_mult, clampf(dist_anchor / maxf(group_r, 0.5), 0.0, 1.6))
			steer += (to_anchor / dist_anchor) * pull_w

		# 2. Local separation & partner/school alignment
		if count > 1 and behavior != "solitary_predator":
			var sep := Vector3.ZERO
			var align := Vector3.ZERO
			var align_cnt: int = 0
			var align_r2: float = 6.0 if behavior in ["reef_pair", "home_harem", "shy_bottom"] else 18.0
			for j in range(count):
				if j == i:
					continue
				var other: Dictionary = fish_list[j]
				if int(other["school"]) != s_idx:
					continue
				var d_vec: Vector3 = pos - (other["pos"] as Vector3)
				var d2: float = d_vec.length_squared()
				if d2 > 0.0001 and d2 < sep_dist2:
					sep += d_vec / maxf(d2, 0.05)
				if d2 < align_r2:
					align += other["vel"] as Vector3
					align_cnt += 1

			steer += sep * 2.0
			if align_cnt > 0:
				var avg_vel: Vector3 = align / float(align_cnt)
				var align_w: float = 0.85 if behavior == "reef_pair" else 0.55
				steer += (avg_vel - vel) * align_w

		# 3. Submarine & floodlight reaction tailored to each species' temperament
		var from_sub: Vector3 = pos - sub_pos
		var d_sub: float = from_sub.length()
		if d_sub < react_r and d_sub > 0.05:
			var away_dir: Vector3 = from_sub / d_sub
			var in_beam: float = clampf(away_dir.dot(sub_fwd), 0.0, 1.0) if lights_on else 0.30
			# Mandarin dragonets are notoriously spooked by bright white lights!
			var light_sens: float = 1.45 if (behavior == "shy_bottom" and lights_on) else 0.85
			var urgency: float = (1.0 - d_sub / react_r) * (0.65 + in_beam * light_sens) * (1.0 - boldness * 0.72)
			if behavior == "home_harem":
				# Clownfish duck tightly back down into their home seabed territory
				var duck_dir: Vector3 = (home + Vector3(0.0, -0.6, 0.0) - pos).normalized()
				steer += duck_dir * (urgency * 7.5)
			else:
				steer += away_dir * (urgency * 10.5)
			panic = maxf(panic, clampf(urgency * 1.15, 0.0, 1.0))

		# 4. Seafloor altitude & wave surface safety envelope
		var floor_y: float = _sample_floor_y(pos.x, pos.z)
		var min_y: float = floor_y + alt_min
		var water_y: float = _ocean.get_wave_height(pos) if _ocean != null else 0.0
		var max_y: float = minf(water_y - 3.0, floor_y + alt_max + 4.0)
		if min_y > max_y:
			max_y = water_y - 2.6
			min_y = minf(min_y, max_y - 0.5)
		if pos.y < min_y:
			steer.y += (min_y - pos.y) * 5.8
		elif pos.y > max_y:
			steer.y -= (pos.y - max_y) * 5.2

		# Integrate smoothly & keep swimming angle natural
		vel += steer * dt
		var max_vy: float = 1.1 if behavior in ["solitary_predator", "shy_bottom"] else 2.2
		vel.y = clampf(vel.y, -max_vy, max_vy)
		var target_spd: float = lerpf(cruise, burst, panic)
		var spd: float = vel.length()
		if spd < 0.01:
			vel = Vector3(0.0, 0.0, -target_spd)
		else:
			var clamped_spd: float = lerpf(spd, target_spd, clampf(dt * 3.8, 0.0, 1.0))
			vel = (vel / spd) * clamped_spd

		pos += vel * dt
		pos.y = clampf(pos.y, floor_y + maxf(0.45, alt_min * 0.65), water_y - 2.0)

		f["pos"] = pos
		f["vel"] = vel
		f["panic"] = panic


func _sync_batch_multimesh(batch: Dictionary) -> void:
	var cfg: Dictionary = batch["cfg"]
	var mm: MultiMesh = batch["multimesh"]
	var mmi: MultiMeshInstance3D = batch["mmi"]
	var fish_list: Array = batch["fish"]

	var base_freq: float = float(cfg["swim_freq"])
	var base_amp: float = float(cfg["bend_amp"])
	var cruise: float = float(cfg["cruise_speed"])

	var min_p := Vector3(1e9, 1e9, 1e9)
	var max_p := Vector3(-1e9, -1e9, -1e9)

	for i in range(fish_list.size()):
		var f: Dictionary = fish_list[i]
		var pos: Vector3 = f["pos"]
		var vel: Vector3 = f["vel"]
		var sz: float = float(f["size"])
		var panic: float = float(f["panic"])

		var fwd: Vector3 = vel.normalized() if vel.length_squared() > 0.0001 else Vector3.FORWARD
		var up_ref := Vector3.UP
		if absf(fwd.dot(up_ref)) > 0.96:
			up_ref = Vector3.RIGHT
		var basis := Basis.looking_at(fwd, up_ref).scaled(Vector3.ONE * sz)
		mm.set_instance_transform(i, Transform3D(basis, pos))

		var spd_ratio: float = clampf(vel.length() / maxf(cruise, 0.1), 0.7, 2.5)
		var swim_spd: float = base_freq * lerpf(0.88, 1.95, clampf(panic + (spd_ratio - 1.0) * 0.45, 0.0, 1.0))
		var bend: float = base_amp * lerpf(0.95, 1.38, panic)
		mm.set_instance_custom_data(i, Color(float(f["phase"]), swim_spd, bend, float(f["tint"])))

		min_p = min_p.min(pos)
		max_p = max_p.max(pos)

	if fish_list.size() > 0:
		var pad := Vector3(4.0, 4.0, 4.0)
		mmi.custom_aabb = AABB(min_p - pad, (max_p - min_p) + pad * 2.0)


func _build_species_batches() -> void:
	var swim_shader := load("res://shaders/fish_swim.gdshader") as Shader
	if swim_shader == null:
		return

	for cfg in SPECIES_DEFS:
		var glb_path: String = cfg["glb"]
		var tex_path: String = cfg["tex"]
		if not ResourceLoader.exists(glb_path):
			continue

		var mesh: Mesh = _extract_mesh_from_glb(glb_path)
		if mesh == null:
			continue

		var group_sizes: Array = cfg["group_sizes"]
		var total_fish: int = 0
		for gs in group_sizes:
			total_fish += int(gs)
		if total_fish <= 0:
			continue

		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = mesh
		mm.instance_count = total_fish

		var mat := ShaderMaterial.new()
		mat.shader = swim_shader
		if ResourceLoader.exists(tex_path):
			mat.set_shader_parameter("albedo_tex", load(tex_path))

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FishSpecies_%s" % cfg["name"]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)

		var schools: Array[Dictionary] = []
		var fish_list: Array[Dictionary] = []
		for s_idx in range(group_sizes.size()):
			schools.append({
				"home": Vector3.ZERO,
				"anchor": Vector3.ZERO,
				"orbit_r": 8.0,
				"orbit_spd": 0.15,
				"orbit_phase": 0.0,
			})
			var n_in_group: int = int(group_sizes[s_idx])
			for _k in range(n_in_group):
				fish_list.append({
					"school": s_idx,
					"pos": Vector3.ZERO,
					"vel": Vector3(0.0, 0.0, -float(cfg["cruise_speed"])),
					"size": _rng.randf_range(float(cfg["size_min"]), float(cfg["size_max"])),
					"phase": _rng.randf_range(0.0, TAU),
					"tint": _rng.randf_range(0.91, 1.11),
					"panic": 0.0,
				})

		_batches.append({
			"cfg": cfg,
			"mmi": mmi,
			"multimesh": mm,
			"schools": schools,
			"fish": fish_list,
		})


func set_daylight(value: float) -> void:
	for batch in _batches:
		var instance: MultiMeshInstance3D = batch["mmi"]
		var material := instance.material_override as ShaderMaterial
		if material != null:
			material.set_shader_parameter("marine_daylight", clampf(value, 0.0, 1.0))


func _extract_mesh_from_glb(path: String) -> Mesh:
	var packed := load(path) as PackedScene
	if packed == null:
		return null
	var inst := packed.instantiate()
	var found: Mesh = null
	if inst is MeshInstance3D:
		found = (inst as MeshInstance3D).mesh
	else:
		for child in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := child as MeshInstance3D
			if mi != null and mi.mesh != null:
				found = mi.mesh
				break
	inst.free()
	return found


func _sample_floor_y(x: float, z: float) -> float:
	if _seafloor != null:
		return _seafloor.sample_height(x, z)
	return -44.0


func _pick_ecological_y(floor_y: float, cfg: Dictionary) -> float:
	var behavior: String = cfg["behavior"]
	var alt_min: float = float(cfg["alt_min"])
	var alt_max: float = float(cfg["alt_max"])
	var max_y: float = -4.2

	if behavior in ["home_harem", "shy_bottom", "reef_pair", "solitary_predator"]:
		# Benthic / reef-associated species stay anchored to an altitude band above the curved seafloor
		var y_benthic: float = floor_y + _rng.randf_range(alt_min, alt_max)
		return minf(y_benthic, max_y)

	# Mid-water cruising schools prefer their real-life depth range while staying safely off the seabed
	var desired_depth: float = _rng.randf_range(float(cfg["pref_depth_min"]), float(cfg["pref_depth_max"]))
	var y: float = -desired_depth
	var min_y: float = floor_y + alt_min
	if min_y >= max_y:
		return max_y
	return clampf(y, min_y, max_y)

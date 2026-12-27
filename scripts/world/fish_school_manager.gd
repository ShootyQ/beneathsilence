class_name FishSchoolManager
extends Node3D

## GPU-instanced coral reef fish schooling system:
##   - 1 MultiMeshInstance3D draw call per species (GPU vertex-swim shader via fish_swim.gdshader)
##   - Smooth boids schooling (cohesion, alignment, separation, seafloor/surface clearance)
##   - Dynamic reactions to Cockpit 07 proximity, floodlights, and active sonar pings
##   - Auto-repositions schools around your dive site wherever you sail R/V Savvy and launch

const SPECIES_DEFS: Array[Dictionary] = [
	{
		"name": "ElectricCoralTang",
		"glb": "res://assets/models/fish/electric_coral_tang.glb",
		"tex": "res://assets/textures/fish/electric_coral_tang_albedo.png",
		"schools": 3,
		"per_school": 18,
		"size_min": 0.44,
		"size_max": 0.64,
		"cruise_speed": 2.6,
		"burst_speed": 6.4,
		"swim_freq": 7.4,
		"bend_amp": 1.05,
		"pref_depth_min": 7.5,
		"pref_depth_max": 26.0,
		"school_radius": 7.5,
		"sep_dist": 1.25,
	},
	{
		"name": "MandarinDragonet",
		"glb": "res://assets/models/fish/mandarin_dragonet.glb",
		"tex": "res://assets/textures/fish/mandarin_dragonet_albedo.png",
		"schools": 2,
		"per_school": 18,
		"size_min": 0.38,
		"size_max": 0.56,
		"cruise_speed": 1.9,
		"burst_speed": 5.2,
		"swim_freq": 8.6,
		"bend_amp": 1.20,
		"pref_depth_min": 10.0,
		"pref_depth_max": 34.0,
		"school_radius": 6.2,
		"sep_dist": 1.15,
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


## Re-anchors all schools smoothly around a new launch/dive site so colorful fish
## always populate shallow & mid-water reefs wherever you sail R/V Savvy.
func recenter_around(world_pos: Vector3) -> void:
	_anchor_center = Vector3(world_pos.x, 0.0, world_pos.z)
	var school_global_idx: int = 0

	for batch in _batches:
		var cfg: Dictionary = batch["cfg"]
		var schools: Array = batch["schools"]
		var fish_list: Array = batch["fish"]

		for s_idx in range(schools.size()):
			var angle: float = (float(school_global_idx) / 5.0) * TAU + _rng.randf_range(-0.3, 0.3)
			var dist: float = _rng.randf_range(12.0, 36.0)
			var sx: float = world_pos.x + cos(angle) * dist
			var sz: float = world_pos.z + sin(angle) * dist
			var floor_y: float = _sample_floor_y(sx, sz)
			var target_y: float = _pick_safe_depth_y(floor_y, float(cfg["pref_depth_min"]), float(cfg["pref_depth_max"]))

			var sch: Dictionary = schools[s_idx]
			sch["home"] = Vector3(sx, target_y, sz)
			sch["anchor"] = Vector3(sx, target_y, sz)
			sch["orbit_r"] = _rng.randf_range(9.0, 18.0)
			sch["orbit_spd"] = _rng.randf_range(0.14, 0.24) * (1.0 if (school_global_idx % 2 == 0) else -1.0)
			sch["orbit_phase"] = _rng.randf_range(0.0, TAU)
			school_global_idx += 1

		for f in fish_list:
			var sch: Dictionary = schools[int(f["school"])]
			var home: Vector3 = sch["home"]
			var off := Vector3(
				_rng.randf_range(-4.5, 4.5),
				_rng.randf_range(-2.2, 2.2),
				_rng.randf_range(-4.5, 4.5)
			)
			var p: Vector3 = home + off
			var fy: float = _sample_floor_y(p.x, p.z)
			p.y = clampf(p.y, fy + 2.5, -3.5)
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
		for f in batch["fish"]:
			var d: float = (f["pos"] as Vector3).distance_to(ping_pos)
			if d < 32.0:
				var strength: float = 1.0 - smoothstep(8.0, 32.0, d)
				f["panic"] = maxf(float(f["panic"]), strength * 0.95)
				var away: Vector3 = ((f["pos"] as Vector3) - ping_pos).normalized()
				f["vel"] = (f["vel"] as Vector3) + away * (2.6 * strength)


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

		# If the player sailed far away to a brand new dive zone, smoothly bring schools near them
		var horiz_d: float = Vector2(sub_pos.x - _anchor_center.x, sub_pos.z - _anchor_center.z).length()
		if horiz_d > 115.0 and sub_pos.y > -75.0:
			recenter_around(sub_pos)

	for batch in _batches:
		_step_batch(batch, dt, sub_pos, sub_fwd, lights_on)
		_sync_batch_multimesh(batch)


func _step_batch(batch: Dictionary, dt: float, sub_pos: Vector3, sub_fwd: Vector3, lights_on: bool) -> void:
	var cfg: Dictionary = batch["cfg"]
	var schools: Array = batch["schools"]
	var fish_list: Array = batch["fish"]

	var cruise: float = float(cfg["cruise_speed"])
	var burst: float = float(cfg["burst_speed"])
	var sep_dist: float = float(cfg["sep_dist"])
	var sep_dist2: float = sep_dist * sep_dist
	var school_r: float = float(cfg["school_radius"])
	var pref_min: float = float(cfg["pref_depth_min"])
	var pref_max: float = float(cfg["pref_depth_max"])

	# Advance each school's graceful patrol anchor along a figure-8 reef path
	for sch in schools:
		var home: Vector3 = sch["home"]
		var t: float = _sim_time * float(sch["orbit_spd"]) + float(sch["orbit_phase"])
		var r: float = float(sch["orbit_r"])
		var ax: float = home.x + cos(t) * r
		var az: float = home.z + sin(t * 2.0) * (r * 0.55)
		var floor_y: float = _sample_floor_y(ax, az)
		var ay: float = _pick_safe_depth_y(floor_y, pref_min, pref_max) + sin(t * 1.3) * 1.8
		sch["anchor"] = Vector3(ax, ay, az)

	# Boids update per fish
	var count: int = fish_list.size()
	for i in range(count):
		var f: Dictionary = fish_list[i]
		var pos: Vector3 = f["pos"]
		var vel: Vector3 = f["vel"]
		var s_idx: int = int(f["school"])
		var sch: Dictionary = schools[s_idx]
		var anchor: Vector3 = sch["anchor"]

		var panic: float = maxf(0.0, float(f["panic"]) - dt * 0.45)

		var steer := Vector3.ZERO

		# 1. Soft pull toward school's patrolling anchor
		var to_anchor: Vector3 = anchor - pos
		var dist_anchor: float = to_anchor.length()
		if dist_anchor > 0.2:
			var pull_w: float = lerpf(0.65, 2.8, clampf(dist_anchor / school_r, 0.0, 1.5))
			steer += (to_anchor / dist_anchor) * pull_w

		# 2. Local separation & alignment with schoolmates (tiny O(per_school) loop)
		var sep := Vector3.ZERO
		var align := Vector3.ZERO
		var align_cnt: int = 0
		for j in range(count):
			if j == i:
				continue
			var other: Dictionary = fish_list[j]
			if int(other["school"]) != s_idx:
				continue
			var d_vec: Vector3 = pos - (other["pos"] as Vector3)
			var d2: float = d_vec.length_squared()
			if d2 > 0.0001 and d2 < sep_dist2:
				sep += d_vec / maxf(d2, 0.08)
			if d2 < 20.0:
				align += other["vel"] as Vector3
				align_cnt += 1

		steer += sep * 2.1
		if align_cnt > 0:
			var avg_vel: Vector3 = align / float(align_cnt)
			steer += (avg_vel - vel) * 0.55

		# 3. Submarine & floodlight avoidance / darting
		var from_sub: Vector3 = pos - sub_pos
		var d_sub: float = from_sub.length()
		var react_r: float = 13.5 if lights_on else 9.0
		if d_sub < react_r and d_sub > 0.05:
			var away_dir: Vector3 = from_sub / d_sub
			var in_beam: float = clampf(away_dir.dot(sub_fwd), 0.0, 1.0) if lights_on else 0.35
			var urgency: float = (1.0 - d_sub / react_r) * (0.75 + in_beam * 0.85)
			steer += away_dir * (urgency * 11.5)
			panic = maxf(panic, clampf(urgency * 1.15, 0.0, 1.0))

		# 4. Seafloor & ocean surface safety envelope
		var floor_y: float = _sample_floor_y(pos.x, pos.z)
		var min_y: float = floor_y + 2.2
		var water_y: float = _ocean.get_wave_height(pos) if _ocean != null else 0.0
		var max_y: float = water_y - 3.2
		if pos.y < min_y:
			steer.y += (min_y - pos.y) * 5.5
		elif pos.y > max_y:
			steer.y -= (pos.y - max_y) * 6.0

		# Integrate smoothly & clamp velocity to cruise..burst range
		vel += steer * dt
		# Keep vertical pitch graceful (real fish don't nose-dive vertically)
		vel.y = clampf(vel.y, -2.4, 2.4)
		var target_spd: float = lerpf(cruise, burst, panic)
		var spd: float = vel.length()
		if spd < 0.01:
			vel = Vector3(0.0, 0.0, -target_spd)
		else:
			var clamped_spd: float = lerpf(spd, target_spd, clampf(dt * 3.8, 0.0, 1.0))
			vel = (vel / spd) * clamped_spd

		pos += vel * dt
		pos.y = clampf(pos.y, floor_y + 1.1, water_y - 2.0)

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
		# Fish mesh nose points along -Z, so Basis.looking_at(fwd, up) aligns nose directly with velocity!
		var basis := Basis.looking_at(fwd, up_ref).scaled(Vector3.ONE * sz)
		mm.set_instance_transform(i, Transform3D(basis, pos))

		var spd_ratio: float = clampf(vel.length() / maxf(cruise, 0.1), 0.7, 2.4)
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

		var total_fish: int = int(cfg["schools"]) * int(cfg["per_school"])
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
		mmi.name = "FishSchool_%s" % cfg["name"]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)

		var schools: Array[Dictionary] = []
		for _s in range(int(cfg["schools"])):
			schools.append({
				"home": Vector3.ZERO,
				"anchor": Vector3.ZERO,
				"orbit_r": 12.0,
				"orbit_spd": 0.18,
				"orbit_phase": 0.0,
			})

		var fish_list: Array[Dictionary] = []
		for s_idx in range(int(cfg["schools"])):
			for _k in range(int(cfg["per_school"])):
				fish_list.append({
					"school": s_idx,
					"pos": Vector3.ZERO,
					"vel": Vector3(0.0, 0.0, -float(cfg["cruise_speed"])),
					"size": _rng.randf_range(float(cfg["size_min"]), float(cfg["size_max"])),
					"phase": _rng.randf_range(0.0, TAU),
					"tint": _rng.randf_range(0.90, 1.12),
					"panic": 0.0,
				})

		_batches.append({
			"cfg": cfg,
			"mmi": mmi,
			"multimesh": mm,
			"schools": schools,
			"fish": fish_list,
		})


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
	return -48.0


func _pick_safe_depth_y(floor_y: float, pref_min: float, pref_max: float) -> float:
	var desired_depth: float = _rng.randf_range(pref_min, pref_max)
	var y: float = -desired_depth
	var min_y: float = floor_y + 3.5
	var max_y: float = -4.5
	if min_y >= max_y:
		return max_y
	return clampf(y, min_y, max_y)

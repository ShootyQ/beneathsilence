class_name FishSchoolManager
extends Node3D

## Living reef ecosystem: habitat-bound schools, pairs, families and predators.
## One GPU MultiMesh per species; fixed-step group-local simulation with
## interpolated rendering and a cached triangle-matched floor sampler.
const SIM_STEP := 1.0 / 20.0
const MAX_SIM_STEPS := 3
const SHOWCASE_CENTER := Vector3(18.0, 0.0, 28.0)
const PREDATOR_BEHAVIORS := ["patrol_predator", "ambush_predator"]

const SPECIES_DEFS: Array[Dictionary] = [
	{
		"name": "ElectricCoralTang",
		"glb": "res://assets/models/fish/electric_coral_tang.glb",
		"tex": "res://assets/textures/fish/electric_coral_tang_albedo.png",
		"behavior": "school",
		"group_sizes": [40, 44, 32, 36, 40, 48, 40, 36],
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
		"group_radius": 8.5,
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
		"group_sizes": [24, 28, 20, 24, 20, 16, 2, 2, 2, 2],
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
		"group_radius": 7.0,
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
		"group_sizes": [2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2],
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
		"group_sizes": [5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5],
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
		"group_sizes": [1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1],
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
		"group_sizes": [2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2],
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
	{
		"name": "SilverReefShark", "glb": "res://assets/models/fish/silver_reef_shark.glb",
		"tex": "", "behavior": "patrol_predator", "group_sizes": [1, 1, 1],
		"size_min": 1.65, "size_max": 2.35, "cruise_speed": 2.3, "burst_speed": 5.2,
		"swim_freq": 3.6, "bend_amp": .60, "pref_depth_min": 7.0, "pref_depth_max": 31.0,
		"alt_min": 3.5, "alt_max": 24.0, "orbit_min": 18.0, "orbit_max": 28.0,
		"group_radius": 8.0, "sep_dist": 2.3, "react_dist": 10.0, "light_react_dist": 13.0, "boldness": .65,
	},
	{
		"name": "SilverBarracuda", "glb": "res://assets/models/fish/silver_barracuda.glb",
		"tex": "", "behavior": "ambush_predator", "group_sizes": [3, 3, 2, 2],
		"size_min": .80, "size_max": 1.35, "cruise_speed": 1.45, "burst_speed": 6.5,
		"swim_freq": 4.5, "bend_amp": .46, "pref_depth_min": 5.5, "pref_depth_max": 26.0,
		"alt_min": 2.6, "alt_max": 20.0, "orbit_min": 7.0, "orbit_max": 15.0,
		"group_radius": 4.5, "sep_dist": 1.6, "react_dist": 8.0, "light_react_dist": 11.0, "boldness": .48,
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
var _accumulator := 0.0
var _floor_cache: Dictionary = {}
var _predator_contacts: Array[Vector3] = []
var _prey_anchors: Array[Vector3] = []
var _last_region := Vector2i(99999, 99999)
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


## Reef-bound local ecosystem, with a fixed home region in the showcase.
## The seeded region only changes after travelling well beyond the visible reef.
func recenter_around(world_pos: Vector3) -> void:
	var distance_to_showcase := Vector2(world_pos.x - SHOWCASE_CENTER.x, world_pos.z - SHOWCASE_CENTER.z).length()
	var center := Vector3(world_pos.x, 0.0, world_pos.z)
	if distance_to_showcase < 125.0:
		center = SHOWCASE_CENTER
	else:
		center.x = roundf(center.x / 96.0) * 96.0
		center.z = roundf(center.z / 96.0) * 96.0
	_anchor_center = center
	_last_region = Vector2i(roundi(center.x), roundi(center.z))
	_rng.seed = hash(Vector3i(_last_region.x, _last_region.y, 44771))
	_floor_cache.clear()
	_accumulator = 0.0

	for batch in _batches:
		var cfg: Dictionary = batch["cfg"]
		var schools: Array = batch["schools"]
		var fish_list: Array = batch["fish"]
		var behavior: String = cfg["behavior"]
		var benthic := behavior in ["home_harem", "shy_bottom", "reef_pair", "solitary_predator"]
		var predator := behavior in PREDATOR_BEHAVIORS
		for s_idx in range(schools.size()):
			var sch: Dictionary = schools[s_idx]
			var chosen := Vector3.ZERO
			var found := false
			for attempt in range(45):
				var angle := (float(s_idx) / maxf(float(schools.size()), 1.0)) * TAU + _rng.randf_range(-PI, PI)
				var radius := _rng.randf_range(8.0, 65.0 if benthic else 76.0)
				if predator:
					radius = _rng.randf_range(24.0, 76.0) if behavior == "patrol_predator" else _rng.randf_range(12.0, 55.0)
				var sx := center.x + cos(angle) * radius
				var sz := center.z + sin(angle) * radius
				var floor_y := _sample_floor_y(sx, sz)
				if floor_y < -49.0 or floor_y > -10.0:
					continue
				if _seafloor != null and benthic:
					var habitat := _seafloor.terrain_math.reef_habitat_at(sx, sz, floor_y)
					if habitat <= SeafloorTerrainMath.ReefHabitat.SAND_CHANNEL:
						continue
				# Sharks favor the open reef edge instead of squeezing into coral.
				if behavior == "patrol_predator" and floor_y > -22.0:
					continue
				var away_from_arch := Vector2(sx - 27.2, sz - 42.0).length()
				if away_from_arch < 9.0:
					continue
				var y := _pick_ecological_y(floor_y, cfg)
				chosen = Vector3(sx, y, sz)
				found = true
				break
			sch["enabled"] = found
			sch["home"] = chosen
			sch["anchor"] = chosen
			sch["altitude"] = chosen.y - _sample_floor_y(chosen.x, chosen.z) if found else float(cfg["alt_min"])
			sch["orbit_r"] = _rng.randf_range(float(cfg["orbit_min"]), float(cfg["orbit_max"]))
			var base_speed := .08 if benthic else (.075 if predator else .13)
			sch["orbit_spd"] = _rng.randf_range(base_speed * .78, base_speed * 1.22) * (1.0 if s_idx % 2 == 0 else -1.0)
			sch["orbit_phase"] = _rng.randf_range(0.0, TAU)
			sch["hunt_time"] = 0.0
			sch["hunt_cooldown"] = _rng.randf_range(5.0, 19.0)

		for f in fish_list:
			var sch: Dictionary = schools[int(f["school"])]
			var spread := minf(float(cfg["group_radius"]) * .72, 5.5)
			var home: Vector3 = sch["home"]
			var off := Vector3(_rng.randf_range(-spread, spread), _rng.randf_range(-minf(spread * .42, 2.3), minf(spread * .42, 2.3)), _rng.randf_range(-spread, spread))
			var p := home + off
			p.y = clampf(p.y, _sample_floor_y(p.x, p.z) + float(cfg["alt_min"]), -3.2)
			f["pos"] = p
			f["prev_pos"] = p
			var hdg := _rng.randf_range(0.0, TAU)
			f["vel"] = Vector3(cos(hdg), 0.0, sin(hdg)) * float(cfg["cruise_speed"])
			f["prev_vel"] = f["vel"]
			f["panic"] = 0.0
		_sync_batch_multimesh(batch, 1.0)


func _collect_ecology() -> void:
	_predator_contacts.clear()
	_prey_anchors.clear()
	for batch in _batches:
		var behavior: String = batch["cfg"]["behavior"]
		if behavior in PREDATOR_BEHAVIORS:
			for f in batch["fish"]:
				if batch["schools"][int(f["school"])]["enabled"]:
					_predator_contacts.append(f["pos"])
		elif behavior == "school":
			for school in batch["schools"]:
				if school["enabled"]:
					_prey_anchors.append(school["anchor"])


func _is_shallow_region(pos: Vector3) -> bool:
	return pos.y > -75.0


func _on_sonar_ping() -> void:
	if not _active or _submarine == null:
		return
	var ping_pos: Vector3 = _submarine.global_position
	for batch in _batches:
		var cfg: Dictionary = batch["cfg"]
		var boldness: float = float(cfg["boldness"])
		var behavior: String = cfg["behavior"]
		for f in batch["fish"]:
			if not batch["schools"][int(f["school"])]["enabled"]:
				continue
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
	var sub_pos := Vector3(0.0, -999.0, 0.0)
	var sub_fwd := Vector3.FORWARD
	var lights_on := false
	if _submarine != null and _submarine.visible:
		sub_pos = _submarine.global_position
		sub_fwd = -_submarine.global_transform.basis.z
		lights_on = _submarine.state.floodlights_on or _submarine.state.aux_spot_on
		# The reef ecosystem is far outside useful viewing range here.
		# Pause it completely until the sub returns to the coastal depths.
		if sub_pos.y < -85.0:
			visible = false
			_accumulator = 0.0
			return
		visible = true
		var distance := Vector2(sub_pos.x - _anchor_center.x, sub_pos.z - _anchor_center.z).length()
		if distance > 155.0 and _is_shallow_region(sub_pos):
			recenter_around(sub_pos)
	_accumulator = minf(_accumulator + delta, SIM_STEP * MAX_SIM_STEPS)
	while _accumulator >= SIM_STEP:
		_sim_time += SIM_STEP
		_collect_ecology()
		for batch in _batches:
			_step_batch(batch, SIM_STEP, sub_pos, sub_fwd, lights_on)
		_accumulator -= SIM_STEP
	var alpha := clampf(_accumulator / SIM_STEP, 0.0, 1.0)
	for batch in _batches:
		_sync_batch_multimesh(batch, alpha)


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

	var predator := behavior in PREDATOR_BEHAVIORS
	var benthic := behavior in ["home_harem", "shy_bottom", "reef_pair", "solitary_predator"]
	# Move center of each school smoothly with a stable depth preference.
	for sch in schools:
		if not sch["enabled"]:
			continue
		var home: Vector3 = sch["home"]
		var t: float = _sim_time * float(sch["orbit_spd"]) + float(sch["orbit_phase"])
		var r: float = float(sch["orbit_r"])
		var ax: float = home.x + cos(t) * r
		var az: float = home.z + sin(t * (1.0 if behavior in ["home_harem", "patrol_predator"] else 1.45)) * r * .72
		var floor_y := _sample_floor_y(ax, az)
		var ay := floor_y + float(sch["altitude"]) if benthic else home.y
		ay = clampf(ay + sin(t * 1.4) * (.35 if benthic else 1.1), floor_y + alt_min, -4.0)
		var target := Vector3(ax, ay, az)
		if predator:
			var hunt := maxf(0., float(sch["hunt_time"]) - dt)
			var cooldown := maxf(0., float(sch["hunt_cooldown"]) - dt)
			var closest := Vector3.ZERO
			var best := 18.0 * 18.0
			var centroid: Vector3 = sch["anchor"]
			if not sch["members"].is_empty():
				centroid = fish_list[int(sch["members"][0])]["pos"]
			for prey in _prey_anchors:
				var d2 := centroid.distance_squared_to(prey)
				if d2 < best and prey.distance_to(home) < 36.0:
					best = d2
					closest = prey
			if hunt <= 0.0 and cooldown <= 0.0 and best < 18.0 * 18.0:
				hunt = 3.0 if behavior == "ambush_predator" else 2.2
				cooldown = 16.0 if behavior == "ambush_predator" else 23.0
			if hunt > 0.0 and best < 18.0 * 18.0:
				target = closest
			sch["hunt_time"] = hunt
			sch["hunt_cooldown"] = cooldown
		elif behavior == "school":
			# The school veers away as a group before individual panic disperses it.
			for contact in _predator_contacts:
				var away := target - contact
				var d := away.length()
				if d > .05 and d < 12.0:
					target += away / d * (12.0 - d) * .55
		var old_anchor: Vector3 = sch["anchor"]
		sch["anchor"] = old_anchor.lerp(target, minf(dt * 2.0, 1.0))

	var count: int = fish_list.size()
	for fish in fish_list:
		fish["prev_pos"] = fish["pos"]
		fish["prev_vel"] = fish["vel"]
	for i in range(count):
		var f: Dictionary = fish_list[i]
		var pos: Vector3 = f["pos"]
		var vel: Vector3 = f["vel"]
		var s_idx: int = int(f["school"])
		var sch: Dictionary = schools[s_idx]
		if not sch["enabled"]:
			continue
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
		if sch["members"].size() > 1 and behavior not in ["solitary_predator", "patrol_predator"]:
			var sep := Vector3.ZERO
			var align := Vector3.ZERO
			var align_cnt: int = 0
			var align_r2: float = 6.0 if behavior in ["reef_pair", "home_harem", "shy_bottom"] else 18.0
			for j in sch["members"]:
				if j == i:
					continue
				var other: Dictionary = fish_list[j]
				var d_vec: Vector3 = pos - (other["prev_pos"] as Vector3)
				var d2: float = d_vec.length_squared()
				if d2 > 0.0001 and d2 < sep_dist2:
					sep += d_vec / maxf(d2, 0.05)
				if d2 < align_r2:
					align += other["prev_vel"] as Vector3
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

		if predator:
			if float(sch["hunt_time"]) > 0.0:
				panic = maxf(panic, .72)
			# Larger animals give the sub extra room and never target it.
			if d_sub < 7.0 and d_sub > .05:
				steer += from_sub.normalized() * (7.0 - d_sub) * 1.6
		elif behavior != "solitary_predator":
			for contact in _predator_contacts:
				var away := pos - contact
				var distance := away.length()
				if distance > .05 and distance < 10.0:
					var urgency := 1.0 - distance / 10.0
					steer += away / distance * urgency * 9.0
					panic = maxf(panic, urgency * .9)

		# 4. Seafloor altitude & wave surface safety envelope
		var floor_y: float = _sample_floor_y(pos.x, pos.z)
		var ahead := pos + vel.normalized() * (3.2 if predator else 1.6)
		var ahead_floor := _sample_floor_y(ahead.x, ahead.z)
		# Look ahead to climb or turn before steep reef walls.
		if ahead_floor + alt_min > pos.y:
			steer.y += clampf(ahead_floor + alt_min - pos.y, 0.0, 5.0) * 3.6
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

		var proposed := pos + vel * dt
		var next_floor := _sample_floor_y(proposed.x, proposed.z)
		var clearance := maxf(.45, alt_min * .66)
		if proposed.y < next_floor + clearance and next_floor > floor_y + .28:
			# Steer along the wall rather than teleporting over it.
			vel.x *= -.45
			vel.z *= -.45
			proposed = pos + vel * dt
			next_floor = _sample_floor_y(proposed.x, proposed.z)
		proposed.y = clampf(proposed.y, next_floor + clearance, water_y - 2.0)
		# The arch spans the central passage; avoid its stone tube, not its opening.
		proposed = _avoid_showcase_arch(pos, proposed, float(f["size"]))
		pos = proposed

		f["pos"] = pos
		f["vel"] = vel
		f["panic"] = panic


func _avoid_showcase_arch(old_pos: Vector3, proposed: Vector3, length_m: float) -> Vector3:
	if _seafloor == null or absf(proposed.z - 42.0) > 4.6 or absf(proposed.x - 27.16) > 19.0:
		return proposed
	var x := clampf((proposed.x - 27.16) / 16.0, -1.0, 1.0)
	var a := acos(-x)
	var left := _sample_floor_y(27.16 - 16.0, 42.0)
	var right := _sample_floor_y(27.16 + 16.0, 42.0)
	var apex := minf(-15.1, maxf(left, right) + 8.0)
	var cy := lerpf(left - 1.1, right - 1.1, a / PI) * (1.0 - sin(a)) + apex * sin(a)
	var cz := 42.0 + sin(a * 2.0) * 1.6
	var r := 2.8 + length_m * .35
	var radial := Vector2(proposed.y - cy, proposed.z - cz)
	if radial.length() < r:
		# Prefer retreating along the already-safe approach rather than
		# crossing limestone. Fish can swim below or above the bridge.
		if old_pos.distance_squared_to(Vector3(proposed.x, cy, cz)) >= r * r:
			return old_pos
		var away := radial.normalized() if radial.length() > .01 else Vector2(0., -1.)
		proposed.y = cy + away.x * r
		proposed.z = cz + away.y * r
		proposed.y = maxf(proposed.y, _sample_floor_y(proposed.x, proposed.z) + .45)
	return proposed


func _sync_batch_multimesh(batch: Dictionary, alpha: float = 1.0) -> void:
	var cfg: Dictionary = batch["cfg"]
	var mm: MultiMesh = batch["multimesh"]
	var mmi: MultiMeshInstance3D = batch["mmi"]
	var fish_list: Array = batch["fish"]

	var base_freq: float = float(cfg["swim_freq"])
	var base_amp: float = float(cfg["bend_amp"])
	var cruise: float = float(cfg["cruise_speed"])

	var min_p := Vector3(1e9, 1e9, 1e9)
	var max_p := Vector3(-1e9, -1e9, -1e9)

	var visible_count := 0
	for f: Dictionary in fish_list:
		if not batch["schools"][int(f["school"])]["enabled"]:
			continue
		var pos: Vector3 = (f["prev_pos"] as Vector3).lerp(f["pos"], alpha)
		var vel: Vector3 = (f["prev_vel"] as Vector3).lerp(f["vel"], alpha)
		var sz: float = float(f["size"])
		var panic: float = float(f["panic"])

		var fwd: Vector3 = vel.normalized() if vel.length_squared() > 0.0001 else Vector3.FORWARD
		var up_ref := Vector3.UP
		if absf(fwd.dot(up_ref)) > 0.96:
			up_ref = Vector3.RIGHT
		var basis := Basis.looking_at(fwd, up_ref).scaled(Vector3.ONE * sz)
		mm.set_instance_transform(visible_count, Transform3D(basis, pos))

		var spd_ratio: float = clampf(vel.length() / maxf(cruise, 0.1), 0.7, 2.5)
		var swim_spd: float = base_freq * lerpf(0.88, 1.95, clampf(panic + (spd_ratio - 1.0) * 0.45, 0.0, 1.0))
		var bend: float = base_amp * lerpf(0.95, 1.38, panic)
		mm.set_instance_custom_data(visible_count, Color(float(f["phase"]), swim_spd, bend, float(f["tint"])))
		visible_count += 1

		min_p = min_p.min(pos)
		max_p = max_p.max(pos)

	mm.visible_instance_count = visible_count
	if visible_count > 0:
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
		mm.visible_instance_count = 0

		var mat := ShaderMaterial.new()
		mat.shader = swim_shader
		if not tex_path.is_empty() and ResourceLoader.exists(tex_path):
			mat.set_shader_parameter("albedo_tex", load(tex_path))
		else:
			mat.set_shader_parameter("use_vertex_colors", true)
			mat.set_shader_parameter("color_vibrancy", 1.0)
			mat.set_shader_parameter("rim_iridescence", .10)

		var mmi := MultiMeshInstance3D.new()
		mmi.name = "FishSpecies_%s" % cfg["name"]
		mmi.multimesh = mm
		mmi.material_override = mat
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mmi.lod_bias = .75 if cfg["behavior"] in PREDATOR_BEHAVIORS else .5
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
				"enabled": false,
				"members": [],
				"altitude": 3.0,
				"hunt_time": 0.0,
				"hunt_cooldown": 0.0,
			})
			var n_in_group: int = int(group_sizes[s_idx])
			for _k in range(n_in_group):
				schools[s_idx]["members"].append(fish_list.size())
				fish_list.append({
					"school": s_idx,
					"pos": Vector3.ZERO,
					"prev_pos": Vector3.ZERO,
					"prev_vel": Vector3.FORWARD,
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


func _floor_vertex(key: Vector2i) -> float:
	if not _floor_cache.has(key):
		if _floor_cache.size() >= 22000:
			_floor_cache.clear()
		_floor_cache[key] = _seafloor.sample_height(float(key.x) * 2.0, float(key.y) * 2.0)
	return float(_floor_cache[key])


func _sample_floor_y(x: float, z: float) -> float:
	if _seafloor == null:
		return -44.0
	var p := Vector2(x, z) * .5
	var key := Vector2i(floori(p.x), floori(p.y))
	var uv := p - Vector2(key)
	var a := _floor_vertex(key)
	var d := _floor_vertex(key + Vector2i.ONE)
	if uv.x >= uv.y:
		return (1.0 - uv.x) * a + (uv.x - uv.y) * _floor_vertex(key + Vector2i.RIGHT) + uv.y * d
	return (1.0 - uv.y) * a + (uv.y - uv.x) * _floor_vertex(key + Vector2i.DOWN) + uv.x * d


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

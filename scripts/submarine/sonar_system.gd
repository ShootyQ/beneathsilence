class_name SonarSystem
extends Node3D

## Real 3D radial active/passive submarine sonar scanner feeding live terrain hits and
## points of interest (wrecks, ruins, vents) into shaders/sonar_scope.gdshader.

const MAX_BLIPS: int = 32
const BLIP_FADE_RATE: float = 0.24

var state: SubmarineState
var sonar_material: ShaderMaterial
var sub_body: Node3D

var _sweep_angle: float = 0.0
var _ping_ring: float = -0.2
var _blips: Array[Dictionary] = [] # {world_pos: Vector3, strength: float, is_poi: float}
var _ray_accum: float = 0.0
var _burst_pending := false


func setup(sub_state: SubmarineState, mat: ShaderMaterial, carrier: Node3D) -> void:
	state = sub_state
	sonar_material = mat
	sub_body = carrier
	state.sonar_ping_requested.connect(_on_ping_requested)


func _on_ping_requested() -> void:
	_ping_ring = 0.01
	_burst_pending = true


func _physics_process(delta: float) -> void:
	if state == null or sonar_material == null or sub_body == null:
		return

	var powered: bool = state.is_sonar_powered()
	sonar_material.set_shader_parameter("power_on", 1.0 if powered else 0.0)
	sonar_material.set_shader_parameter("sonar_mode", state.sonar_mode)
	sonar_material.set_shader_parameter("sonar_gain", state.sonar_gain)

	if not powered:
		_burst_pending = false
		return

	# Physics space can be locked during mouse and keyboard callbacks.
	if _burst_pending:
		_burst_pending = false
		_perform_active_burst_scan()

	# Advance rotating sweep in Active Auto mode
	if state.sonar_mode == 2:
		var prev_ang: float = _sweep_angle
		_sweep_angle = fposmod(_sweep_angle + delta * 1.45 * state.sonar_sweep_speed, TAU)
		_ray_accum += delta
		if _ray_accum >= 0.09:
			_ray_accum = 0.0
			_cast_sweep_ray(_sweep_angle)
			_scan_pois_near_angle(prev_ang, _sweep_angle)
	elif state.sonar_mode == 1:
		# Passive mode detects emitting POIs softly without broadcasting an active ping
		_ray_accum += delta
		if _ray_accum >= 0.35:
			_ray_accum = 0.0
			_scan_pois_passive()

	# Expand active ping pulse ring
	if _ping_ring >= 0.0:
		_ping_ring += delta * 1.15
		if _ping_ring > 1.25:
			_ping_ring = -0.2

	# Decay phosphor blips smoothly
	for i in range(_blips.size() - 1, -1, -1):
		_blips[i]["strength"] = float(_blips[i]["strength"]) - delta * BLIP_FADE_RATE
		if float(_blips[i]["strength"]) <= 0.01:
			_blips.remove_at(i)

	_upload_blips_to_shader()


func _cast_sweep_ray(angle: float) -> void:
	var space_state := get_world_3d().direct_space_state
	if space_state == null:
		return

	var max_range: float = state.get_sonar_range()
	var origin: Vector3 = sub_body.global_position
	var local_dir := Vector3(sin(angle), -0.14, -cos(angle)).normalized()
	var world_dir: Vector3 = (sub_body.global_transform.basis * local_dir).normalized()

	var query := PhysicsRayQueryParameters3D.create(origin + world_dir * 3.0, origin + world_dir * max_range)
	query.collision_mask = 1
	var hit: Dictionary = space_state.intersect_ray(query)
	if not hit.is_empty():
		var hit_pos: Vector3 = hit["position"]
		var dist_frac: float = origin.distance_to(hit_pos) / max_range
		var strength: float = clampf(1.15 - dist_frac * 0.65, 0.25, 1.0)
		_add_blip(hit_pos, strength, 0.0)


func _perform_active_burst_scan() -> void:
	if sub_body == null:
		return
	# 16-direction instant 360-degree terrain + POI pulse
	for i in range(16):
		var a: float = (float(i) / 16.0) * TAU
		_cast_sweep_ray(a)
	var max_range: float = state.get_sonar_range()
	var origin: Vector3 = sub_body.global_position
	for node in get_tree().get_nodes_in_group("sonar_poi"):
		if node is Node3D:
			var n3 := node as Node3D
			var d: float = origin.distance_to(n3.global_position)
			if d <= max_range:
				_add_blip(n3.global_position, 1.2, 1.0)


func _scan_pois_near_angle(_prev_a: float, cur_a: float) -> void:
	var max_range: float = state.get_sonar_range()
	var origin: Vector3 = sub_body.global_position
	var inv_basis: Basis = sub_body.global_transform.basis.inverse()

	for node in get_tree().get_nodes_in_group("sonar_poi"):
		if not (node is Node3D):
			continue
		var n3 := node as Node3D
		var local_p: Vector3 = inv_basis * (n3.global_position - origin)
		var horiz := Vector2(local_p.x, local_p.z)
		if horiz.length() > max_range:
			continue
		var poi_ang: float = fposmod(atan2(horiz.x, -horiz.y), TAU)
		var diff: float = absf(poi_ang - cur_a)
		diff = minf(diff, TAU - diff)
		if diff < 0.35:
			_add_blip(n3.global_position, 1.15, 1.0)


func _scan_pois_passive() -> void:
	var max_range: float = state.get_sonar_range() * 1.15
	var origin: Vector3 = sub_body.global_position
	for node in get_tree().get_nodes_in_group("sonar_poi"):
		if node is Node3D:
			var n3 := node as Node3D
			if origin.distance_to(n3.global_position) <= max_range:
				_add_blip(n3.global_position, 0.72, 1.0)


func _add_blip(world_pos: Vector3, strength: float, is_poi: float) -> void:
	# Merge with nearby blip to keep scope clean
	for b in _blips:
		var bp: Vector3 = b["world_pos"]
		if bp.distance_squared_to(world_pos) < 36.0 and absf(float(b["is_poi"]) - is_poi) < 0.1:
			b["world_pos"] = world_pos
			b["strength"] = maxf(float(b["strength"]), strength)
			return
	_blips.push_front({
		"world_pos": world_pos,
		"strength": strength,
		"is_poi": is_poi,
	})
	if _blips.size() > MAX_BLIPS:
		_blips.resize(MAX_BLIPS)


func _upload_blips_to_shader() -> void:
	var max_range: float = state.get_sonar_range()
	var origin: Vector3 = sub_body.global_position
	var inv_basis: Basis = sub_body.global_transform.basis.inverse()

	var packed: Array[Vector4] = []
	packed.resize(MAX_BLIPS)
	var count: int = 0

	for b in _blips:
		if count >= MAX_BLIPS:
			break
		var local_p: Vector3 = inv_basis * (Vector3(b["world_pos"]) - origin)
		var nx: float = local_p.x / max_range
		var nz: float = local_p.z / max_range # negative = ahead (-Y in sonar UV)
		if nx * nx + nz * nz <= 0.94:
			packed[count] = Vector4(nx, nz, float(b["strength"]), float(b["is_poi"]))
			count += 1

	for i in range(count, MAX_BLIPS):
		packed[i] = Vector4.ZERO

	sonar_material.set_shader_parameter("sweep_angle", _sweep_angle)
	sonar_material.set_shader_parameter("ping_ring_radius", _ping_ring)
	sonar_material.set_shader_parameter("blip_count", count)
	sonar_material.set_shader_parameter("blips", packed)

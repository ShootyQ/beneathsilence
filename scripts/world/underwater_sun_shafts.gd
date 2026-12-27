class_name UnderwaterSunShafts
extends Node3D

## Lightweight, laptop-friendly volumetric underwater sun shafts (god-rays):
##   - Single merged Multi-Ribbon mesh (1 draw call total, zero VolumetricFog overhead)
##   - Dynamically tilted along the refracted sun vector (Snell's law, eta = 0.75)
##   - Automatically turns off above water, at night, or below the twilight zone (> 68 m)

var _mesh_instance: MeshInstance3D
var _material: ShaderMaterial


func _ready() -> void:
	_build_shafts_mesh()
	visible = false


func _build_shafts_mesh() -> void:
	var shader := load("res://shaders/underwater_godrays.gdshader") as Shader
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("caustics_tex", load("res://assets/textures/seafloor/caustics.png"))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var rng := RandomNumberGenerator.new()
	rng.seed = 9041

	# 22 crossed volumetric sun-shaft columns distributed in concentric rings around the sub
	var shaft_count: int = 22
	for i in range(shaft_count):
		var ring_t: float = float(i) / float(shaft_count)
		var angle: float = ring_t * TAU + rng.randf_range(-0.18, 0.18)
		var radius: float = lerpf(10.0, 44.0, fmod(float(i) * 0.618034, 1.0))
		var cx: float = cos(angle) * radius
		var cz: float = sin(angle) * radius

		var top_w: float = rng.randf_range(2.5, 5.0)
		var bot_w: float = top_w * rng.randf_range(1.65, 2.25)
		var top_y: float = 2.0
		var bot_y: float = -rng.randf_range(46.0, 66.0)
		var seed_col := Color(rng.randf(), 0.0, 0.0, 1.0)
		var base_rot: float = rng.randf_range(0.0, PI)

		# Two crossed quads per column so the shaft looks volumetric from every viewing direction
		for p in range(2):
			var a: float = base_rot + float(p) * (PI * 0.5)
			var right := Vector3(cos(a), 0.0, sin(a))
			var norm := Vector3(-sin(a), 0.0, cos(a))

			var tl := Vector3(cx, top_y, cz) - right * top_w
			var tr := Vector3(cx, top_y, cz) + right * top_w
			var bl := Vector3(cx, bot_y, cz) - right * bot_w
			var br := Vector3(cx, bot_y, cz) + right * bot_w

			st.set_normal(norm); st.set_color(seed_col); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(tl)
			st.set_normal(norm); st.set_color(seed_col); st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(tr)
			st.set_normal(norm); st.set_color(seed_col); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(br)

			st.set_normal(norm); st.set_color(seed_col); st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(tl)
			st.set_normal(norm); st.set_color(seed_col); st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(br)
			st.set_normal(norm); st.set_color(seed_col); st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(bl)

	_mesh_instance = MeshInstance3D.new()
	_mesh_instance.name = "SunShaftsMesh"
	_mesh_instance.mesh = st.commit()
	_mesh_instance.material_override = _material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_instance.custom_aabb = AABB(Vector3(-75.0, -75.0, -75.0), Vector3(150.0, 90.0, 150.0))
	add_child(_mesh_instance)


func update_lighting(
	eye_pos: Vector3,
	water_surface_y: float,
	sun_dir: Vector3,
	sun_col: Color,
	sun_energy: float,
	submersion_t: float,
	fog_thickness: float,
	quality_scale: float
) -> void:
	var s_dir: Vector3 = sun_dir.normalized()
	var sun_above: float = smoothstep(-0.02, 0.20, s_dir.y)
	var depth_m: float = maxf(0.0, water_surface_y - eye_pos.y)
	var depth_vis: float = 1.0 - smoothstep(38.0, 70.0, depth_m)

	var final_intensity: float = (
		submersion_t
		* sun_above
		* depth_vis
		* clampf(sun_energy * 0.48, 0.0, 0.94)
		* lerpf(1.0, 0.30, clampf(fog_thickness, 0.0, 1.0))
		* quality_scale
	)

	if final_intensity <= 0.008:
		visible = false
		return

	visible = true
	# Keep shafts centered horizontally around the submarine at the live water surface height
	global_position = Vector3(eye_pos.x, water_surface_y, eye_pos.z)

	# Align local +Y axis cleanly along the Snell-refracted underwater sun ray
	var refr_xz := Vector2(s_dir.x, s_dir.z) * 0.75
	var refr_up := Vector3(refr_xz.x, sqrt(maxf(0.0, 1.0 - refr_xz.length_squared())), refr_xz.y)
	var right_axis: Vector3 = Vector3.FORWARD.cross(refr_up)
	if right_axis.length_squared() < 0.001:
		right_axis = Vector3.RIGHT.cross(refr_up)
	right_axis = right_axis.normalized()
	var fwd_axis: Vector3 = refr_up.cross(right_axis).normalized()
	global_transform.basis = Basis(right_axis, refr_up, fwd_axis)

	# Warm golden-turquoise near surface/sunset -> cool vivid cyan deeper down
	var shallow_warm: float = 1.0 - smoothstep(12.0, 48.0, depth_m)
	var marine_cyan := Color(0.48, 0.85, 0.83)
	var warm_shaft := Color(
		lerpf(marine_cyan.r, sun_col.r, 0.75 * shallow_warm),
		lerpf(marine_cyan.g, sun_col.g, 0.62 * shallow_warm),
		lerpf(marine_cyan.b, sun_col.b, 0.48 * shallow_warm)
	)

	_material.set_shader_parameter("shaft_color", Vector3(warm_shaft.r, warm_shaft.g, warm_shaft.b))
	_material.set_shader_parameter("intensity", final_intensity * 0.36)
	_material.set_shader_parameter("water_surface_y", water_surface_y)

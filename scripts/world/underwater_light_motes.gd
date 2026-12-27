class_name UnderwaterLightMotes
extends Node3D

## A single inexpensive mesh of tiny soft suspended flecks. Positions wrap in
## world space outside the visible radius, rather than riding along with the sub.
const COUNT := 192
const HALF_FIELD := 24.0
var _mesh_instance: MultiMeshInstance3D
var _material: ShaderMaterial


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/underwater_light_motes.gdshader")
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = quad
	mm.instance_count = COUNT
	var rng := RandomNumberGenerator.new()
	rng.seed = 6118
	for i in COUNT:
		var p := Vector3(rng.randf_range(-HALF_FIELD, HALF_FIELD), rng.randf_range(-HALF_FIELD, HALF_FIELD), rng.randf_range(-HALF_FIELD, HALF_FIELD))
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, p))
		mm.set_instance_custom_data(i, Color(rng.randf(), rng.randf(), rng.randf(), rng.randf()))
	_mesh_instance = MultiMeshInstance3D.new()
	_mesh_instance.name = "SunlitSuspendedMotes"
	_mesh_instance.multimesh = mm
	_mesh_instance.material_override = _material
	_mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh_instance.custom_aabb = AABB(Vector3.ONE * -HALF_FIELD, Vector3.ONE * HALF_FIELD * 2.0).grow(1.0)
	add_child(_mesh_instance)
	visible = false


func update_lighting(eye: Vector3, surface_y: float, strength: float, quality: float) -> void:
	if _material == null:
		return
	visible = strength > 0.012
	if not visible:
		return
	global_position = eye
	_mesh_instance.multimesh.visible_instance_count = clampi(roundi(COUNT * minf(quality, 1.0)), 0, COUNT)
	_material.set_shader_parameter("field_center", eye)
	_material.set_shader_parameter("water_surface_y", surface_y)
	_material.set_shader_parameter("strength", clampf(strength, 0.0, 1.0))

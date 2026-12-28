extends RefCounted
## Shared Blender meshes. Only moving, emissive or highlighted parts need unique state.
const LIBRARY = preload("res://assets/models/cockpit_v2/hardware.glb")
var meshes := {}
var buttons := {}

func _init() -> void:
	var library := LIBRARY.instantiate()
	for item in library.find_children("*", "MeshInstance3D", true, false):
		meshes[String(item.name)] = item.mesh
	library.free()

func part(parent: Node3D, key: String, pos := Vector3.ZERO, size := 1.0, material: Material = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = key
	node.mesh = meshes[key]
	node.position = pos
	node.scale = Vector3.ONE * size
	node.material_override = material
	parent.add_child(node)
	return node

func pivot(parent: Node3D, z: float) -> Node3D:
	var joint := Node3D.new()
	joint.name = "Pivot"
	joint.position.z = z
	parent.add_child(joint)
	return joint

func finish(color: Color, metal := 0.2) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.42
	mat.metallic = metal
	return mat

func lamp(parent: Node3D, pos: Vector3, radius: float) -> StandardMaterial3D:
	part(parent, "TellTale", pos, radius)
	var lens := finish(Color("372c21"), 0.05)
	lens.roughness = 0.21
	part(parent, "Lens", pos, radius, lens)
	return lens

func toggle(area: CockpitInteractable) -> void:
	part(area, "ToggleSocket")
	var joint := pivot(area, 0.008)
	var bat := part(joint, "ToggleBat", Vector3.ZERO, 1.0, finish(Color("c6bfb0"), 0.74))
	area.setup_visuals(joint, [bat], 0, 28.0, -28.0)
	area.set_led(lamp(area, Vector3(0, 0.024, 0.001), 0.0048), Color("ffc16b"), Color("382518"))

func rocker(area: CockpitInteractable) -> void:
	part(area, "SwitchGuard")
	var joint := pivot(area, 0.008)
	var key := part(joint, "Rocker", Vector3.ZERO, 1.0, finish(Color("a4442c")))
	part(joint, "RockerMark", Vector3.ZERO, 1.0, finish(Color("fff1d1")))
	area.setup_visuals(joint, [key], 0, 17.0, -17.0)

func button(area: CockpitInteractable, color: Color) -> void:
	buttons[area.control_id] = area
	part(area, "ButtonWell")
	var cap := part(area, "PushCap", Vector3(0,0,0.011), 1.0, finish(color.darkened(0.18)))
	area.setup_visuals(cap, [cap])
	if area.control_id == "all_stop":
		area.guard = part(area, "StopBail", Vector3(0,0.019,0.022), 1.0, finish(Color("dc6429")))

func dial(area: CockpitInteractable) -> void:
	part(area, "KnobSeat")
	var stepped := area.control_id in ["sonar_mode", "sonar_range"]
	part(area, "Detents" if stepped else "Scale", Vector3.ZERO, 1.0, finish(Color("d7c79f")))
	var joint := pivot(area, 0)
	var knob := part(joint, "KnurledDial", Vector3.ZERO, 1.0, finish(Color("343330")))
	part(joint, "IndexLine", Vector3.ZERO, 1.0, finish(Color("fff0ca")))
	area.setup_visuals(joint, [knob], 2, 130.0, -130.0)

func lever(area: CockpitInteractable) -> void:
	part(area, "Quadrant")
	var joint := pivot(area, 0.009)
	var arm := part(joint, "Shaft", Vector3.ZERO, 1.0, finish(Color("b1ad9f"), 0.7))
	var grip := part(joint, "LeverHandle", Vector3.ZERO, 1.0, finish(Color("292926")))
	part(joint, "EndCaps")
	area.setup_visuals(joint, [arm, grip], 0, 38.0, -38.0)
	# Keep the same input area, extending it to cover the raised handle.
	var collision := area.get_child(0) as CollisionShape3D
	collision.position.z = 0.066
	(collision.shape as BoxShape3D).size = Vector3(0.11, 0.19, 0.15)

func flash(id: String) -> void:
	if buttons.has(id):
		buttons[id].press_visual()

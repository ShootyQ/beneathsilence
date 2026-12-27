extends RefCounted
## Local projections keep wear fixed to moving hardware and the ship.
const TILES = {
	"paint": [
		preload("res://assets/textures/cockpit_v2/paint_color.png"),
		preload("res://assets/textures/cockpit_v2/paint_orm.png"),
		preload("res://assets/textures/cockpit_v2/paint_normal.png")],
	"alloy": [
		preload("res://assets/textures/cockpit_v2/alloy_color.png"),
		preload("res://assets/textures/cockpit_v2/alloy_orm.png"),
		preload("res://assets/textures/cockpit_v2/alloy_normal.png")],
	"rubber": [
		preload("res://assets/textures/cockpit_v2/rubber_color.png"),
		preload("res://assets/textures/cockpit_v2/rubber_orm.png"),
		preload("res://assets/textures/cockpit_v2/rubber_normal.png")]
}
# Tile, tint, repeats per metre, normal strength.
const STOCK = {
	"Pressure steel": ["paint", "495654", 2.15, .82],
	"Enamel": ["paint", "788178", 2.62, .74],
	"Neoprene": ["rubber", "303332", 5.2, .58],
	"Machined rim": ["alloy", "bdb6a5", 4.7, .65],
	"Bronze fittings": ["alloy", "c59a65", 4.1, .75],
	"Signal cable": ["paint", "963f23", 3.1, .72]
}
var shared := {}

func texture(mat: StandardMaterial3D, tile: String, density: float, strength: float) -> void:
	var maps: Array = TILES[tile]
	mat.uv1_triplanar = true
	mat.uv1_triplanar_sharpness = 5.0
	mat.uv1_scale = Vector3.ONE * density
	mat.albedo_texture = maps[0]
	mat.roughness_texture = maps[1]
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	mat.metallic_texture = maps[1]
	mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	mat.metallic = 1
	mat.roughness = 1
	mat.normal_enabled = true
	mat.normal_texture = maps[2]
	mat.normal_scale = strength

func apply(root: Node3D) -> void:
	for node in root.find_children("*","MeshInstance3D",true,false):
		var part := node as MeshInstance3D
		if not part.mesh is ArrayMesh:
			continue
		# Hoverable parts keep independent emission. Leave instruments, lenses,
		# screen shaders and printed markings alone.
		if part.material_override:
			match String(part.name):
				"ToggleBat", "Shaft":
					texture(part.material_override, "alloy", 6, .52)
				"KnurledDial", "LeverHandle":
					texture(part.material_override, "rubber", 8, .63)
				"Rocker", "PushCap", "StopBail":
					texture(part.material_override, "paint", 5, .36)
			continue
		for i in part.mesh.get_surface_count():
			var source := part.mesh.surface_get_material(i)
			if not source or not STOCK.has(source.resource_name):
				continue
			var key := source.resource_name
			var chip := part.name == &"EdgeWear"
			if chip:
				part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var id := key + (" chip" if chip else "")
			if not shared.has(id):
				var spec: Array = STOCK[key]
				var mat := StandardMaterial3D.new()
				mat.resource_name = id
				mat.albedo_color = Color(spec[1])
				texture(mat, spec[0], spec[2], spec[3])
				if chip:
					mat.cull_mode = BaseMaterial3D.CULL_DISABLED
					mat.albedo_color = Color("ba6235" if key == "Signal cable" else "d7ceba")
				shared[id] = mat
			part.set_surface_override_material(i, shared[id])

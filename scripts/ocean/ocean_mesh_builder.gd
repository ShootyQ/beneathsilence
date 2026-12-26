class_name OceanMeshBuilder
extends RefCounted

## Builds a seamless, T-junction-free 6-level concentric GeoClipmap mesh for ocean rendering.
## Inner ring has 1.0 m vertex resolution right around the ship; outer rings double spacing
## up to 32.0 m covering 5.12 km x 5.12 km. All ring bounds are multiples of SNAP_UNIT (32 m)
## so snapping the ocean mesh to follow the ship produces zero vertex crawl and zero cracks.

const SNAP_UNIT: float = 32.0

# Each ring: [half_extent_m, inner_hole_half_extent_m, step_m]
const RING_SPECS: Array = [
	[  64.0,    0.0,  1.0],
	[ 160.0,   64.0,  2.0],
	[ 320.0,  160.0,  4.0],
	[ 640.0,  320.0,  8.0],
	[1280.0,  640.0, 16.0],
	[2560.0, 1280.0, 32.0],
]


static func build_clipmap_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var vert_lookup: Dictionary = {}

	for spec in RING_SPECS:
		var half_ext: float = spec[0]
		var hole_ext: float = spec[1]
		var step: float = spec[2]
		_add_ring(verts, normals, indices, vert_lookup, half_ext, hole_ext, step)

	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _get_vert_index(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	vert_lookup: Dictionary,
	x: float,
	z: float
) -> int:
	# Quantize to 0.25 m integer key so shared ring boundary vertices deduplicate cleanly
	var key := Vector2i(roundi(x * 4.0), roundi(z * 4.0))
	if vert_lookup.has(key):
		return vert_lookup[key]
	var idx: int = verts.size()
	verts.append(Vector3(x, 0.0, z))
	normals.append(Vector3.UP)
	vert_lookup[key] = idx
	return idx


static func _emit_tri(indices: PackedInt32Array, a: int, b: int, c: int) -> void:
	indices.append(a)
	indices.append(b)
	indices.append(c)


static func _add_ring(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	indices: PackedInt32Array,
	vert_lookup: Dictionary,
	half_ext: float,
	hole_ext: float,
	step: float
) -> void:
	var count: int = int(round((half_ext * 2.0) / step))
	var has_hole: bool = hole_ext > 0.0
	var eps: float = 0.01

	for iz in range(count):
		var z0: float = -half_ext + float(iz) * step
		var z1: float = z0 + step
		var zc: float = (z0 + z1) * 0.5

		for ix in range(count):
			var x0: float = -half_ext + float(ix) * step
			var x1: float = x0 + step
			var xc: float = (x0 + x1) * 0.5

			# Skip interior hole occupied by finer inner ring
			if has_hole and absf(xc) < hole_ext - eps and absf(zc) < hole_ext - eps:
				continue

			var v00: int = _get_vert_index(verts, normals, vert_lookup, x0, z0)
			var v10: int = _get_vert_index(verts, normals, vert_lookup, x1, z0)
			var v01: int = _get_vert_index(verts, normals, vert_lookup, x0, z1)
			var v11: int = _get_vert_index(verts, normals, vert_lookup, x1, z1)

			if has_hole:
				var in_x_band: bool = (x0 >= -hole_ext - eps) and (x1 <= hole_ext + eps)
				var in_z_band: bool = (z0 >= -hole_ext - eps) and (z1 <= hole_ext + eps)

				# North edge of hole (z1 == -hole_ext): split bottom edge (v01 -> v11)
				if in_x_band and absf(z1 + hole_ext) < eps:
					var m: int = _get_vert_index(verts, normals, vert_lookup, xc, z1)
					_emit_tri(indices, v00, v10, m)
					_emit_tri(indices, v00, m, v01)
					_emit_tri(indices, v10, v11, m)
					continue

				# South edge of hole (z0 == +hole_ext): split top edge (v00 -> v10)
				if in_x_band and absf(z0 - hole_ext) < eps:
					var m: int = _get_vert_index(verts, normals, vert_lookup, xc, z0)
					_emit_tri(indices, v00, m, v01)
					_emit_tri(indices, m, v10, v11)
					_emit_tri(indices, m, v11, v01)
					continue

				# West edge of hole (x1 == -hole_ext): split right edge (v10 -> v11)
				if in_z_band and absf(x1 + hole_ext) < eps:
					var m: int = _get_vert_index(verts, normals, vert_lookup, x1, zc)
					_emit_tri(indices, v00, v10, m)
					_emit_tri(indices, v00, m, v01)
					_emit_tri(indices, v01, m, v11)
					continue

				# East edge of hole (x0 == +hole_ext): split left edge (v00 -> v01)
				if in_z_band and absf(x0 - hole_ext) < eps:
					var m: int = _get_vert_index(verts, normals, vert_lookup, x0, zc)
					_emit_tri(indices, v00, v10, m)
					_emit_tri(indices, m, v10, v11)
					_emit_tri(indices, m, v11, v01)
					continue

			# Standard quad (clockwise winding when viewed from +Y)
			_emit_tri(indices, v00, v10, v11)
			_emit_tri(indices, v00, v11, v01)

class_name OceanWaves
extends RefCounted

## Exact CPU mirror of the 8-wave Gerstner spectrum in shaders/ocean_water.gdshader.
## Keep WAVE_GEOM and WAVE_DYN strictly synchronized with the shader so ship buoyancy
## matches the rendered ocean surface at every point.

const GRAVITY: float = 9.81

# Vector4(dir_x, dir_z, wavelength_m, base_amplitude_m)
const WAVE_GEOM: Array[Vector4] = [
	Vector4( 0.8660,  0.5000, 118.0, 0.72),
	Vector4( 0.7314, -0.6820,  76.0, 0.48),
	Vector4( 0.9659,  0.2588,  46.0, 0.30),
	Vector4( 0.5000,  0.8660,  31.0, 0.21),
	Vector4(-0.3420,  0.9397,  21.5, 0.14),
	Vector4( 0.8829, -0.4695,  14.2, 0.095),
	Vector4( 0.2588, -0.9659,   9.4, 0.062),
	Vector4(-0.7660, -0.6428,   6.1, 0.038),
]

# Vector3(base_choppiness, speed_mult, phase_offset)
const WAVE_DYN: Array[Vector3] = [
	Vector3(0.62, 0.92, 0.00),
	Vector3(0.66, 0.98, 1.37),
	Vector3(0.76, 1.04, 2.91),
	Vector3(0.84, 1.08, 4.18),
	Vector3(0.90, 1.12, 0.84),
	Vector3(0.98, 1.16, 5.23),
	Vector3(1.05, 1.20, 2.15),
	Vector3(1.10, 1.25, 3.74),
]


static func _evaluate_raw(
	base_xz: Vector2,
	ocean_time: float,
	height_scale: float,
	choppiness: float
) -> Dictionary:
	var disp := Vector3.ZERO
	var tangent := Vector3(1.0, 0.0, 0.0)
	var binormal := Vector3(0.0, 0.0, 1.0)

	for i in range(8):
		var g: Vector4 = WAVE_GEOM[i]
		var d: Vector3 = WAVE_DYN[i]
		var amp: float = g.w * height_scale
		if amp < 0.0005:
			continue

		var dir_x: float = g.x
		var dir_z: float = g.y
		var k: float = TAU / g.z
		var omega: float = sqrt(GRAVITY * k) * d.y
		var theta: float = k * (dir_x * base_xz.x + dir_z * base_xz.y) - omega * ocean_time + d.z

		var s: float = sin(theta)
		var c: float = cos(theta)

		var horiz: float = minf(amp * d.x * choppiness, 0.165 / k)
		var kh: float = k * horiz
		var ka: float = k * amp

		disp.x += dir_x * horiz * c
		disp.y += amp * s
		disp.z += dir_z * horiz * c

		tangent.x -= dir_x * dir_x * kh * s
		tangent.y += dir_x * ka * c
		tangent.z -= dir_x * dir_z * kh * s

		binormal.x -= dir_x * dir_z * kh * s
		binormal.y += dir_z * ka * c
		binormal.z -= dir_z * dir_z * kh * s

	var normal: Vector3 = binormal.cross(tangent).normalized()
	return {
		"displacement": disp,
		"normal": normal,
	}


## Samples exact displaced wave elevation and surface normal at a world XZ point.
## Uses 2-iteration Gerstner horizontal-shift inversion so crests align with GPU vertices.
static func sample_height_and_normal(
	world_xz: Vector2,
	ocean_time: float,
	height_scale: float,
	choppiness: float
) -> Dictionary:
	var guess_xz: Vector2 = world_xz
	for _iter in range(2):
		var step_res: Dictionary = _evaluate_raw(guess_xz, ocean_time, height_scale, choppiness)
		var d: Vector3 = step_res["displacement"]
		guess_xz = world_xz - Vector2(d.x, d.z)

	var final_res: Dictionary = _evaluate_raw(guess_xz, ocean_time, height_scale, choppiness)
	var disp: Vector3 = final_res["displacement"]
	return {
		"height": disp.y,
		"normal": final_res["normal"],
	}

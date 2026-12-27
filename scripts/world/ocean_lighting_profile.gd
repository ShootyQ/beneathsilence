class_name OceanLightingProfile
extends RefCounted

## Art-directed optical bands, evaluated continuously by dive depth, daylight and
## weather. Colors are sRGB Environment/Light colors; shader optical values
## remain linear. No separate world or hard biome switches.
const DEPTHS: Array[float] = [0.0, 15.0, 40.0, 80.0, 150.0, 300.0]
const DAY_WATER: Array[Color] = [
	Color(0.16, 0.60, 0.66), Color(0.10, 0.50, 0.57),
	Color(0.045, 0.28, 0.37), Color(0.012, 0.095, 0.18),
	Color(0.003, 0.018, 0.045), Color(0.001, 0.003, 0.008)
]
const DAY_AMBIENT: Array[Color] = [
	Color(0.84, 0.97, 0.94), Color(0.73, 0.91, 0.89),
	Color(0.49, 0.74, 0.78), Color(0.17, 0.38, 0.58),
	Color(0.055, 0.12, 0.24), Color(0.01, 0.025, 0.06)
]
const AMBIENT_ENERGY: Array[float] = [0.86, 0.81, 0.52, 0.18, 0.035, 0.0]
const DIRECT_ENERGY: Array[float] = [1.0, 0.88, 0.53, 0.18, 0.025, 0.0]
const CLEAR_FOG: Array[float] = [0.0038, 0.0052, 0.0085, 0.014, 0.025, 0.036]


static func daylight(sun_dir: Vector3, sun_energy: float) -> float:
	return smoothstep(-0.04, 0.20, sun_dir.normalized().y) * clampf(sun_energy / 1.85, 0.0, 1.0)


static func clarity(weather_fog: float) -> float:
	return 1.0 - smoothstep(0.12, 0.92, clampf(weather_fog, 0.0, 1.0))


static func sample(depth: float, sun_dir: Vector3, sun_color: Color, surface_energy: float, weather_fog: float) -> Dictionary:
	var d := maxf(0.0, depth)
	var day := daylight(sun_dir, surface_energy)
	var clear := clarity(weather_fog)
	var idx := 0
	while idx < DEPTHS.size() - 2 and d > DEPTHS[idx + 1]:
		idx += 1
	var t := smoothstep(DEPTHS[idx], DEPTHS[idx + 1], d)
	var water_day := DAY_WATER[idx].lerp(DAY_WATER[idx + 1], t)
	var ambient_day := DAY_AMBIENT[idx].lerp(DAY_AMBIENT[idx + 1], t)
	var night_fade := 1.0 - smoothstep(20.0, 150.0, d)
	var water_night := Color(0.001, 0.003, 0.008).lerp(Color(0.013, 0.045, 0.069), night_fade)
	var water := water_night.lerp(water_day, day)
	# Storms bring a muted, particulate-rich turquoise instead of the clear day palette.
	water = water.lerp(water * Color(0.74, 0.81, 0.86), (1.0 - clear) * day)
	var ambient := Color(0.16, 0.26, 0.40).lerp(ambient_day, day)
	var amb_energy := lerpf(AMBIENT_ENERGY[idx], AMBIENT_ENERGY[idx + 1], t)
	amb_energy *= lerpf(0.065, 1.0, day) * lerpf(0.62, 1.0, clear)
	var direct_energy := lerpf(DIRECT_ENERGY[idx], DIRECT_ENERGY[idx + 1], t)
	direct_energy *= surface_energy * lerpf(0.06, 0.82, day)
	var depth_cool := smoothstep(18.0, 100.0, d)
	var direct_color := sun_color.lerp(Color(0.47, 0.78, 0.95), 0.12 + depth_cool * 0.73)
	var density := lerpf(CLEAR_FOG[idx], CLEAR_FOG[idx + 1], t)
	density *= lerpf(1.48, 1.0, clear) * lerpf(1.13, 1.0, day)
	return {
		"daylight": day,
		"clarity": clear,
		"background": water,
		"fog_color": water.lerp(Color(0.34, 0.69, 0.70), day * clear * (1.0 - smoothstep(5.0, 54.0, d)) * 0.12),
		"fog_density": density,
		"ambient_color": ambient,
		"ambient_energy": amb_energy,
		"sun_color": direct_color,
		"sun_energy": direct_energy,
		"sun_scatter": day * (1.0 - smoothstep(12.0, 85.0, d)) * lerpf(0.16, 0.58, clear),
		"mote_strength": day * (1.0 - smoothstep(36.0, 88.0, d)) * lerpf(0.50, 0.74, clear)
	}

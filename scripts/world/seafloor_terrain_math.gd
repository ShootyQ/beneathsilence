class_name SeafloorTerrainMath
extends RefCounted

## Deterministic seeded multi-biome ocean seafloor generator.
## Seamlessly blends the starter expedition zone near (0, 0) into an endless procedural
## ocean floor with four distinct bathymetric biomes:
##   1. Continental Shelf (-22 m to -46 m) — shallow caustic sandbars, kelp & scattered boulders
##   2. Volcanic Basalt Ridges (-30 m to -84 m) — domain-warped jagged cliffs & spires
##   3. Abyssal Plain (-115 m to -185 m) — vast eerie silt dunes & sparse erratics
##   4. Plunging Trenches (-240 m to -380 m+) — narrow crush-depth fault chasms

var world_seed: int = 7701

var _noise_biome_depth := FastNoiseLite.new()
var _noise_biome_ridge := FastNoiseLite.new()
var _noise_smooth := FastNoiseLite.new()
var _noise_warp := FastNoiseLite.new()
var _noise_ridge := FastNoiseLite.new()
var _noise_trench := FastNoiseLite.new()
var _noise_detail := FastNoiseLite.new()


func _init(seed_val: int = 7701) -> void:
	world_seed = seed_val
	_init_noises()


func _init_noises() -> void:
	# Macro biome fields (~1.0 - 1.4 km scale)
	_noise_biome_depth.seed = world_seed + 101
	_noise_biome_depth.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_biome_depth.frequency = 0.00085
	_noise_biome_depth.fractal_octaves = 2

	_noise_biome_ridge.seed = world_seed + 211
	_noise_biome_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_biome_ridge.frequency = 0.00115
	_noise_biome_ridge.fractal_octaves = 2

	# Rolling seabed undulations
	_noise_smooth.seed = world_seed
	_noise_smooth.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_smooth.frequency = 0.0065
	_noise_smooth.fractal_octaves = 4

	# Domain warp bends volcanic ridges organically
	_noise_warp.seed = world_seed + 1
	_noise_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_warp.frequency = 0.0115
	_noise_warp.fractal_octaves = 3

	# Ridged basalt spines & jagged outcrops
	_noise_ridge.seed = world_seed + 2
	_noise_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_ridge.frequency = 0.0135
	_noise_ridge.fractal_octaves = 4

	# Long fault-line abyssal trenches across the open ocean
	_noise_trench.seed = world_seed + 307
	_noise_trench.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_trench.frequency = 0.00145
	_noise_trench.fractal_octaves = 2

	# Medium-scale bumps & hummocks
	_noise_detail.seed = world_seed + 409
	_noise_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_detail.frequency = 0.032
	_noise_detail.fractal_octaves = 2


## Fast height-only sample (used for analytical normals, scatter placement, and floor clearance).
func sample_height(x: float, z: float) -> float:
	# Domain-warped coordinates for organic ridges
	var wx: float = x + _noise_warp.get_noise_2d(x, z) * 28.0
	var wz: float = z + _noise_warp.get_noise_2d(x + 140.0, z - 90.0) * 28.0

	var smooth_n: float = _noise_smooth.get_noise_2d(x, z)
	var detail_n: float = _noise_detail.get_noise_2d(x, z)
	var r_raw: float = 1.0 - absf(_noise_ridge.get_noise_2d(wx, wz))
	var jagged: float = pow(clampf(r_raw, 0.0, 1.0), 2.8)

	# --- Procedural open-world multi-biome height ---
	var b_depth: float = _noise_biome_depth.get_noise_2d(x, z) # -1..1 (negative = shallow shelf, positive = abyssal plain)
	var b_ridge: float = _noise_biome_ridge.get_noise_2d(x, z) # -1..1 (positive = volcanic basalt ridges)

	var abyss_w: float = smoothstep(-0.08, 0.48, b_depth)
	var ridge_w: float = smoothstep(0.02, 0.56, b_ridge) * (1.0 - abyss_w * 0.55)

	# Base depth transitions from ~-30 m sunlit shelf -> ~-148 m abyssal plain
	var base_y: float = lerpf(-31.0, -148.0, abyss_w)
	var hills: float = smooth_n * lerpf(11.0, 22.0, abyss_w) + detail_n * 2.2
	var ridge_boost: float = jagged * lerpf(7.0, 42.0, ridge_w) - ridge_w * 16.0

	var proc_y: float = base_y + hills + ridge_boost

	# Fault-line ocean trenches (carved where abs(trench_noise) approaches 0 in deeper regions)
	var tr_n: float = absf(_noise_trench.get_noise_2d(wx * 0.65, wz * 0.65))
	var tr_band: float = 1.0 - smoothstep(0.015, 0.14, tr_n)
	var tr_mask: float = tr_band * smoothstep(-0.15, 0.35, b_depth)
	proc_y -= tr_mask * 235.0

	# Never poke above -10.5 m so R/V Savvy never grounds in open water
	proc_y = minf(proc_y, -10.5)

	# --- Blend starter expedition zone cleanly around origin (0, 0) ---
	var dist_origin: float = Vector2(x, z + 35.0).length()
	if dist_origin >= 295.0:
		return proc_y

	var starter_y: float = _sample_starter_basin_y(x, z, smooth_n, jagged, detail_n)
	var blend_t: float = smoothstep(185.0, 295.0, dist_origin)
	return lerpf(starter_y, proc_y, blend_t)


func _sample_starter_basin_y(x: float, z: float, smooth_n: float, jagged: float, detail_n: float) -> float:
	var dist_center: float = Vector2(x, z + 50.0).length()
	var jagged_mask: float = smoothstep(32.0, 128.0, dist_center)
	var y: float = -52.0 + smooth_n * 13.0 + jagged * 27.0 * jagged_mask + detail_n * 1.6

	# Scenic sunlit sandy continental shelf just south & east of R/V Savvy launch point (~26 m deep for caustics & kelp!)
	var shelf_d: float = Vector2(x - 18.0, z - 28.0).length()
	var shelf_t: float = 1.0 - smoothstep(22.0, 74.0, shelf_d)
	y = lerpf(y, -26.0 + smooth_n * 4.5 + detail_n * 1.1, shelf_t)

	# Dramatic plunging abyssal trench north of the wreck (z < -115, drops past 330 m!)
	var trench_t: float = smoothstep(-115.0, -215.0, z) * (1.0 - smoothstep(40.0, 160.0, absf(x - 20.0)))
	y -= trench_t * 285.0

	# Clean silt pocket directly beneath the sunken wreck at (2, -56)
	var wreck_d: float = Vector2(x - 2.0, z + 56.0).length()
	var wreck_flat: float = 1.0 - smoothstep(14.0, 36.0, wreck_d)
	y = lerpf(y, -50.0, wreck_flat)

	return minf(y, -12.0)


## Exact seamless surface normal via analytical central differences (eliminates chunk-edge lighting seams).
func sample_normal(x: float, z: float, eps: float = 1.6) -> Vector3:
	var hx: float = sample_height(x + eps, z) - sample_height(x - eps, z)
	var hz: float = sample_height(x, z + eps) - sample_height(x, z - eps)
	return Vector3(-hx, 2.0 * eps, -hz).normalized()


## Returns packed vertex color (r=sand, g=basalt_ridge, b=abyssal_dark, a=cavity_ao) for seafloor_terrain.gdshader.
func sample_vertex_biome_color(x: float, z: float, y: float, normal: Vector3) -> Color:
	var b_depth: float = _noise_biome_depth.get_noise_2d(x, z)
	var b_ridge: float = _noise_biome_ridge.get_noise_2d(x, z)
	var ridge_w: float = smoothstep(0.05, 0.55, b_ridge)
	var slope: float = 1.0 - clampf(normal.y, 0.0, 1.0)

	var sand_w: float = clampf((1.0 - smoothstep(0.18, 0.50, slope)) * (1.0 - ridge_w * 0.65), 0.0, 1.0)
	var basalt_w: float = clampf(ridge_w * 0.78 + smoothstep(0.24, 0.60, slope) * 0.65, 0.0, 1.0)
	var abyss_w: float = clampf(maxf(smoothstep(0.0, 0.55, b_depth), smoothstep(-60.0, -210.0, y)), 0.0, 1.0)

	# Approximate local cavity AO by comparing vertex height against neighborhood average
	var h_avg: float = (
		sample_height(x + 4.5, z) + sample_height(x - 4.5, z)
		+ sample_height(x, z + 4.5) + sample_height(x, z - 4.5)
	) * 0.25
	var cavity_ao: float = clampf(0.84 + (y - h_avg) * 0.045, 0.50, 1.0)
	return Color(sand_w, basalt_w, abyss_w, cavity_ao)


func get_biome_name_at(x: float, z: float) -> String:
	var y: float = sample_height(x, z)
	if y < -195.0:
		return "ABYSSAL TRENCH"
	if y < -100.0:
		return "ABYSSAL PLAIN"
	var b_ridge: float = _noise_biome_ridge.get_noise_2d(x, z)
	if b_ridge > 0.22:
		return "BASALT RIDGE"
	if y > -44.0:
		return "SUNLIT SHELF"
	return "CONTINENTAL SLOPE"

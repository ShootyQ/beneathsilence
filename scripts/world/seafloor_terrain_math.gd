class_name SeafloorTerrainMath
extends RefCounted

## Deterministic seeded multi-biome ocean seafloor generator tuned for smooth,
## sweeping, current-sculpted curved underwater landscapes:
##   1. Sunlit Shelf (-20 m to -44 m) — gentle sweeping sandbanks, caustics & swaying kelp
##   2. Rolling Seamounts (-28 m to -74 m) — rounded volcanic domes & curved basalt hills
##   3. Abyssal Plain (-110 m to -175 m) — vast, flowing deep-sea silt swells
##   4. Abyssal Trench (-230 m to -360 m+) — grand U-shaped curved submarine canyons

# Reef habitat fields are evaluated in world space, never per chunk, so
# channels, ridges and garden/sponge/kelp transitions cross chunk borders.
enum ReefHabitat { BARE, SAND_CHANNEL, GARDEN, RIDGE, SPONGE, KELP }
const REEF_DEPTH_LIMIT := -44.0
const REEF_CHANNEL_EDGE := 0.105

var world_seed: int = 7701

var _noise_biome_depth := FastNoiseLite.new()
var _noise_biome_mound := FastNoiseLite.new()
var _noise_smooth := FastNoiseLite.new()
var _noise_warp := FastNoiseLite.new()
var _noise_mounds := FastNoiseLite.new()
var _noise_trench := FastNoiseLite.new()
var _noise_undulate := FastNoiseLite.new()
var _noise_reef_channel := FastNoiseLite.new()
var _noise_reef_habitat := FastNoiseLite.new()
var _noise_reef_relief := FastNoiseLite.new()


func _init(seed_val: int = 7701) -> void:
	world_seed = seed_val
	_init_noises()


func _init_noises() -> void:
	# Macro biome fields (~1.1 - 1.5 km scale)
	_noise_biome_depth.seed = world_seed + 101
	_noise_biome_depth.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_biome_depth.frequency = 0.00080
	_noise_biome_depth.fractal_octaves = 2

	_noise_biome_mound.seed = world_seed + 211
	_noise_biome_mound.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_biome_mound.frequency = 0.00105
	_noise_biome_mound.fractal_octaves = 2

	# Broad, graceful rolling seafloor swells
	_noise_smooth.seed = world_seed
	_noise_smooth.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_smooth.frequency = 0.0044
	_noise_smooth.fractal_octaves = 3
	_noise_smooth.fractal_gain = 0.42

	# Gentle domain warp curves hills and dunes sinuously like ocean currents
	_noise_warp.seed = world_seed + 1
	_noise_warp.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_warp.frequency = 0.0055
	_noise_warp.fractal_octaves = 2

	# Smooth rounded seamount domes and curved rocky banks (no sharp ridged creases)
	_noise_mounds.seed = world_seed + 2
	_noise_mounds.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_mounds.frequency = 0.0072
	_noise_mounds.fractal_octaves = 2
	_noise_mounds.fractal_gain = 0.38

	# Sweeping U-shaped submarine canyons
	_noise_trench.seed = world_seed + 307
	_noise_trench.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_trench.frequency = 0.00135
	_noise_trench.fractal_octaves = 2

	# Subtle medium sand-wave curvature (stays well below mesh Nyquist — zero spiky facets)
	_noise_undulate.seed = world_seed + 409
	_noise_undulate.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_undulate.frequency = 0.015
	_noise_undulate.fractal_octaves = 2
	_noise_undulate.fractal_gain = 0.35

	_noise_reef_channel.seed = world_seed + 4109
	_noise_reef_channel.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_reef_channel.frequency = 0.014
	_noise_reef_channel.fractal_octaves = 2
	_noise_reef_channel.fractal_gain = 0.28

	_noise_reef_habitat.seed = world_seed + 7419
	_noise_reef_habitat.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_reef_habitat.frequency = 0.018
	_noise_reef_habitat.fractal_octaves = 2
	_noise_reef_habitat.fractal_gain = 0.42

	_noise_reef_relief.seed = world_seed + 5511
	_noise_reef_relief.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise_reef_relief.frequency = 0.038
	_noise_reef_relief.fractal_octaves = 2
	_noise_reef_relief.fractal_gain = 0.24


## Fast height-only sample (used for analytical normals, scatter placement, and floor clearance).
func sample_height(x: float, z: float) -> float:
	var base := sample_base_height(x, z)
	# Real terrain relief, not floating props: the height sampler, collision
	# terrain, fish floor clearance and coral roots all share these reef banks.
	if base < REEF_DEPTH_LIMIT or base > -11.0:
		return base
	var reef := smoothstep(REEF_CHANNEL_EDGE, 0.33, reef_channel_value(x, z))
	var depth_fade := smoothstep(REEF_DEPTH_LIMIT, -29.0, base)
	var wreck_clear := smoothstep(22.0, 42.0, Vector2(x - 2.0, z + 56.0).length())
	var h := _noise_reef_habitat.get_noise_2d(x, z)
	var m := smoothstep(-0.36, 0.55, _noise_reef_relief.get_noise_2d(x, z))
	var ridge := smoothstep(0.13, 0.50, h)
	# Curving limestone crests 1–5 m high with smaller rounded heads.
	var rise := reef * depth_fade * wreck_clear * (0.45 + m * (1.65 + ridge * 3.1))
	return minf(base + rise, -11.0)


func reef_channel_value(x: float, z: float) -> float:
	return absf(_noise_reef_channel.get_noise_2d(x, z))


func reef_habitat_at(x: float, z: float, floor_y: float) -> int:
	if floor_y < REEF_DEPTH_LIMIT or floor_y > -11.0 or Vector2(x - 2.0, z + 56.0).length() < 22.0:
		return ReefHabitat.BARE
	if reef_channel_value(x, z) < REEF_CHANNEL_EDGE:
		return ReefHabitat.SAND_CHANNEL
	var h := _noise_reef_habitat.get_noise_2d(x, z)
	if h > 0.21:
		return ReefHabitat.RIDGE
	if h < -0.29:
		return ReefHabitat.KELP
	if h < -0.05:
		return ReefHabitat.SPONGE
	return ReefHabitat.GARDEN


## Original bathymetry, before localized reef limestone relief.
func sample_base_height(x: float, z: float) -> float:
	# Soft current-like domain warp creates flowing curved contours
	var wx: float = x + _noise_warp.get_noise_2d(x, z) * 34.0
	var wz: float = z + _noise_warp.get_noise_2d(x + 140.0, z - 90.0) * 34.0

	var smooth_n: float = _noise_smooth.get_noise_2d(wx, wz)
	var undul_n: float = _noise_undulate.get_noise_2d(x, z)

	# Smoothly rounded hill/seamount domes (cubic smoothstep produces rounded tops & gentle valleys)
	var mound_raw: float = clampf(_noise_mounds.get_noise_2d(wx, wz) * 0.5 + 0.5, 0.0, 1.0)
	var rounded_dome: float = smoothstep(0.22, 0.88, mound_raw)
	# Soft terraced curvature adds sculpted underwater shelf character without sharp edges
	var curved_bank: float = sin(smooth_n * PI * 0.5)

	# --- Procedural open-world multi-biome height ---
	var b_depth: float = _noise_biome_depth.get_noise_2d(x, z)
	var b_mound: float = _noise_biome_mound.get_noise_2d(x, z)

	var abyss_w: float = smoothstep(-0.08, 0.50, b_depth)
	var mound_w: float = smoothstep(0.0, 0.55, b_mound) * (1.0 - abyss_w * 0.50)

	# Base depth transitions gracefully from ~-28 m sunlit shelf -> ~-144 m abyssal plain
	var base_y: float = lerpf(-28.0, -144.0, abyss_w)
	var rolling_hills: float = curved_bank * lerpf(10.5, 20.0, abyss_w) + undul_n * 1.4
	var dome_lift: float = (rounded_dome - 0.35) * lerpf(10.0, 34.0, mound_w)

	var proc_y: float = base_y + rolling_hills + dome_lift

	# Broad, sweeping U-shaped submarine canyons (smooth bell profile instead of sharp V-groove)
	var tr_n: float = _noise_trench.get_noise_2d(wx * 0.60, wz * 0.60)
	var tr_bell: float = exp(-(tr_n * tr_n) / 0.0085)
	var tr_mask: float = tr_bell * smoothstep(-0.12, 0.38, b_depth)
	proc_y -= tr_mask * 215.0

	# Never poke above -11.0 m so R/V Savvy never grounds in open water
	proc_y = minf(proc_y, -11.0)

	# --- Blend starter expedition zone cleanly around origin (0, 0) ---
	var dist_origin: float = Vector2(x, z + 35.0).length()
	if dist_origin >= 310.0:
		return proc_y

	var starter_y: float = _sample_starter_basin_y(x, z, curved_bank, rounded_dome, undul_n)
	var blend_t: float = smoothstep(185.0, 310.0, dist_origin)
	return lerpf(starter_y, proc_y, blend_t)


func _sample_starter_basin_y(x: float, z: float, curved_bank: float, rounded_dome: float, undul_n: float) -> float:
	var dist_center: float = Vector2(x, z + 50.0).length()
	var outer_hills: float = smoothstep(34.0, 140.0, dist_center)
	var y: float = -50.0 + curved_bank * 11.5 + (rounded_dome - 0.35) * 24.0 * outer_hills + undul_n * 1.1

	# Scenic sunlit curved sandy shelf near R/V Savvy launch point (~25 m deep for caustics & kelp)
	var shelf_d: float = Vector2(x - 18.0, z - 28.0).length()
	var shelf_t: float = 1.0 - smoothstep(20.0, 82.0, shelf_d)
	y = lerpf(y, -25.0 + curved_bank * 4.2 + undul_n * 0.85, shelf_t)

	# Sweeping U-shaped abyssal canyon north of the wreck (z < -115, drops smoothly past 330 m)
	var trench_z: float = smoothstep(-105.0, -230.0, z)
	var trench_x: float = exp(-pow((x - 20.0) / 88.0, 2.0))
	y -= trench_z * trench_x * 285.0

	# Smooth curved silt basin beneath the sunken wreck at (2, -56)
	var wreck_d: float = Vector2(x - 2.0, z + 56.0).length()
	var wreck_flat: float = 1.0 - smoothstep(16.0, 44.0, wreck_d)
	y = lerpf(y, -50.0, wreck_flat)

	return minf(y, -12.0)


## Exact seamless surface normal via analytical central differences (eliminates chunk-edge lighting seams).
func sample_normal(x: float, z: float, eps: float = 2.0) -> Vector3:
	var hx: float = sample_height(x + eps, z) - sample_height(x - eps, z)
	var hz: float = sample_height(x, z + eps) - sample_height(x, z - eps)
	return Vector3(-hx, 2.0 * eps, -hz).normalized()


## Returns packed vertex color (r=sand, g=basalt_hill, b=abyssal_dark, a=cavity_ao) for seafloor_terrain.gdshader.
func sample_vertex_biome_color(x: float, z: float, y: float, normal: Vector3) -> Color:
	var b_depth: float = _noise_biome_depth.get_noise_2d(x, z)
	var b_mound: float = _noise_biome_mound.get_noise_2d(x, z)
	var mound_w: float = smoothstep(0.05, 0.55, b_mound)
	var slope: float = 1.0 - clampf(normal.y, 0.0, 1.0)

	var sand_w: float = clampf((1.0 - smoothstep(0.14, 0.44, slope)) * (1.0 - mound_w * 0.55), 0.0, 1.0)
	var basalt_w: float = clampf(mound_w * 0.65 + smoothstep(0.18, 0.50, slope) * 0.72, 0.0, 1.0)
	var abyss_w: float = clampf(maxf(smoothstep(0.0, 0.55, b_depth), smoothstep(-60.0, -210.0, y)), 0.0, 1.0)
	if y >= REEF_DEPTH_LIMIT:
		var habitat := reef_habitat_at(x, z, y)
		if habitat == ReefHabitat.SAND_CHANNEL:
			sand_w = 1.0
			basalt_w = minf(basalt_w, 0.08)
		elif habitat in [ReefHabitat.GARDEN, ReefHabitat.RIDGE, ReefHabitat.SPONGE]:
			var reef_edge := smoothstep(REEF_CHANNEL_EDGE, 0.32, reef_channel_value(x, z))
			var reef_stone := (0.58 if habitat == ReefHabitat.RIDGE else 0.28) * reef_edge
			basalt_w = maxf(basalt_w, reef_stone)
			sand_w = lerpf(sand_w, 0.42, reef_stone)


	# Smooth curvature AO accentuates gentle valleys & curved canyon walls
	var h_avg: float = (
		sample_height(x + 5.5, z) + sample_height(x - 5.5, z)
		+ sample_height(x, z + 5.5) + sample_height(x, z - 5.5)
	) * 0.25
	var cavity_ao: float = clampf(0.86 + (y - h_avg) * 0.04, 0.56, 1.0)
	return Color(sand_w, basalt_w, abyss_w, cavity_ao)


func get_biome_name_at(x: float, z: float) -> String:
	var y: float = sample_height(x, z)
	if y < -195.0:
		return "ABYSSAL TRENCH"
	if y < -100.0:
		return "ABYSSAL PLAIN"
	var b_mound: float = _noise_biome_mound.get_noise_2d(x, z)
	if b_mound > 0.22:
		return "SEAMOUNT HILLS"
	if y > -44.0:
		return "SUNLIT SHELF"
	return "CONTINENTAL SLOPE"

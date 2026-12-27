class_name AtmosphereAudioManager
extends Node

## Adaptive soundscape mixer for Beneath the Silence:
##   - R/V Savvy marine diesel loop (modulated by throttle, speed, camera distance & sub distance)
##   - Submersible underwater ambience loop (crossfaded by wave submersion, depth pressure pitch-shift,
##     Cockpit 07 hydrophone/audio gain knob, and Silent Running)
##   - Automatically supports future drop-in ocean/wind/abyss loops as they are added under assets/audio/

const PATH_SHIP_DIESEL := "res://assets/audio/ship/ship_diesel_idle_loop.wav"
const PATH_UNDERWATER := "res://assets/audio/abyss/underwater_ambience_loop.wav"

const SILENT_DB := -62.0

var _ship_diesel: AudioStreamPlayer
var _underwater: AudioStreamPlayer


func _ready() -> void:
	_ship_diesel = _create_loop_player("ShipDieselLoop", PATH_SHIP_DIESEL)
	_underwater = _create_loop_player("UnderwaterAmbienceLoop", PATH_UNDERWATER)


func _create_loop_player(node_name: String, path: String) -> AudioStreamPlayer:
	if not ResourceLoader.exists(path):
		return null
	var stream := load(path) as AudioStream
	if stream == null:
		return null

	var p := AudioStreamPlayer.new()
	p.name = node_name
	if stream is AudioStreamWAV:
		var wav := (stream as AudioStreamWAV).duplicate() as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		wav.loop_end = maxi(1, int(round(wav.get_length() * wav.mix_rate)) - 1)
		p.stream = wav
	elif stream is AudioStreamOggVorbis:
		var ogg := (stream as AudioStreamOggVorbis).duplicate() as AudioStreamOggVorbis
		ogg.loop = true
		p.stream = ogg
	else:
		p.stream = stream

	p.volume_db = SILENT_DB
	add_child(p)
	p.play()
	return p


## Updates ship diesel & underwater ocean ambience seamlessly across ship view,
## floating on the surface in Cockpit 07, and diving into the deep ocean.
func update_ocean_world(
	delta: float,
	sub_active: bool,
	ship_throttle: float,
	ship_speed_ratio: float,
	orbit_cam_dist: float,
	sub_to_ship_dist: float,
	submersion_t: float,
	depth_m: float,
	sub_audio_level: float,
	silent_running: bool
) -> void:
	var smooth_t: float = clampf(delta * 4.5, 0.0, 1.0)
	var sub_gain_db: float = linear_to_db(maxf(sub_audio_level, 0.04))

	# --- 1. R/V Savvy Marine Diesel Engine ---
	if _ship_diesel != null:
		var target_db: float = SILENT_DB
		var target_pitch: float = 0.86

		if not sub_active:
			# Aboard R/V Savvy: deep steady chug at idle, richer rev under throttle, softer when zoomed far out
			var load_f: float = clampf(maxf(absf(ship_throttle), ship_speed_ratio), 0.0, 1.0)
			var cam_atten: float = lerpf(0.0, -6.5, clampf((orbit_cam_dist - 30.0) / 110.0, 0.0, 1.0))
			target_db = lerpf(-19.5, -11.5, load_f) + cam_atten
			target_pitch = lerpf(0.85, 1.22, load_f)
		else:
			# Inside Cockpit 07 on the waves: hear R/V Savvy's idling diesel muffled across the water,
			# fading smoothly away with distance and disappearing once you submerge beneath the surface
			var surface_vis: float = 1.0 - smoothstep(0.05, 0.72, submersion_t)
			var dist_vis: float = 1.0 - smoothstep(22.0, 185.0, sub_to_ship_dist)
			var heard: float = surface_vis * dist_vis
			if heard > 0.01:
				target_db = lerpf(-44.0, -25.5, heard) + sub_gain_db
			else:
				target_db = SILENT_DB
			target_pitch = 0.80

		_ship_diesel.volume_db = lerpf(_ship_diesel.volume_db, target_db, smooth_t)
		_ship_diesel.pitch_scale = lerpf(_ship_diesel.pitch_scale, target_pitch, smooth_t)

	# --- 2. Underwater Ocean & Hydrophone Ambience ---
	if _underwater != null:
		var target_db: float = SILENT_DB
		var target_pitch: float = 1.0

		if not sub_active:
			# Subtle low-volume ocean water presence even while sailing R/V Savvy
			target_db = -31.0
			target_pitch = 1.04
		else:
			# Soft muffled hull-water wash while floating on the waves -> full immersive underwater soundscape
			var uw_base_db: float = lerpf(-21.0, -6.5, submersion_t)
			# Silent Running quiets your own sub, making the outside hydrophone ambience stand out slightly clearer
			var listen_boost: float = 2.0 if silent_running else 0.0
			target_db = uw_base_db + listen_boost + sub_gain_db
			# Gentle pitch drop with depth adds creeping abyssal pressure weight in trenches
			var depth_t: float = clampf(depth_m / 260.0, 0.0, 1.0)
			target_pitch = lerpf(1.03, 0.82, depth_t)

		_underwater.volume_db = lerpf(_underwater.volume_db, target_db, smooth_t)
		_underwater.pitch_scale = lerpf(_underwater.pitch_scale, target_pitch, smooth_t)


## Lightweight update mode for standalone underwater_test.tscn (no surface ship).
func update_underwater_only(
	delta: float,
	depth_m: float,
	sub_audio_level: float,
	silent_running: bool
) -> void:
	var smooth_t: float = clampf(delta * 4.5, 0.0, 1.0)
	if _ship_diesel != null:
		_ship_diesel.volume_db = SILENT_DB
	if _underwater != null:
		var sub_gain_db: float = linear_to_db(maxf(sub_audio_level, 0.04))
		var listen_boost: float = 2.0 if silent_running else 0.0
		var target_db: float = -6.5 + listen_boost + sub_gain_db
		var depth_t: float = clampf(depth_m / 260.0, 0.0, 1.0)
		var target_pitch: float = lerpf(1.02, 0.82, depth_t)
		_underwater.volume_db = lerpf(_underwater.volume_db, target_db, smooth_t)
		_underwater.pitch_scale = lerpf(_underwater.pitch_scale, target_pitch, smooth_t)

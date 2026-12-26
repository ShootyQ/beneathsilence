class_name SubmarineState
extends RefCounted

## Single source of truth for submarine simulation and diegetic cockpit instruments.
## Every physical switch, knob, lever, gauge needle, CRT display, sonar scope, and keyboard
## shortcut reads from and writes to this shared state.

signal state_changed(key: String)
signal sonar_ping_requested()
signal photo_snap_requested()
signal status_toast(message: String)

const SONAR_RANGES: Array[float] = [60.0, 140.0, 260.0, 450.0]
const CAMERA_NAMES: Array[String] = ["CAM-01 BOW", "CAM-02 BELLY", "CAM-03 STERN", "CAM-04 MAST ZOOM"]
const CRT_MODE_NAMES: Array[String] = ["LOW-LIGHT", "NIGHT VIS", "HI-CONTRAST"]
const SONAR_MODE_NAMES: Array[String] = ["OFF", "PASSIVE", "ACTIVE AUTO", "MANUAL"]
const CABIN_LIGHT_NAMES: Array[String] = ["BLACKOUT", "WARM AMBER", "RED NIGHT"]

# ---- Live Vehicle Telemetry ----
var depth_m: float = 28.0
var max_safe_depth_m: float = 300.0
var crush_depth_m: float = 380.0
var hull_pct: float = 100.0
var battery_pct: float = 96.0
var oxygen_pct: float = 100.0

var speed_mps: float = 0.0
var vertical_speed_mps: float = 0.0
var heading_deg: float = 0.0

# Continuous steering inputs (read by animated yoke)
var steer_pitch: float = 0.0
var steer_yaw: float = 0.0
var steer_strafe: float = 0.0

# ---- Overhead Right: Lighting & Power Bus ----
var floodlights_on: bool = true
var aux_spot_on: bool = false
var cabin_light_mode: int = 1 # 0=Blackout, 1=Warm, 2=Red
var port_light_on: bool = true
var stbd_light_on: bool = true

var camera_bus_on: bool = true
var sonar_bus_on: bool = true
var propulsion_bus_on: bool = true
var defogger_on: bool = true

# ---- Far-Left Wing: Ballast & Trim ----
var ballast_lever: float = 0.0 # -1.0 Dive .. +1.0 Ascend
var depth_hold: bool = true
var auto_level: bool = true
var silent_running: bool = false
var emergency_blow: bool = false

# ---- Left-Center: CRT Monitor & Camera Array ----
var active_camera: int = 0
var crt_display_mode: int = 0
var photo_count: int = 0

# ---- Center Console: Propulsion & Thrust ----
var thrusters_enabled: bool = true
var overdrive_enabled: bool = false
var brake_hold: bool = false
var strafe_enabled: bool = false
var precision_mode: bool = false
var heading_hold: bool = true

# ---- Right-Center & Far-Right: Sonar & Throttle ----
var sonar_range_idx: int = 1
var sonar_mode: int = 2
var sonar_sweep_speed: float = 1.0
var sonar_gain: float = 0.65
var audio_level: float = 0.65
var throttle_lever: float = 0.0 # -0.5 Astern .. +1.0 Ahead


func get_sonar_range() -> float:
	return SONAR_RANGES[clampi(sonar_range_idx, 0, SONAR_RANGES.size() - 1)]


func is_propulsion_active() -> bool:
	return propulsion_bus_on and thrusters_enabled and battery_pct > 0.5 and not brake_hold


func is_camera_powered() -> bool:
	return camera_bus_on and battery_pct > 0.5


func is_sonar_powered() -> bool:
	return sonar_bus_on and sonar_mode != 0 and battery_pct > 0.5


func is_depth_warning() -> bool:
	return depth_m >= max_safe_depth_m * 0.85


func is_master_caution() -> bool:
	return depth_m >= max_safe_depth_m or hull_pct < 35.0 or battery_pct < 20.0 or oxygen_pct < 25.0


func trigger_all_stop() -> void:
	throttle_lever = 0.0
	ballast_lever = 0.0
	overdrive_enabled = false
	emergency_blow = false
	emit_signal("state_changed", "all_stop")
	emit_signal("status_toast", "ALL STOP — THRUSTERS NEUTRAL")


func request_sonar_ping() -> void:
	if not sonar_bus_on or battery_pct <= 0.5:
		emit_signal("status_toast", "SONAR BUS UNPOWERED")
		return
	if sonar_mode == 0:
		sonar_mode = 3
		emit_signal("state_changed", "sonar_mode")
	emit_signal("sonar_ping_requested")


func request_photo_snap() -> void:
	if not is_camera_powered():
		emit_signal("status_toast", "CAMERA BUS UNPOWERED")
		return
	emit_signal("photo_snap_requested")


func set_camera(idx: int) -> void:
	active_camera = clampi(idx, 0, CAMERA_NAMES.size() - 1)
	emit_signal("state_changed", "active_camera")
	emit_signal("status_toast", "CRT FEED: %s" % CAMERA_NAMES[active_camera])


func cycle_crt_mode() -> void:
	crt_display_mode = (crt_display_mode + 1) % CRT_MODE_NAMES.size()
	emit_signal("state_changed", "crt_display_mode")
	emit_signal("status_toast", "CRT MODE: %s" % CRT_MODE_NAMES[crt_display_mode])


func cycle_cabin_light() -> void:
	cabin_light_mode = (cabin_light_mode + 1) % CABIN_LIGHT_NAMES.size()
	emit_signal("state_changed", "cabin_light_mode")
	emit_signal("status_toast", "CABIN LIGHTING: %s" % CABIN_LIGHT_NAMES[cabin_light_mode])

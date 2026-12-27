extends RefCounted
## Cockpit-local light rig. No environment, camera or glass changes.
const INTERIOR := 1 << 18
const CRT_COLORS := [Color("80dcec"), Color("77e092"), Color("ffc17a")]
# Blackout, warm service light and dark-adapted red night light.
const MAIN := [0.0, 0.52, 0.24]
const CLUSTER := [0.0, 0.125, 0.072]
const HELM := [0.0, 0.34, 0.19]
const DIAL := [0.034, 0.46, 0.24]
const DISPLAY := [0.24, 1.0, 0.48]
const INDICATOR := [0.15, 1.0, 0.42]
const BULBS := [Color("ffcf91"), Color("ffcf91"), Color("ff3924")]
const DIAL_COLORS := [Color("9bc0ac"), Color("ffe2af"), Color("ff603c")]

var task: SpotLight3D
var crt: OmniLight3D
var scope: OmniLight3D
var bounce: OmniLight3D
var dials: Array[StandardMaterial3D] = []
var indicators: Array[CockpitInteractable] = []
var brightness := 1.0

func _mount(parent: Node3D, lamp: Light3D, label: String, pos: Vector3, reach: float) -> void:
	lamp.name = label
	lamp.position = pos
	lamp.light_cull_mask = INTERIOR
	lamp.light_volumetric_fog_energy = 0.0
	lamp.light_indirect_energy = 0.0
	lamp.shadow_enabled = false
	if lamp is OmniLight3D:
		lamp.omni_range = reach
		lamp.omni_attenuation = 1.15
	elif lamp is SpotLight3D:
		lamp.spot_range = reach
	if not lamp.get_parent():
		parent.add_child(lamp)

func build(cabin: Node3D) -> void:
	var exterior := cabin.get_node("ExteriorFloodlights")
	for mesh in cabin.find_children("*", "MeshInstance3D", true, false):
		if not exterior.is_ancestor_of(mesh):
			mesh.layers = INTERIOR
	for area in cabin.find_children("*", "Area3D", true, false):
		if area is CockpitInteractable and area._led_material:
			indicators.append(area)
	_mount(cabin, cabin.cabin_light, "CabinMainLight", Vector3(-.18,.42,-.19), 2.05)
	_mount(cabin, cabin.gauge_light, "GaugeBacklight", Vector3(-.09,.635,-.78), .86)
	task = SpotLight3D.new()
	_mount(cabin, task, "HelmTask", Vector3(.06,.36,-.55), 1.5)
	task.rotation_degrees.x = -66
	task.spot_angle = 48
	task.spot_angle_attenuation = 1.65
	task.spot_attenuation = 1.2
	# Screen spill follows each tilted panel, including during camera focus.
	crt = OmniLight3D.new()
	scope = OmniLight3D.new()
	_mount(cabin.get_node("LeftCrtConsole"), crt, "MonitorSpill", Vector3(-.055,.015,.15), .48)
	_mount(cabin.get_node("RightSonarConsole"), scope, "ScopeSpill", Vector3(-.045,.01,.15), .47)
	scope.light_color = Color("61ed96")
	bounce = OmniLight3D.new()
	_mount(cabin, bounce, "OceanBounce", Vector3(0,.04,-1.10), 1.75)
	bounce.light_color = Color("70b5d1")
	for lamp in [crt, scope, bounce]:
		lamp.light_specular = .18
	update(cabin, 1.0)

func _fade(lamp: Light3D, energy: float, tint: Color, weight: float) -> void:
	lamp.light_color = lamp.light_color.lerp(tint, weight)
	lamp.light_energy = lerpf(lamp.light_energy, energy, weight)
	if lamp.light_energy < .0001:
		lamp.light_energy = 0
	lamp.visible = lamp.light_energy > 0

func update(cabin: Node3D, weight: float) -> void:
	var state: SubmarineState = cabin.state
	var powered := state.battery_pct > .5
	var mode := state.cabin_light_mode
	if mode == 1 and state.silent_running:
		mode = 2
	if not powered:
		mode = 0
		weight = 1.0
	_fade(cabin.cabin_light, MAIN[mode], BULBS[mode], weight)
	_fade(cabin.gauge_light, CLUSTER[mode], BULBS[mode], weight)
	_fade(task, HELM[mode], BULBS[mode], weight)
	# Reflected daylight disappears by the twilight zone, even on battery loss.
	_fade(bounce, .21 * (1.0 - smoothstep(0,155,state.depth_m)), bounce.light_color, weight)
	brightness = lerpf(brightness, DISPLAY[mode] if powered else 0.0, weight)
	_fade(crt, .038 * DISPLAY[mode] if state.is_camera_powered() else 0.0,
		CRT_COLORS[state.crt_display_mode], weight)
	_fade(scope, .036 * DISPLAY[mode] if state.is_sonar_powered() else 0.0, scope.light_color, weight)
	for mat in [cabin.crt_material, cabin.sonar_material]:
		mat.set_shader_parameter("instrument_brightness", brightness)
	for face in dials:
		face.emission = face.emission.lerp(DIAL_COLORS[mode], weight)
		face.emission_energy_multiplier = lerpf(face.emission_energy_multiplier,
			DIAL[mode] if powered else 0.0, weight)
	for area in indicators:
		area.indicator_scale = lerpf(area.indicator_scale, INDICATOR[mode] if powered else 0.0, weight)

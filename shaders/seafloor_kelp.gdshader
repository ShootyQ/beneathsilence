shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Lightweight GPU-swaying underwater kelp & seagrass shader for MultiMeshInstance3D clusters.

uniform vec3 base_color : source_color = vec3(0.055, 0.18, 0.09);
uniform vec3 tip_color : source_color = vec3(0.30, 0.48, 0.14);
uniform float sway_strength = 0.24;
uniform float sway_speed = 1.25;
uniform float marine_daylight = 1.0;
varying float v_depth;

varying float v_height_t;

void vertex() {
	// Normalized blade height (0 at seabed root, 1 at frond tip)
	v_height_t = clamp(VERTEX.y * 0.32, 0.0, 1.0);
	vec3 world_origin = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	v_depth = max(0.0, -world_origin.y);
	float phase = world_origin.x * 0.27 + world_origin.z * 0.31 + TIME * sway_speed;
	float bend = v_height_t * v_height_t * sway_strength;
	VERTEX.x += sin(phase + VERTEX.y * 0.85) * bend;
	VERTEX.z += cos(phase * 0.78 + VERTEX.y * 0.65) * bend * 0.75;
}

void fragment() {
	vec3 col = mix(base_color, tip_color, v_height_t);
	// Slight translucency feel on frond tips under headlights / shallow daylight
	ALBEDO = col;
	EMISSION = col * 0.055 * marine_daylight * (1.0 - smoothstep(30.0, 47.0, v_depth));
	ROUGHNESS = 0.72;
	METALLIC = 0.0;
	SPECULAR = 0.25;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}

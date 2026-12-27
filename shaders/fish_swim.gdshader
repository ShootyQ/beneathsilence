shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// GPU vertex-animated fish schooling shader for MultiMeshInstance3D:
//   - Assumes normalized fish mesh with nose at Z = -0.5, tail at Z = +0.5, dorsal at +Y
//   - INSTANCE_CUSTOM = vec4(phase_offset, swim_speed, bend_amp, brightness_var)
//   - Zero CPU skinning cost: 100+ animated swimming fish in 1 draw call per species!

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform float rim_iridescence : hint_range(0.0, 1.0) = 0.22;
uniform float color_vibrancy : hint_range(0.5, 1.8) = 1.15;
uniform float marine_daylight = 1.0;
uniform bool use_vertex_colors = false;

varying float v_tint;
varying float v_spine;
varying float v_depth;

void vertex() {
	v_depth = max(0.0, -(MODEL_MATRIX * vec4(VERTEX, 1.0)).y);
	float phase = INSTANCE_CUSTOM.x;
	float spd = (INSTANCE_CUSTOM.y > 0.01) ? INSTANCE_CUSTOM.y : 7.5;
	float amp = (INSTANCE_CUSTOM.z > 0.01) ? INSTANCE_CUSTOM.z : 1.0;
	v_tint = (INSTANCE_CUSTOM.w > 0.01) ? INSTANCE_CUSTOM.w : 1.0;

	// Normalized spine coordinate: 0.0 at nose (-0.5) -> 1.0 at tail tip (+0.5)
	float spine_t = clamp(VERTEX.z + 0.5, 0.0, 1.0);
	v_spine = spine_t;

	// Traveling lateral S-wave from head to tail (tail whips fastest, slight natural head yaw)
	float wave = sin(TIME * spd + phase - spine_t * 5.2);
	float sway = (spine_t * spine_t * 0.135 + (1.0 - spine_t) * 0.014) * amp;
	VERTEX.x += wave * sway;

	// Gentle pectoral/body roll synchronized with tail beat
	float roll_a = wave * 0.075 * spine_t * amp;
	float cr = cos(roll_a);
	float sr = sin(roll_a);
	vec2 xy = VERTEX.xy;
	VERTEX.x = xy.x * cr - xy.y * sr;
	VERTEX.y = xy.x * sr + xy.y * cr;
}

void fragment() {
	vec3 tex_col = use_vertex_colors ? COLOR.rgb : texture(albedo_tex, UV).rgb;
	// Subtle vibrancy & per-fish brightness diversity across the school
	float luma = dot(tex_col, vec3(0.299, 0.587, 0.114));
	vec3 vibrant = mix(vec3(luma), tex_col, color_vibrancy) * v_tint;

	// Wet iridescent scale Fresnel catches shallow sunlight & Cockpit 07 floodlights
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fres = pow(1.0 - ndv, 3.0);

	ALBEDO = vibrant;
	ROUGHNESS = 0.28;
	METALLIC = 0.08;
	SPECULAR = 0.65;
	// Tiny sheen so bright coral colors stay crisp through murky blue water without glowing in the dark
	EMISSION = vibrant * (0.055 + fres * rim_iridescence * 0.25) * marine_daylight * (1.0 - smoothstep(30.0, 80.0, v_depth));
}

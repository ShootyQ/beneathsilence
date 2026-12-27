shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// Read the baked, linear glTF vertex colors. The same projected caustic texture
// as the seafloor gives coral a moving sunlight pattern without extra lights.
uniform sampler2D caustics_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 sun_direction = vec3(0.45, 0.42, -0.78);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.86);
uniform float sun_energy = 1.6;
uniform float sway_strength = 0.0;
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	// Only the flexible golden fronds sway, and their base remains fixed.
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	float t = clamp(VERTEX.y / 2.1, 0.0, 1.0);
	float phase = center.x * 0.42 + center.z * 0.25 + TIME * 1.15;
	VERTEX.x += sin(phase + VERTEX.y) * t * t * sway_strength;
	VERTEX.z += cos(phase * 0.83) * t * t * sway_strength * 0.65;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	float depth = max(0.0, -world_pos.y);
	float shallow = 1.0 - smoothstep(3.0, 44.0, depth);
	vec3 s = normalize(sun_direction);
	float sunlit = smoothstep(-0.01, 0.20, s.y) * clamp(sun_energy * 0.68, 0.0, 1.25);
	vec3 refr = normalize(vec3(s.x * 0.75, max(s.y, 0.45), s.z * 0.75));
	vec2 projection = world_pos.xz + refr.xz / max(refr.y, 0.35) * min(depth, 36.0);
	float a = texture(caustics_tex, projection * 0.16 + vec2(TIME * 0.034, TIME * 0.019)).r;
	float b = texture(caustics_tex, projection * 0.23 + vec2(-TIME * 0.026, TIME * 0.031)).r;
	float net = clamp(min(a, b) * 1.8 + a * b * 1.2, 0.0, 1.0);
	float up = mix(0.22, 1.0, max(0.0, dot(normalize(world_normal), s)));
	float strength = shallow * sunlit * net * up;
	// Keep ambient color modest and allow the normal cockpit floodlights to
	// reveal the full colors; no glowing coral at night.
	EMISSION = (ALBEDO * 0.50 + vec3(0.07, 0.13, 0.12)) * sun_color * strength * 0.46;
}

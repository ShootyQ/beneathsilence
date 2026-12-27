shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// Read the baked, linear glTF vertex colors. The same projected caustic texture
// as the seafloor gives coral a moving sunlight pattern without extra lights.
uniform sampler2D caustics_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 sun_direction = vec3(0.45, 0.42, -0.78);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.86);
uniform float sun_energy = 1.6;
uniform float sway_strength = 0.0;
uniform float sway_height = 2.1;
varying vec3 world_pos;
varying vec3 world_normal;
varying float colony_height;
varying vec3 variant_data;

void vertex() {
	// Only the flexible golden fronds sway, and their base remains fixed.
	vec3 center = (MODEL_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	colony_height = VERTEX.y;
	variant_data = INSTANCE_CUSTOM.rgb;
	float t = clamp(VERTEX.y / sway_height, 0.0, 1.0);
	float phase = center.x * 0.42 + center.z * 0.25 + TIME * 1.15;
	VERTEX.x += sin(phase + VERTEX.y) * t * t * sway_strength;
	VERTEX.z += cos(phase * 0.83) * t * t * sway_strength * 0.65;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	vec3 base = COLOR.rgb;
	float luma = dot(base, vec3(0.30, 0.59, 0.11));
	vec3 palette[8] = {
		vec3(0.92, 0.025, 0.24), vec3(0.98, 0.22, 0.018),
		vec3(0.96, 0.63, 0.035), vec3(0.34, 0.055, 0.72),
		vec3(0.026, 0.65, 0.52), vec3(0.35, 0.68, 0.035),
		vec3(0.045, 0.22, 0.88), vec3(0.94, 0.78, 0.60)
	};
	vec3 vivid = palette[int(clamp(round(variant_data.x * 7.0), 0.0, 7.0))];
	float tone = clamp(0.29 + sqrt(max(luma, 0.0)) * 1.17, 0.30, 1.0);
	vec3 natural = clamp(mix(vec3(luma), base, 1.28), vec3(0.0), vec3(1.0));
	ALBEDO = mix(natural, vivid * tone * variant_data.y, variant_data.z);
	// Gentle local occlusion at the colony base anchors it into the sand.
	AO = mix(0.74, 1.0, smoothstep(0.0, 0.38, colony_height));
	AO_LIGHT_AFFECT = 0.25;
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	float depth = max(0.0, -world_pos.y);
	float shallow = 1.0 - smoothstep(3.0, 53.0, depth);
	vec3 s = normalize(sun_direction);
	float sunlit = smoothstep(-0.01, 0.20, s.y) * clamp(sun_energy * 0.68, 0.0, 1.25);
	vec2 refr_xz = s.xz * 0.75;
	vec3 refr = vec3(refr_xz.x, sqrt(max(0.0, 1.0 - dot(refr_xz, refr_xz))), refr_xz.y);
	vec2 projection = world_pos.xz + refr.xz / max(refr.y, 0.35) * min(depth, 36.0);
	float a = texture(caustics_tex, projection * 0.115 + vec2(TIME * 0.034, TIME * 0.019)).r;
	float b = texture(caustics_tex, projection * 0.178 + vec2(-TIME * 0.026, TIME * 0.031)).r;
	float net = clamp(min(a, b) * 1.8 + a * b * 1.2, 0.0, 1.0);
	float up = mix(0.22, 1.0, max(0.0, dot(normalize(world_normal), s)));
	float strength = shallow * sunlit * net * up;
	// Keep ambient color modest and allow the normal cockpit floodlights to
	// reveal the full colors; no glowing coral at night.
	// Colored diffuse return is a modest stand-in for bounced sunlight; it
	// disappears at night, and the caustic bands match the neighboring sand.
	EMISSION = ALBEDO * vec3(1.0, 0.95, 0.85) * shallow * sunlit * 0.075
		+ (ALBEDO * 0.70 + vec3(0.09, 0.13, 0.10)) * sun_color * strength * 0.58;
}

shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// Laptop-friendly underwater volumetric sun shafts (god-rays):
//   - Soft Fresnel edge fade eliminates flat-card artifacts
//   - Animated caustic curtain shimmer synced to ocean waves
//   - Depth-buffer soft intersection fades cleanly into curved seafloor hills
//   - Reacts live to sun color, elevation, fog/overcast, and camera depth

uniform sampler2D caustics_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

uniform vec3 shaft_color : source_color = vec3(0.32, 0.84, 0.92);
uniform float intensity : hint_range(0.0, 2.0) = 0.42;
uniform float water_surface_y = 0.0;
uniform float max_ray_depth = 66.0;

varying vec3 v_world_pos;
varying float v_seed;

float linearize_depth(float raw_d, vec2 uv, mat4 inv_proj) {
	if (raw_d <= 0.00001) {
		return 1000.0;
	}
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 ndc = vec4(vec3(uv, raw_d) * 2.0 - 1.0, 1.0);
#else
	vec4 ndc = vec4(uv * 2.0 - 1.0, raw_d, 1.0);
#endif
	vec4 view_p = inv_proj * ndc;
	view_p.xyz /= view_p.w;
	return -view_p.z;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Per-ribbon seed packed in COLOR.r so adjacent shafts shimmer out of phase
	v_seed = COLOR.r;
}

void fragment() {
	if (intensity <= 0.002) {
		discard;
	}

	// Never show god-rays poking above the actual water surface
	float below_surface = water_surface_y - v_world_pos.y;
	if (below_surface < 0.05) {
		discard;
	}

	// Smooth horizontal curtain profile (0 at ribbon edges, peak at center)
	float horiz = sin(UV.x * 3.14159265);
	horiz = pow(clamp(horiz, 0.0, 1.0), 2.1);

	// Vertical fade: gentle entry right under waves, long exponential decay into twilight
	float top_fade = smoothstep(0.05, 3.2, below_surface);
	float depth_t = clamp(below_surface / max_ray_depth, 0.0, 1.0);
	float bottom_fade = pow(1.0 - depth_t, 1.60) * smoothstep(0.0, 0.16, UV.y) * (1.0 - smoothstep(0.82, 1.0, UV.y));

	// View-angle Fresnel fade prevents seeing razor-thin cards edge-on
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float angle_fade = pow(clamp(ndv, 0.0, 1.0), 1.45);

	// Softly fade shafts very close to the cockpit glass or far out in the fog
	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float near_fade = smoothstep(4.5, 11.0, cam_dist);
	float far_fade = 1.0 - smoothstep(32.0, 74.0, cam_dist);

	// Dual-scrolling striated caustic shimmer along the shaft
	vec2 uv_a = vec2(UV.x * 1.45 + v_seed * 3.7 + TIME * 0.022, UV.y * 0.45 - TIME * 0.032);
	vec2 uv_b = vec2(UV.x * 2.35 - v_seed * 2.1 - TIME * 0.018, UV.y * 0.65 - TIME * 0.024);
	float streak = texture(caustics_tex, uv_a).r * 0.62 + texture(caustics_tex, uv_b).r * 0.38;
	float curtain = mix(0.32, 1.25, smoothstep(0.08, 0.78, streak));

	// Depth-buffer soft intersection against seafloor, rocks, and wrecks
	float ray_z = -VERTEX.z;
	float scene_z = linearize_depth(texture(depth_texture, SCREEN_UV).r, SCREEN_UV, INV_PROJECTION_MATRIX);
	float soft_depth = clamp((scene_z - ray_z) / 4.5, 0.0, 1.0);

	float alpha = horiz * top_fade * bottom_fade * angle_fade * near_fade * far_fade * curtain * soft_depth * intensity;
	// Additive blending already multiplies by alpha; do not square it.
	ALBEDO = shaft_color;
	ALPHA = clamp(alpha, 0.0, 0.20);
}

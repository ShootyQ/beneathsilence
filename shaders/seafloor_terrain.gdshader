shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// Triplanar PBR seafloor shader:
//   - Rippled silt/sand on flat shelves & plains (world XZ projection)
//   - Stratified volcanic basalt on steep cliffs & trench walls (3-axis triplanar, zero stretching)
//   - Dual-scrolling shallow-water sunlight caustics (0 - 38 m depth, reacts to sun color/energy)
//   - Zero UV / tangent attribute requirements for fast chunk streaming

uniform sampler2D sand_albedo_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D sand_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D basalt_albedo_tex : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D basalt_normal_tex : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D caustics_tex : repeat_enable, filter_linear_mipmap;

uniform float sand_scale = 0.12;
uniform float basalt_scale = 0.085;
uniform float normal_strength : hint_range(0.0, 2.0) = 0.92;

// Driven live by OceanShowcaseController so caustics shift with time of day & vanish at night/depth
uniform vec3 sun_direction = vec3(0.45, 0.42, -0.78);
uniform vec3 sun_color : source_color = vec3(0.82, 0.95, 1.0);
uniform float sun_energy = 1.4;
uniform float caustics_strength : hint_range(0.0, 2.5) = 0.95;
uniform float caustics_max_depth = 42.0;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying vec4 v_biome_color;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	// Vertex color channel packing:
	//   r = sand/silt weight, g = basalt/ridge weight, b = abyssal depth darkening, a = cavity/AO
	v_biome_color = COLOR;
}

vec3 sample_triplanar_albedo(sampler2D tex, vec3 wp, vec3 w_blend, float scale) {
	vec3 cx = texture(tex, wp.zy * scale).rgb;
	vec3 cy = texture(tex, wp.xz * scale).rgb;
	vec3 cz = texture(tex, wp.xy * scale).rgb;
	return cx * w_blend.x + cy * w_blend.y + cz * w_blend.z;
}

vec3 sample_triplanar_normal_offset(sampler2D tex, vec3 wp, vec3 w_blend, float scale) {
	vec2 nx = texture(tex, wp.zy * scale).xy * 2.0 - 1.0;
	vec2 ny = texture(tex, wp.xz * scale).xy * 2.0 - 1.0;
	vec2 nz = texture(tex, wp.xy * scale).xy * 2.0 - 1.0;
	vec3 ox = vec3(0.0, nx.y, nx.x);
	vec3 oy = vec3(ny.x, 0.0, ny.y);
	vec3 oz = vec3(nz.x, nz.y, 0.0);
	return ox * w_blend.x + oy * w_blend.y + oz * w_blend.z;
}

void fragment() {
	vec3 wn = normalize(v_world_normal);
	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float detail_fade = 1.0 - smoothstep(48.0, 210.0, cam_dist);

	// Sharp triplanar axis weights for rock walls
	vec3 tri_w = pow(abs(wn), vec3(4.0));
	tri_w /= max(tri_w.x + tri_w.y + tri_w.z, 0.0001);

	// Subtle large-scale macro patch modulation prevents visible tiling across wide plains
	float macro_a = sin(v_world_pos.x * 0.031 + v_world_pos.z * 0.024) * 0.5 + 0.5;
	float macro_b = cos(v_world_pos.x * 0.017 - v_world_pos.z * 0.037) * 0.5 + 0.5;
	float macro_var = mix(0.84, 1.14, macro_a * 0.6 + macro_b * 0.4);

	// Sample rippled silt/sand (top-down XZ with secondary large scale)
	vec2 sand_uv = v_world_pos.xz * sand_scale;
	vec3 sand_col = mix(
		texture(sand_albedo_tex, sand_uv).rgb,
		texture(sand_albedo_tex, sand_uv * 0.37 + vec2(0.19, 0.41)).rgb,
		0.38
	) * macro_var;

	// Sample stratified basalt rock (3-axis triplanar — zero cliff UV stretch)
	vec3 rock_col = sample_triplanar_albedo(basalt_albedo_tex, v_world_pos, tri_w, basalt_scale) * mix(0.86, 1.12, macro_b);

	// Blend sand vs basalt by slope + biome ridge weight
	float slope = 1.0 - clamp(wn.y, 0.0, 1.0);
	float rock_mask = clamp(
		smoothstep(0.16, 0.42, slope) * 0.92 + v_biome_color.g * 0.65 - v_biome_color.r * 0.18,
		0.0,
		1.0
	);

	// Subtle cool abyssal shift at deep trench & plain depths
	float depth_m = max(0.0, -v_world_pos.y);
	float abyss_t = clamp(max(v_biome_color.b, smoothstep(55.0, 220.0, depth_m)), 0.0, 1.0);
	vec3 base_albedo = mix(sand_col, rock_col, rock_mask);
	vec3 deep_tint = vec3(0.42, 0.52, 0.58);
	base_albedo = mix(base_albedo, base_albedo * deep_tint, abyss_t * 0.65);

	// Ambient occlusion in crevices / trench bottoms
	float cavity_ao = clamp(v_biome_color.a, 0.45, 1.0);
	ALBEDO = base_albedo * cavity_ao;

	// Perturb world normal cleanly without needing UV/tangent streams
	if (detail_fade > 0.01) {
		vec2 sn = texture(sand_normal_tex, sand_uv).xy * 2.0 - 1.0;
		vec3 sand_n_off = vec3(sn.x, 0.0, sn.y) * 0.72;
		vec3 rock_n_off = sample_triplanar_normal_offset(basalt_normal_tex, v_world_pos, tri_w, basalt_scale);
		vec3 n_off = mix(sand_n_off, rock_n_off, rock_mask) * normal_strength * detail_fade;
		vec3 final_wn = normalize(wn + n_off);
		NORMAL = normalize((VIEW_MATRIX * vec4(final_wn, 0.0)).xyz);
	}

	// Matte silt vs slightly slick wet basalt rock (catches Cockpit 07 floodlights nicely)
	ROUGHNESS = mix(0.94, 0.76, rock_mask);
	METALLIC = mix(0.02, 0.08, rock_mask);
	SPECULAR = mix(0.18, 0.42, rock_mask);

	// Shallow-water sunlight caustics projected along the refracted sun ray (fades cleanly by ~45 m)
	vec3 s_dir = normalize(sun_direction);
	float sun_above = smoothstep(-0.04, 0.20, s_dir.y);
	float depth_fade = 1.0 - smoothstep(3.0, caustics_max_depth, depth_m);
	vec3 refr_sun = normalize(vec3(s_dir.x * 0.75, max(s_dir.y, 0.24), s_dir.z * 0.75));
	float sun_face = smoothstep(0.08, 0.78, dot(wn, refr_sun));
	float caust_vis = sun_above * depth_fade * sun_face * detail_fade * caustics_strength * clamp(sun_energy * 0.68, 0.0, 1.45);

	if (caust_vis > 0.005) {
		// Project world XZ onto the surface along the refracted sunlight angle so caustics slant realistically!
		vec2 proj_xz = v_world_pos.xz + (refr_sun.xz / max(refr_sun.y, 0.35)) * min(depth_m, 36.0);
		vec2 c_uv1 = proj_xz * 0.064 + vec2(TIME * 0.025, TIME * 0.018);
		vec2 c_uv2 = proj_xz * 0.092 + vec2(-TIME * 0.020, TIME * 0.029);
		float c1 = texture(caustics_tex, c_uv1).r;
		float c2 = texture(caustics_tex, c_uv2).r;
		float caustic_net = clamp(min(c1, c2) * 2.0 + (c1 * c2) * 1.55, 0.0, 1.0);
		// Shift from warm golden-cyan right under the surface -> crisp marine turquoise deeper down
		float warm_shallow = 1.0 - smoothstep(4.0, 22.0, depth_m);
		vec3 caust_tint = mix(vec3(0.24, 0.78, 0.88), sun_color * vec3(0.86, 0.98, 1.0), 0.38 + warm_shallow * 0.42);
		// Gentle ambient sky-bounce fill makes curved hills glow softly in shallow sunlit water
		vec3 water_bounce = caust_tint * (0.045 * sun_face * depth_fade * sun_above * clamp(sun_energy * 0.55, 0.0, 1.0));
		EMISSION = caust_tint * caustic_net * caust_vis * 0.78 + water_bounce;
	} else {
		EMISSION = vec3(0.0);
	}
}

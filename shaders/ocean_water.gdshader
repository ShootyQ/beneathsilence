shader_type spatial;
render_mode cull_disabled, depth_draw_always;

// Synchronized simulation clock driven by OceanSystem so GPU waves match CPU buoyancy 1:1
uniform float ocean_time = 0.0;
uniform float wave_height_scale : hint_range(0.0, 2.5) = 1.0;
uniform float wave_choppiness : hint_range(0.0, 1.6) = 1.0;

// Optical water palette for clear sunlit shelves, storms, and deep blue water.
uniform vec3 deep_water_color : source_color = vec3(0.006, 0.024, 0.048);
uniform vec3 shallow_water_color : source_color = vec3(0.025, 0.135, 0.165);
uniform vec3 sss_color : source_color = vec3(0.03, 0.34, 0.32);
uniform vec3 absorption_coeff = vec3(0.075, 0.035, 0.026);
uniform float water_clarity : hint_range(0.0, 1.0) = 1.0;
uniform float marine_daylight : hint_range(0.0, 1.0) = 1.0;
uniform vec3 foam_color : source_color = vec3(0.88, 0.93, 0.96);

// Surface micro-ripples & foam textures (seamless NoiseTexture2D assigned by OceanSystem)
uniform sampler2D normal_map_a : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_map_b : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_noise_tex : repeat_enable, filter_linear_mipmap;

uniform float detail_normal_strength : hint_range(0.0, 1.5) = 0.58;
uniform float capillary_strength : hint_range(0.0, 1.0) = 0.22;
uniform float base_roughness : hint_range(0.01, 0.4) = 0.038;
uniform float sss_strength : hint_range(0.0, 2.5) = 0.95;
uniform float whitecap_threshold : hint_range(0.2, 1.2) = 0.64;
uniform float whitecap_intensity : hint_range(0.0, 2.0) = 1.05;
uniform float hull_foam_depth : hint_range(0.1, 4.0) = 1.35;
uniform float refraction_strength : hint_range(0.0, 0.08) = 0.022;

// Sun state for subsurface scattering through backlit wave crests
uniform vec3 sun_direction = vec3(0.45, 0.42, -0.78);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.86);
uniform float sun_energy = 1.6;

// Live research ship state for bow collar, hull shadow/AO, and trailing Kelvin V-wake
uniform vec3 ship_pos = vec3(0.0, 0.0, 0.0);
uniform vec2 ship_forward = vec2(0.0, -1.0);
uniform float ship_speed = 0.0;
uniform float ship_half_length = 18.0;
uniform float ship_half_beam = 4.2;
uniform int wake_count = 0;
uniform vec4 wake_trail[12]; // (world_x, world_z, age_0_to_1, speed_norm)

// First-person submarine dry-cabin exclusion & underwater underside shading
uniform vec3 sub_cabin_pos = vec3(0.0, -999.0, 0.0);
uniform bool sub_cabin_enabled = false;
uniform vec3 sub_cabin_right = vec3(1, 0, 0);
uniform vec3 sub_cabin_up = vec3(0, 1, 0);
uniform vec3 sub_cabin_back = vec3(0, 0, 1);
uniform float cam_underwater = 0.0;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_wave_height;
varying float v_jacobian;
varying float v_cam_dist;

// 8-wave deep-ocean Gerstner spectrum with precomputed k = 2*PI/wl and omega = sqrt(9.81*k)*speed_mult
// MUST remain synchronized with OceanWaves in scripts/ocean/ocean_waves.gd!
// WAVE_GEOM: vec4(dir_x, dir_z, k, base_amplitude_m)
const vec4 WAVE_GEOM[8] = {
	vec4( 0.8660,  0.5000, 0.053247, 0.72),  // wl 118.0 m
	vec4( 0.7314, -0.6820, 0.082673, 0.48),  // wl  76.0 m
	vec4( 0.9659,  0.2588, 0.136591, 0.30),  // wl  46.0 m
	vec4( 0.5000,  0.8660, 0.202683, 0.21),  // wl  31.0 m
	vec4(-0.3420,  0.9397, 0.292241, 0.14),  // wl  21.5 m
	vec4( 0.8829, -0.4695, 0.442478, 0.095), // wl  14.2 m
	vec4( 0.2588, -0.9659, 0.668424, 0.062), // wl   9.4 m
	vec4(-0.7660, -0.6428, 1.030030, 0.038)  // wl   6.1 m
};

// WAVE_DYN: vec4(base_choppiness, omega, phase_offset, fade_start_dist)
const vec4 WAVE_DYN[8] = {
	vec4(0.62, 0.664923, 0.00, 1400.0),
	vec4(0.66, 0.882559, 1.37, 1000.0),
	vec4(0.76, 1.203868, 2.91,  650.0),
	vec4(0.84, 1.522886, 4.18,  430.0),
	vec4(0.90, 1.896371, 0.84,  300.0),
	vec4(0.98, 2.416786, 5.23,  200.0),
	vec4(1.05, 3.072853, 2.15,  135.0),
	vec4(1.10, 3.973466, 3.74,   90.0)
};

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 xz = world_origin.xz;

	float dist_to_cam = length(xz - CAMERA_POSITION_WORLD.xz);
	v_cam_dist = dist_to_cam;

	vec3 disp = vec3(0.0);
	vec3 tangent = vec3(1.0, 0.0, 0.0);
	vec3 binormal = vec3(0.0, 0.0, 1.0);

	for (int i = 0; i < 8; i++) {
		float fade_start = WAVE_DYN[i].w;
		float wave_fade = 1.0 - smoothstep(fade_start, fade_start * 2.1 + 180.0, dist_to_cam);
		float amp = WAVE_GEOM[i].w * wave_height_scale * wave_fade;
		if (amp < 0.001) {
			continue;
		}

		vec2 dir = WAVE_GEOM[i].xy;
		float k = WAVE_GEOM[i].z;
		float base_chop = WAVE_DYN[i].x;
		float omega = WAVE_DYN[i].y;
		float phase0 = WAVE_DYN[i].z;

		float theta = k * dot(dir, xz) - omega * ocean_time + phase0;
		float s = sin(theta);
		float c = cos(theta);

		float horiz = min(amp * base_chop * wave_choppiness, 0.165 / k);
		float kh = k * horiz;
		float ka = k * amp;

		disp.x += dir.x * horiz * c;
		disp.y += amp * s;
		disp.z += dir.y * horiz * c;

		tangent.x -= dir.x * dir.x * kh * s;
		tangent.y += dir.x * ka * c;
		tangent.z -= dir.x * dir.y * kh * s;

		binormal.x -= dir.x * dir.y * kh * s;
		binormal.y += dir.y * ka * c;
		binormal.z -= dir.y * dir.y * kh * s;
	}

	float jacobian = tangent.x * binormal.z - tangent.z * binormal.x;

	VERTEX += disp;
	vec3 surface_n = normalize(cross(binormal, tangent));
	NORMAL = surface_n;

	v_world_pos = world_origin + disp;
	v_world_normal = normalize((MODEL_MATRIX * vec4(surface_n, 0.0)).xyz);
	v_wave_height = disp.y;
	v_jacobian = jacobian;
}

float linearize_depth(float raw_depth, vec2 screen_uv, mat4 inv_proj) {
	if (raw_depth <= 0.00001) {
		return 1000.0;
	}
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(screen_uv, raw_depth) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, raw_depth);
#endif
	vec4 view = inv_proj * vec4(ndc, 1.0);
	view.xyz /= view.w;
	return -view.z;
}

void fragment() {
	// Clip only inside the oriented pressure cabin, after wave displacement.
	// The bow tapers from the side walls to the center windshield.
	if (sub_cabin_enabled) {
		vec3 d = v_world_pos - sub_cabin_pos;
		vec3 local = vec3(dot(d, sub_cabin_right), dot(d, sub_cabin_up), dot(d, sub_cabin_back));
		float bow_width = mix(0.66, 1.21, clamp((local.z + 1.37) / 0.56, 0.0, 1.0));
		float half_width = mix(bow_width, 1.43, clamp((local.z + 0.81) / 0.65, 0.0, 1.0));
		if (local.z > -1.37 && local.z < 1.12 &&
			local.y > -1.07 && local.y < 0.91 && abs(local.x) < half_width) {
			discard;
		}
	}

	vec2 wp = v_world_pos.xz;
	float dist = v_cam_dist;

	float detail_fade = 1.0 - smoothstep(65.0, 560.0, dist);
	float micro_fade = 1.0 - smoothstep(18.0, 110.0, dist);

	// Dual prime-ratio scrolling normal maps (2 texture taps total, zero visible tiling)
	vec2 uv_a = wp * 0.043 + vec2(ocean_time * 0.022, ocean_time * 0.013);
	vec2 uv_b = wp * 0.137 + vec2(-ocean_time * 0.019, ocean_time * 0.031);
	vec2 n_a = texture(normal_map_a, uv_a).xy * 2.0 - 1.0;
	vec2 n_b = texture(normal_map_b, uv_b).xy * 2.0 - 1.0;

	vec2 total_slope = (n_a * 0.60 + n_b * 0.45) * detail_normal_strength * detail_fade;

	// Lightweight 2-wave analytical capillary glint only close to camera
	if (micro_fade > 0.01 && capillary_strength > 0.001) {
		float ph1 = dot(vec2(0.89, 0.45), wp) * 2.8 - ocean_time * 4.1;
		float ph2 = dot(vec2(-0.56, 0.83), wp) * 5.2 - ocean_time * 6.0;
		vec2 cap = vec2(0.89, 0.45) * (cos(ph1) * 0.05) + vec2(-0.56, 0.83) * (cos(ph2) * 0.03);
		total_slope += cap * capillary_strength * micro_fade;
	}

	// ---- Research Ship Hull Contact, Shadow AO, Bow Collar & Kelvin V-Wake ----
	vec2 rel_ship = wp - ship_pos.xz;
	float wake_foam = 0.0;
	float hull_shadow = 1.0;

	// Cheap squared-distance + oriented-box early-out skips ~90% of screen pixels
	if (dot(rel_ship, rel_ship) < 28900.0) { // 170 m radius
		vec2 fwd = normalize(ship_forward);
		vec2 right_v = vec2(-fwd.y, fwd.x);
		float along = dot(rel_ship, fwd);
		float across = dot(rel_ship, right_v);

		// Hull shadow + bow collar only near the ship itself (with smooth fade well inside box bounds)
		if (abs(across) < 18.0 && along > -28.0 && along < 26.0) {
			float bow_t = clamp((along + ship_half_length) / (2.0 * ship_half_length), 0.0, 1.0);
			float hull_width_here = ship_half_beam * mix(0.92, 0.20, pow(bow_t, 2.2));
			float d_across = abs(across) - hull_width_here;
			float d_along = abs(along) - ship_half_length;
			float hull_sdf = length(max(vec2(d_across, d_along), vec2(0.0))) + min(max(d_across, d_along), 0.0);

			// Smooth window guarantees zero hard box edges anywhere around the ship
			float box_fade = (1.0 - smoothstep(11.0, 17.5, abs(across)))
				* (1.0 - smoothstep(20.0, 25.5, along))
				* smoothstep(-27.5, -21.0, along);

			hull_shadow = mix(1.0, mix(0.46, 1.0, smoothstep(0.0, 7.5, hull_sdf)), box_fade);

			float speed_n = clamp(abs(ship_speed) / 6.5, 0.0, 1.25);
			// Foam decays rapidly ahead of the prow tip instead of projecting forward like a slab
			float ahead_of_bow = max(along - (ship_half_length + 0.35), 0.0);
			float ahead_fade = exp(-ahead_of_bow * 1.35);

			// Tight waterline collar hugging the hull contour
			float collar_band = exp(-max(hull_sdf, 0.0) * mix(1.8, 0.95, speed_n)) * ahead_fade;

			// Swept-back bow V-wave mustache fanning outward from the prow cheeks
			float dist_from_bow = clamp(ship_half_length - along, 0.0, 28.0);
			float v_arm_x = hull_width_here + dist_from_bow * 0.24;
			float v_arm_dist = abs(abs(across) - v_arm_x);
			float bow_v = exp(-(v_arm_dist * v_arm_dist) / mix(1.2, 4.5, dist_from_bow / 28.0))
				* smoothstep(26.0, 1.5, dist_from_bow)
				* smoothstep(ship_half_length + 1.8, ship_half_length - 0.5, along)
				* speed_n * 0.85;

			wake_foam += clamp((collar_band * (0.24 + 0.65 * speed_n) + bow_v) * box_fade, 0.0, 1.15);
		}

		// Trailing prop wash + twin Kelvin V-wake arms (12-sample compact trail)
		if (wake_count > 0 && abs(across) < 55.0 && along < 12.0) {
			for (int i = 0; i < 12; i++) {
				if (i >= wake_count) {
					break;
				}
				vec4 pt = wake_trail[i];
				float spd = pt.w;
				if (spd < 0.04) {
					continue;
				}
				vec2 d_pt = wp - pt.xy;
				float r2 = dot(d_pt, d_pt);
				float age = pt.z;
				float max_r = mix(7.0, 36.0, age);
				if (r2 > max_r * max_r) {
					continue;
				}

				float fade = (1.0 - age) * (1.0 - age) * spd;
				float prop_r = mix(2.6, 8.5, age);
				wake_foam += exp(-r2 / (prop_r * prop_r)) * fade * 0.50;

				float r = sqrt(r2);
				float kelvin_r = mix(3.4, 28.0, age);
				float ring_w = mix(1.6, 4.4, age);
				float ring_d = r - kelvin_r;
				float ring = exp(-(ring_d * ring_d) / (ring_w * ring_w));
				wake_foam += ring * fade * 0.30;

				if (r > 0.3 && ring > 0.06) {
					total_slope += (d_pt / r) * (sin(ring_d * 1.6) * ring * fade * 0.14);
				}
			}
		}
	}

	vec3 world_normal_base = normalize(v_world_normal);
	vec3 world_normal = normalize(vec3(
		world_normal_base.x - total_slope.x,
		world_normal_base.y,
		world_normal_base.z - total_slope.y
	));

	// ---- Underwater Underside View (Snell's Window + Refracted Sun Disc Looking Up) ----
	if (!FRONT_FACING) {
		vec3 under_normal = -world_normal;
		NORMAL = normalize((VIEW_MATRIX * vec4(under_normal, 0.0)).xyz);
		vec3 world_view = normalize(CAMERA_POSITION_WORLD - v_world_pos);
		vec3 ray_up = -world_view;
		float cos_theta = clamp(dot(under_normal, world_view), 0.0, 1.0);
		// Critical angle for water->air is ~48.6 deg (cos ~0.66): bright rippling sky inside, dark mirror outside
		float snell = smoothstep(0.42, 0.76, cos_theta);
		float snell_rim = smoothstep(0.38, 0.56, cos_theta) * (1.0 - smoothstep(0.62, 0.84, cos_theta));

		vec3 sun_dir = normalize(sun_direction);
		float sun_above = marine_daylight * smoothstep(-0.08, 0.16, sun_dir.y);
		// Refract sun vector into water (Snell's law, eta = 0.75) so looking toward the sun from below aligns cleanly
		vec2 refr_xz = sun_dir.xz * 0.75;
		vec3 refracted_to_sun = vec3(refr_xz.x, sqrt(max(0.0, 1.0 - dot(refr_xz, refr_xz))), refr_xz.y);
		// Wave normal distorts the refracted sun rays into shimmering underwater sun-ribbons
		vec3 disturbed_ray = normalize(ray_up + vec3(total_slope.x, 0.0, total_slope.y) * 0.65);
		float sun_align = clamp(dot(disturbed_ray, refracted_to_sun), 0.0, 1.0);
		float sun_disc = pow(sun_align, 72.0) * 2.4 + pow(sun_align, 12.0) * 0.68;
		float sun_halo = pow(sun_align, 3.2) * 0.38;

		// Depth absorption dims the overhead window naturally as the sub sinks past 50-110 m
		float cam_depth = max(0.0, v_world_pos.y - CAMERA_POSITION_WORLD.y);
		float depth_atten = exp(-cam_depth * mix(0.042, 0.020, water_clarity)) * (1.0 - smoothstep(80.0, 220.0, cam_depth));

		vec3 sky_day = mix(vec3(0.27, 0.65, 0.70), vec3(0.72, 0.90, 0.88), water_clarity);
		vec3 sky_window = mix(vec3(0.006, 0.023, 0.042), sky_day, sun_above);
		vec3 tir_col = mix(vec3(0.004, 0.014, 0.027), shallow_water_color * 0.58, marine_daylight * water_clarity) * mix(0.50, 1.0, depth_atten);
		vec3 sun_glare = mix(vec3(0.45, 0.92, 0.96), sun_color, 0.68) * (sun_disc + sun_halo) * sun_above * max(sun_energy * 0.65, 0.25);

		// Subtle sparkling foam/crest glow visible from underneath
		float crest_glow = smoothstep(0.15, 0.95, v_wave_height) * 0.14 * sun_above * snell;
		vec3 under_col = (mix(tir_col, sky_window, snell) + sun_glare * (0.28 + 0.72 * snell) + sky_day * sun_above * (snell_rim * 0.20 + crest_glow)) * depth_atten;

		ALBEDO = tir_col * depth_atten;
		EMISSION = under_col;
		ROUGHNESS = 0.08;
		SPECULAR = 0.35;
		METALLIC = 0.0;
		ALPHA = 1.0;
	} else {
		NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);

		// ---- Depth Buffer Thickness & Fast Conditional Underwater Refraction ----
		float water_depth = -VERTEX.z;
		float raw_depth_center = texture(depth_texture, SCREEN_UV).r;
		float scene_depth_center = linearize_depth(raw_depth_center, SCREEN_UV, INV_PROJECTION_MATRIX);
		float thickness_center = clamp(scene_depth_center - water_depth, 0.0, 120.0);

		vec3 transmittance = exp(-thickness_center * absorption_coeff);
		vec3 refracted_bg = vec3(0.0);
		float thickness = thickness_center;

		// Only pay for screen refraction where water is shallow enough that underwater objects are visible!
		float refract_limit = mix(24.0, 55.0, water_clarity);
		if (thickness_center < refract_limit && dist < 240.0) {
			vec2 refract_uv = clamp(
				SCREEN_UV + total_slope * refraction_strength / max(water_depth * 0.06, 1.0),
				vec2(0.001),
				vec2(0.999)
			);
			float raw_depth_ref = texture(depth_texture, refract_uv).r;
			float scene_depth_ref = linearize_depth(raw_depth_ref, refract_uv, INV_PROJECTION_MATRIX);

			vec2 final_uv = (scene_depth_ref >= water_depth) ? refract_uv : SCREEN_UV;
			thickness = (scene_depth_ref >= water_depth) ? clamp(scene_depth_ref - water_depth, 0.0, 120.0) : thickness_center;
			transmittance = exp(-thickness * absorption_coeff);
			float refract_fade = (1.0 - smoothstep(refract_limit - 12.0, refract_limit, thickness_center)) * (1.0 - smoothstep(160.0, 240.0, dist));
			refracted_bg = textureLod(screen_texture, final_uv, 0.0).rgb * refract_fade;
		}

		float shallow_t = exp(-thickness * mix(0.13, 0.039, water_clarity));

		// ---- Physically-Based Fresnel (Seawater F0 = 0.02) ----
		vec3 world_view = normalize(CAMERA_POSITION_WORLD - v_world_pos);
		float n_dot_v = clamp(dot(world_normal, world_view), 0.0, 1.0);
		float fresnel = 0.02 + 0.98 * pow(1.0 - n_dot_v, 5.0);

		// ---- Subsurface Scattering (Backlit Emerald-Teal Wave Crests) ----
		vec3 sun_dir = normalize(sun_direction);
		float sun_above = marine_daylight * smoothstep(-0.05, 0.15, sun_dir.y);
		float crest_factor = smoothstep(-0.1, 1.35 * max(wave_height_scale, 0.25), v_wave_height);
		vec3 scatter_dir = normalize(sun_dir + world_normal * 0.55);
		float back_scatter = pow(clamp(dot(world_view, -scatter_dir), 0.0, 1.0), 3.5);
		float wrap_scatter = clamp(dot(world_normal, sun_dir) * 0.5 + 0.5, 0.0, 1.0);
		float sss_amount = (back_scatter * 1.15 + wrap_scatter * 0.22) * crest_factor * sss_strength * sun_above;
		vec3 sss_light = sss_color * sun_color * max(sun_energy, 0.15) * sss_amount * (1.0 - fresnel * 0.65);

		// ---- Multi-Layer Sea Foam (Whitecaps + Hull Contact + Ship Wake) ----
		float f_tex_a = texture(foam_noise_tex, wp * 0.072 + vec2(ocean_time * 0.015, ocean_time * 0.009)).r;
		float f_tex_b = texture(foam_noise_tex, wp * 0.205 - vec2(ocean_time * 0.021, -ocean_time * 0.014)).r;
		float foam_pattern = f_tex_a * 0.62 + f_tex_b * 0.38;

		float crest_compress = clamp((whitecap_threshold - v_jacobian) * 2.4, 0.0, 1.0);
		float whitecap = smoothstep(0.32, 0.72, crest_compress * foam_pattern * 1.65) * whitecap_intensity;
		float streaks = smoothstep(0.56, 0.82, f_tex_a * (0.45 + 0.65 * crest_factor)) * 0.20 * whitecap_intensity * smoothstep(0.35, 1.2, wave_height_scale);

		float depth_foam_band = 1.0 - smoothstep(0.0, hull_foam_depth, thickness_center);
		float contact_foam = smoothstep(0.24, 0.68, depth_foam_band * (0.55 + 0.85 * f_tex_b)) * 0.92;
		float styled_wake = smoothstep(0.14, 0.68, wake_foam * (0.48 + 0.88 * foam_pattern));

		float total_foam = clamp(max(max(whitecap + streaks, contact_foam), styled_wake), 0.0, 1.0);
		total_foam *= (1.0 - smoothstep(420.0, 1450.0, dist) * 0.65);

		// ---- Final PBR Composition ----
		vec3 water_body = mix(deep_water_color, shallow_water_color, shallow_t) * hull_shadow;
		float bg_weight = (1.0 - fresnel) * (1.0 - total_foam);
		vec3 refracted_term = refracted_bg * transmittance * bg_weight;

		vec3 diffuse_water = water_body * (vec3(1.0) - transmittance * 0.85);
		ALBEDO = mix(diffuse_water, foam_color * hull_shadow, total_foam);
		EMISSION = refracted_term + sss_light * (1.0 - total_foam) * hull_shadow;

		float dist_rough = smoothstep(80.0, 1200.0, dist) * 0.16;
		float water_rough = clamp(base_roughness + dist_rough + wake_foam * 0.12, 0.02, 0.45);
		ROUGHNESS = mix(water_rough, 0.84, total_foam);
		SPECULAR = mix(0.48, 0.12, total_foam);
		METALLIC = 0.0;
		ALPHA = 1.0;
	}
}

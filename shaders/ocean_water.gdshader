shader_type spatial;
render_mode cull_disabled, depth_draw_always;

// Synchronized simulation clock driven by OceanSystem so GPU waves match CPU buoyancy 1:1
uniform float ocean_time = 0.0;
uniform float wave_height_scale : hint_range(0.0, 2.5) = 1.0;
uniform float wave_choppiness : hint_range(0.0, 1.6) = 1.0;

// Optical water palette (North Atlantic / deep oceanographic tones)
uniform vec3 deep_water_color : source_color = vec3(0.006, 0.024, 0.048);
uniform vec3 shallow_water_color : source_color = vec3(0.025, 0.135, 0.165);
uniform vec3 sss_color : source_color = vec3(0.03, 0.34, 0.32);
uniform vec3 absorption_coeff = vec3(0.42, 0.14, 0.065);
uniform vec3 foam_color : source_color = vec3(0.88, 0.93, 0.96);

// Surface micro-ripples & foam textures (seamless NoiseTexture2D assigned by OceanSystem)
uniform sampler2D normal_map_a : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D normal_map_b : hint_normal, repeat_enable, filter_linear_mipmap;
uniform sampler2D foam_noise_tex : repeat_enable, filter_linear_mipmap;

uniform float detail_normal_strength : hint_range(0.0, 1.5) = 0.55;
uniform float capillary_strength : hint_range(0.0, 1.0) = 0.24;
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
uniform vec4 wake_trail[24]; // (world_x, world_z, age_0_to_1, speed_norm)

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;

varying vec3 v_world_pos;
varying vec3 v_world_normal;
varying float v_wave_height;
varying float v_jacobian;
varying float v_cam_dist;

// 8-wave deep-ocean Gerstner spectrum.
// MUST remain identical to OceanWaves.WAVES in scripts/ocean/ocean_waves.gd!
// Format: vec4(dir_x, dir_z, wavelength_m, base_amplitude_m)
const vec4 WAVE_GEOM[8] = {
	vec4( 0.8660,  0.5000, 118.0, 0.72), // Primary long ocean swell
	vec4( 0.7314, -0.6820,  76.0, 0.48), // Cross ocean swell
	vec4( 0.9659,  0.2588,  46.0, 0.30), // Secondary wind swell
	vec4( 0.5000,  0.8660,  31.0, 0.21), // Diagonal medium swell
	vec4(-0.3420,  0.9397,  21.5, 0.14), // Cross chop swell
	vec4( 0.8829, -0.4695,  14.2, 0.095), // Short wind wave
	vec4( 0.2588, -0.9659,   9.4, 0.062), // Steep short chop
	vec4(-0.7660, -0.6428,   6.1, 0.038)  // Fine wavelets
};

// Format: vec3(base_choppiness, speed_mult, phase_offset)
const vec3 WAVE_DYN[8] = {
	vec3(0.62, 0.92, 0.00),
	vec3(0.66, 0.98, 1.37),
	vec3(0.76, 1.04, 2.91),
	vec3(0.84, 1.08, 4.18),
	vec3(0.90, 1.12, 0.84),
	vec3(0.98, 1.16, 5.23),
	vec3(1.05, 1.20, 2.15),
	vec3(1.10, 1.25, 3.74)
};

// Analytical capillary wavelets (dir_x, dir_z, k, angular_speed)
const vec4 CAPILLARY_WAVES[4] = {
	vec4( 0.89,  0.45, 2.35, 3.6),
	vec4( 0.52, -0.85, 3.70, 4.7),
	vec4(-0.74,  0.67, 5.85, 6.2),
	vec4( 0.28,  0.96, 8.90, 7.9)
};

const float GRAVITY = 9.81;

void vertex() {
	vec3 world_origin = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 xz = world_origin.xz;

	// Distance from camera used to softly attenuate high-frequency displacement near horizon
	float dist_to_cam = length(xz - CAMERA_POSITION_WORLD.xz);
	v_cam_dist = dist_to_cam;

	vec3 disp = vec3(0.0);
	vec3 tangent = vec3(1.0, 0.0, 0.0);   // dP / dx
	vec3 binormal = vec3(0.0, 0.0, 1.0);  // dP / dz

	for (int i = 0; i < 8; i++) {
		vec2 dir = WAVE_GEOM[i].xy;
		float wl = WAVE_GEOM[i].z;
		float base_amp = WAVE_GEOM[i].w;
		float base_chop = WAVE_DYN[i].x;
		float speed_mult = WAVE_DYN[i].y;
		float phase0 = WAVE_DYN[i].z;

		// Taper short waves with distance so outer clipmap rings never alias or wobble
		float wave_fade = 1.0 - smoothstep(wl * 14.0, wl * 32.0 + 260.0, dist_to_cam);
		float amp = base_amp * wave_height_scale * wave_fade;
		if (amp < 0.0005) {
			continue;
		}

		float k = 6.28318530718 / wl;
		float omega = sqrt(GRAVITY * k) * speed_mult;
		float theta = k * dot(dir, xz) - omega * ocean_time + phase0;

		float s = sin(theta);
		float c = cos(theta);

		// Clamp per-wave horizontal steepness so crests sharpen without ever self-intersecting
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

	// Jacobian determinant measures crest compression (< 0.65 => cresting whitecap foam)
	float jacobian = tangent.x * binormal.z - tangent.z * binormal.x;

	VERTEX += disp;
	// Right-handed Godot +Y up: cross(dP/dz, dP/dx) points upward
	vec3 surface_n = normalize(cross(binormal, tangent));
	NORMAL = surface_n;

	v_world_pos = world_origin + disp;
	v_world_normal = normalize((MODEL_MATRIX * vec4(surface_n, 0.0)).xyz);
	v_wave_height = disp.y;
	v_jacobian = jacobian;
}

// Fast analytical capillary micro-ripples that never tile at any altitude
vec2 capillary_slope(vec2 p, float t) {
	vec2 slope = vec2(0.0);
	for (int i = 0; i < 4; i++) {
		vec2 d = CAPILLARY_WAVES[i].xy;
		float k = CAPILLARY_WAVES[i].z;
		float w = CAPILLARY_WAVES[i].w;
		float ph = dot(d, p) * k - t * w;
		float a = cos(ph) * (0.045 / float(i + 1));
		slope += d * a;
	}
	return slope;
}

float linearize_depth(float raw_depth, vec2 screen_uv, mat4 inv_proj) {
	if (raw_depth <= 0.00001) {
		return 1000.0;
	}
	vec3 ndc = vec3(screen_uv * 2.0 - 1.0, raw_depth);
	vec4 view = inv_proj * vec4(ndc, 1.0);
	view.xyz /= view.w;
	return -view.z;
}

void fragment() {
	vec2 wp = v_world_pos.xz;
	float dist = v_cam_dist;

	// Distance attenuation keeps near water crisp and far ocean smooth without sparkle aliasing
	float detail_fade = 1.0 - smoothstep(75.0, 680.0, dist);
	float micro_fade = 1.0 - smoothstep(25.0, 220.0, dist);

	// Dual-scale scrolling normal maps at non-harmonic prime ratios to eliminate visible tiling
	vec2 uv_a = wp * 0.041 + vec2(ocean_time * 0.022, ocean_time * 0.013);
	vec2 uv_b = wp * 0.113 + vec2(-ocean_time * 0.018, ocean_time * 0.029);
	vec2 uv_c = wp * 0.271 + vec2(ocean_time * 0.036, -ocean_time * 0.024);

	vec3 n_a = texture(normal_map_a, uv_a).xyz * 2.0 - 1.0;
	vec3 n_b = texture(normal_map_b, uv_b).xyz * 2.0 - 1.0;
	vec3 n_c = texture(normal_map_a, uv_c).xyz * 2.0 - 1.0;

	vec2 tex_slope = (n_a.xy * 0.55 + n_b.xy * 0.35 + n_c.xy * 0.25 * micro_fade)
		* detail_normal_strength * detail_fade;
	vec2 cap_slope = capillary_slope(wp, ocean_time) * capillary_strength * micro_fade;

	// ---- Research Ship Hull Contact, Shadow AO, Bow Collar & Kelvin V-Wake ----
	vec2 rel_ship = wp - ship_pos.xz;
	float dist_to_ship = length(rel_ship);
	float wake_foam = 0.0;
	float hull_shadow = 1.0;
	vec2 wake_slope = vec2(0.0);

	if (dist_to_ship < 240.0) {
		vec2 fwd = normalize(ship_forward);
		vec2 right_v = vec2(-fwd.y, fwd.x);
		float along = dot(rel_ship, fwd);   // +bow, -stern
		float across = dot(rel_ship, right_v);

		// Tapered hull contour matching the_savvy_research.glb (pointed bow at +along, wider stern at -along)
		float bow_t = clamp((along + ship_half_length) / (2.0 * ship_half_length), 0.0, 1.0);
		float hull_width_here = ship_half_beam * mix(0.92, 0.22, pow(bow_t, 2.2));

		float d_across = abs(across) - hull_width_here;
		float d_along = abs(along) - ship_half_length;
		float hull_sdf = length(max(vec2(d_across, d_along), vec2(0.0))) + min(max(d_across, d_along), 0.0);

		// Soft hull ambient occlusion/reflection darkening right beside the ship's towering hull
		hull_shadow = mix(0.42, 1.0, smoothstep(0.0, 9.5, hull_sdf));

		// Bow wave foam collar when moving (plus gentle waterline lap even at rest)
		float speed_n = clamp(abs(ship_speed) / 6.5, 0.0, 1.35);
		float bow_zone = smoothstep(-4.0, ship_half_length * 0.92, along);
		float collar_band = exp(-max(hull_sdf, 0.0) * mix(1.4, 0.52, speed_n));
		float bow_burst = smoothstep(ship_half_length * 0.55, ship_half_length + 1.5, along)
			* exp(-abs(across) * 0.35) * speed_n * 1.15;
		wake_foam += clamp(collar_band * (0.28 + 0.85 * speed_n * bow_zone) + bow_burst, 0.0, 1.2);

		// Trailing turbulent prop wash + twin Kelvin V-wake arms along recorded ship trail
		for (int i = 0; i < 24; i++) {
			if (i >= wake_count) {
				break;
			}
			vec4 pt = wake_trail[i];
			float age = pt.z;       // 0 at stern -> 1 faded out
			float spd = pt.w;
			if (spd < 0.03) {
				continue;
			}
			vec2 d_pt = wp - pt.xy;
			float r = length(d_pt);
			float fade = (1.0 - age) * (1.0 - age) * spd;

			// Center frothy prop wash
			float prop_radius = mix(2.6, 8.8, age);
			float prop = exp(-(r * r) / (prop_radius * prop_radius));
			wake_foam += prop * fade * 0.42;

			// Twin Kelvin V-wake ring expansion (~19.5 deg envelope)
			float kelvin_r = mix(3.4, 29.0, age);
			float ring_w = mix(1.5, 4.6, age);
			float ring_d = abs(r - kelvin_r);
			float ring = exp(-(ring_d * ring_d) / (ring_w * ring_w));
			wake_foam += ring * fade * 0.24;

			// Physical ripple perturbation along the Kelvin wake crest
			if (r > 0.2 && ring > 0.04) {
				vec2 radial = d_pt / r;
				float ripple = sin((r - kelvin_r) * 1.65) * ring * fade;
				wake_slope += radial * ripple * 0.14;
			}
		}
	}

	// Combine macro Gerstner world normal + detail normal maps + capillary + wake slope
	vec3 world_normal_base = normalize(v_world_normal);
	vec2 total_slope = tex_slope + cap_slope + wake_slope;
	vec3 world_normal = normalize(vec3(
		world_normal_base.x - total_slope.x,
		world_normal_base.y,
		world_normal_base.z - total_slope.y
	));

	// Convert perturbed world normal back to view space for Godot's PBR lighting & sky reflections
	NORMAL = normalize((VIEW_MATRIX * vec4(world_normal, 0.0)).xyz);

	// ---- Depth Buffer Thickness & Artifact-Free Underwater Refraction ----
	float water_depth = -VERTEX.z;
	float raw_depth_center = texture(depth_texture, SCREEN_UV).r;
	float scene_depth_center = linearize_depth(raw_depth_center, SCREEN_UV, INV_PROJECTION_MATRIX);
	float thickness_center = clamp(scene_depth_center - water_depth, 0.0, 180.0);

	// Refract screen UV by perturbed normal, falling back cleanly if offset hits foreground hull
	vec2 refract_uv = clamp(SCREEN_UV + total_slope * refraction_strength / max(water_depth * 0.06, 1.0), vec2(0.001), vec2(0.999));
	float raw_depth_ref = texture(depth_texture, refract_uv).r;
	float scene_depth_ref = linearize_depth(raw_depth_ref, refract_uv, INV_PROJECTION_MATRIX);

	vec2 final_uv = (scene_depth_ref >= water_depth) ? refract_uv : SCREEN_UV;
	float thickness = (scene_depth_ref >= water_depth) ? clamp(scene_depth_ref - water_depth, 0.0, 180.0) : thickness_center;
	vec3 refracted_bg = textureLod(screen_texture, final_uv, 0.0).rgb;

	// Beer-Lambert depth absorption: red drops quickly, cyan-green penetrates deeper, abyss turns ink-blue
	vec3 transmittance = exp(-thickness * absorption_coeff);
	float shallow_t = exp(-thickness * 0.11);

	// ---- Physically-Based Fresnel (Seawater F0 = 0.02) ----
	vec3 world_view = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float n_dot_v = clamp(dot(world_normal, world_view), 0.0, 1.0);
	float fresnel = 0.02 + 0.98 * pow(1.0 - n_dot_v, 5.0);

	// ---- Subsurface Scattering (Backlit Emerald-Teal Glow in Thin Wave Crests) ----
	vec3 sun_dir = normalize(sun_direction);
	float sun_above = smoothstep(-0.05, 0.15, sun_dir.y);
	float crest_factor = smoothstep(-0.1, 1.35 * max(wave_height_scale, 0.25), v_wave_height);
	// Light passing through wave toward viewer + grazing sky scatter inside crest
	vec3 scatter_dir = normalize(sun_dir + world_normal * 0.55);
	float back_scatter = pow(clamp(dot(world_view, -scatter_dir), 0.0, 1.0), 3.5);
	float wrap_scatter = clamp(dot(world_normal, sun_dir) * 0.5 + 0.5, 0.0, 1.0);
	float sss_amount = (back_scatter * 1.15 + wrap_scatter * 0.22) * crest_factor * sss_strength * sun_above;
	vec3 sss_light = sss_color * sun_color * max(sun_energy, 0.15) * sss_amount * (1.0 - fresnel * 0.65);

	// ---- Multi-Layer Sea Foam (Whitecaps + Langmuir Streaks + Hull Contact + Ship Wake) ----
	float f_tex_a = texture(foam_noise_tex, wp * 0.068 + vec2(ocean_time * 0.015, ocean_time * 0.009)).r;
	float f_tex_b = texture(foam_noise_tex, wp * 0.195 - vec2(ocean_time * 0.021, -ocean_time * 0.014)).r;
	float foam_pattern = f_tex_a * 0.62 + f_tex_b * 0.38;

	// 1. Breaking wave-crest whitecaps from Gerstner Jacobian compression
	float crest_compress = clamp((whitecap_threshold - v_jacobian) * 2.4, 0.0, 1.0);
	float whitecap = smoothstep(0.32, 0.72, crest_compress * foam_pattern * 1.65) * whitecap_intensity;
	// Delicate wind-blown foam streaks trailing behind crests
	float streaks = smoothstep(0.56, 0.82, f_tex_a * (0.45 + 0.65 * crest_factor)) * 0.22 * whitecap_intensity * smoothstep(0.35, 1.2, wave_height_scale);

	// 2. Crisp waterline contact foam where water meets the submerged ship hull or shallows
	float depth_foam_band = 1.0 - smoothstep(0.0, hull_foam_depth, thickness_center);
	float contact_foam = smoothstep(0.24, 0.68, depth_foam_band * (0.55 + 0.85 * f_tex_b)) * 0.92;

	// 3. Ship wake & bow collar foam modulated by bubbly noise so it breaks up organically
	float styled_wake = smoothstep(0.14, 0.68, wake_foam * (0.48 + 0.88 * foam_pattern));

	float total_foam = clamp(max(max(whitecap + streaks, contact_foam), styled_wake), 0.0, 1.0);
	// Fade micro-foam gently in extreme distance so horizon stays clean
	total_foam *= (1.0 - smoothstep(450.0, 1800.0, dist) * 0.65);

	// ---- Final PBR Composition ----
	vec3 water_body = mix(deep_water_color, shallow_water_color, shallow_t) * hull_shadow;

	// Energy-conserving blend: transparent shallow water shows refracted underwater scene in EMISSION;
	// deep water relies on water_body + SSS + Fresnel sky reflection.
	float bg_weight = (1.0 - fresnel) * (1.0 - total_foam);
	vec3 refracted_term = refracted_bg * transmittance * bg_weight;

	// Attenuate diffuse albedo where background transmits straight through
	vec3 diffuse_water = water_body * (vec3(1.0) - transmittance * 0.85);
	ALBEDO = mix(diffuse_water, foam_color * hull_shadow, total_foam);

	// EMISSION carries already-lit underwater refraction + translucent emerald crest glow
	EMISSION = refracted_term + sss_light * (1.0 - total_foam) * hull_shadow;

	// Distance roughness increase mimics unresolved sub-pixel ocean glitter (prevents aliasing & gives realistic horizon sheen)
	float dist_rough = smoothstep(80.0, 1400.0, dist) * 0.16;
	float water_rough = clamp(base_roughness + dist_rough + wake_foam * 0.12, 0.02, 0.45);
	ROUGHNESS = mix(water_rough, 0.84, total_foam);
	SPECULAR = mix(0.48, 0.12, total_foam);
	METALLIC = 0.0;
	ALPHA = 1.0;
}

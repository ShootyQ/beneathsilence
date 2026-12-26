shader_type sky;

// Atmospheric & weather parameters driven by OceanShowcaseController
uniform vec3 day_top_color : source_color = vec3(0.11, 0.27, 0.52);
uniform vec3 day_horizon_color : source_color = vec3(0.56, 0.70, 0.82);
uniform vec3 sunset_horizon_color : source_color = vec3(0.95, 0.45, 0.22);
uniform vec3 night_top_color : source_color = vec3(0.012, 0.022, 0.048);
uniform vec3 night_horizon_color : source_color = vec3(0.035, 0.058, 0.095);
uniform vec3 ocean_ground_color : source_color = vec3(0.015, 0.045, 0.075);

uniform float cloud_coverage : hint_range(0.0, 1.0) = 0.52;
uniform float cloud_density : hint_range(0.0, 2.0) = 0.95;
uniform float cloud_speed : hint_range(0.0, 0.2) = 0.012;
uniform float cloud_scale : hint_range(0.2, 4.0) = 1.15;
uniform float haze_strength : hint_range(0.0, 1.5) = 0.42;
uniform float fog_overcast : hint_range(0.0, 1.0) = 0.15;
uniform float exposure_scale : hint_range(0.2, 3.0) = 1.0;
uniform vec3 sky_sun_dir = vec3(-0.52, 0.36, -0.77);

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float cloud_fbm(vec2 p, int octaves) {
	float v = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < octaves; i++) {
		v += amp * value_noise(p);
		p = rot * p * 2.04 + vec2(13.7, 7.1);
		amp *= 0.5;
	}
	return v;
}

float star_field(vec3 dir) {
	vec3 p = dir * 240.0;
	vec3 ip = floor(p);
	vec3 fp = fract(p) - 0.5;
	float h = fract(sin(dot(ip, vec3(127.1, 311.7, 74.7))) * 43758.5453);
	if (h < 0.992) {
		return 0.0;
	}
	float d = length(fp);
	float twinkle = 0.75 + 0.25 * sin(TIME * 2.5 + h * 120.0);
	return smoothstep(0.22, 0.02, d) * ((h - 0.992) / 0.008) * twinkle;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sun_dir = normalize(sky_sun_dir);
	float sun_elev = sun_dir.y;

	// Day / sunset / night blend factors
	float day_factor = smoothstep(-0.08, 0.22, sun_elev);
	float sunset_factor = smoothstep(-0.14, 0.05, sun_elev) * (1.0 - smoothstep(0.06, 0.36, sun_elev));
	float night_factor = 1.0 - smoothstep(-0.18, 0.04, sun_elev);

	// Base Rayleigh-style zenith-to-horizon gradient
	float up_t = clamp(dir.y, 0.0, 1.0);
	float horizon_curve = pow(1.0 - up_t, 3.2);
	float mid_curve = pow(1.0 - up_t, 1.35);

	vec3 top_col = mix(night_top_color, day_top_color, day_factor);
	vec3 hor_col = mix(night_horizon_color, day_horizon_color, day_factor);

	// Warm Mie scattering band toward the sun at low elevation
	float sun_cos = dot(dir, sun_dir);
	float sun_azimuth_glow = pow(max(sun_cos * 0.5 + 0.5, 0.0), 3.0);
	hor_col = mix(hor_col, sunset_horizon_color, sunset_factor * (0.45 + 0.55 * sun_azimuth_glow));
	top_col = mix(top_col, vec3(0.16, 0.20, 0.34), sunset_factor * 0.45);

	// Overcast / marine fog desaturation
	vec3 overcast_top = mix(vec3(0.05, 0.07, 0.09), vec3(0.32, 0.38, 0.44), day_factor);
	vec3 overcast_hor = mix(vec3(0.06, 0.08, 0.10), vec3(0.52, 0.58, 0.63), day_factor);
	top_col = mix(top_col, overcast_top, fog_overcast);
	hor_col = mix(hor_col, overcast_hor, fog_overcast);

	vec3 sky_col = mix(top_col, hor_col, mix(mid_curve, horizon_curve, 0.45));

	// Mie forward scattering halo + crisp HDR solar / lunar disk
	float mie_broad = pow(max(sun_cos, 0.0), 8.0) * (0.28 + 0.55 * sunset_factor);
	float mie_tight = pow(max(sun_cos, 0.0), 96.0) * 1.1;
	float sun_disk = smoothstep(0.99935, 0.99978, sun_cos);

	vec3 sun_tint = mix(vec3(1.0, 0.52, 0.24), vec3(1.0, 0.96, 0.88), smoothstep(0.02, 0.28, sun_elev));
	float sun_vis = smoothstep(-0.06, 0.02, sun_elev) * (1.0 - fog_overcast * 0.85);
	sky_col += sun_tint * (mie_broad * 0.6 + mie_tight * 0.9) * sun_vis * max(LIGHT0_ENERGY, 0.25);
	sky_col += sun_tint * sun_disk * 18.0 * sun_vis * max(LIGHT0_ENERGY, 0.25);

	// Subtle moon glow + stars at night
	if (night_factor > 0.01) {
		vec3 moon_dir = normalize(vec3(-0.35, 0.32, -0.88));
		float moon_cos = dot(dir, moon_dir);
		float moon_disk = smoothstep(0.9992, 0.99965, moon_cos);
		float moon_halo = pow(max(moon_cos, 0.0), 48.0) * 0.22;
		sky_col += vec3(0.75, 0.85, 1.0) * (moon_disk * 4.5 + moon_halo) * night_factor * (1.0 - fog_overcast * 0.8);
		if (dir.y > 0.03 && !AT_CUBEMAP_PASS) {
			float stars = star_field(dir) * smoothstep(0.03, 0.25, dir.y) * night_factor * (1.0 - fog_overcast);
			sky_col += vec3(0.82, 0.90, 1.0) * stars * 1.4;
		}
	}

	// Layered ocean clouds projected onto a curved atmospheric shell
	if (dir.y > 0.005 && cloud_coverage > 0.01) {
		// Curved earth projection avoids harsh pinching at horizon
		float proj_y = dir.y + 0.14;
		vec2 cloud_uv = (dir.xz / proj_y) * cloud_scale;
		vec2 wind_drift = vec2(TIME * cloud_speed, TIME * cloud_speed * 0.42);

		int octs = AT_CUBEMAP_PASS ? 3 : 5;
		float n_macro = cloud_fbm(cloud_uv * 0.55 + wind_drift, octs);
		float n_detail = cloud_fbm(cloud_uv * 1.65 - wind_drift * 1.35 + vec2(n_macro * 0.7), max(octs - 1, 2));
		float raw_cloud = mix(n_macro, n_detail, 0.34);

		float threshold = mix(0.78, 0.24, cloud_coverage);
		float cloud_mask = smoothstep(threshold, threshold + 0.32, raw_cloud);

		// Directional self-shadowing sample toward the sun for 3D volumetric cloud lighting
		vec2 sun_step = sun_dir.xz / max(abs(sun_dir.y) + 0.35, 0.35) * 0.14;
		float shadow_sample = cloud_fbm((cloud_uv + sun_step) * 0.55 + wind_drift, 3);
		float lit_depth = clamp((raw_cloud - shadow_sample) * 2.6 + 0.52, 0.0, 1.0);

		float silver_lining = pow(max(sun_cos, 0.0), 10.0) * (1.0 - cloud_mask * 0.55) * sun_vis;

		vec3 cloud_lit = mix(vec3(0.10, 0.13, 0.19), vec3(1.02, 0.99, 0.96), day_factor);
		cloud_lit = mix(cloud_lit, vec3(1.15, 0.62, 0.34), sunset_factor * 0.85);
		vec3 cloud_shadow = mix(vec3(0.025, 0.035, 0.055), vec3(0.30, 0.38, 0.48), day_factor);
		cloud_shadow = mix(cloud_shadow, vec3(0.28, 0.20, 0.26), sunset_factor * 0.75);

		vec3 cloud_col = mix(cloud_shadow, cloud_lit, lit_depth);
		cloud_col += sun_tint * silver_lining * 1.25;

		// Soft horizon fade so clouds dissolve seamlessly into marine haze
		float horizon_fade = smoothstep(0.005, 0.18, dir.y);
		float alpha = clamp(cloud_mask * cloud_density * horizon_fade, 0.0, 0.96);
		sky_col = mix(sky_col, cloud_col, alpha);
	}

	// Marine atmospheric horizon mist band
	float mist_band = exp(-abs(dir.y) * mix(16.0, 5.5, clamp(haze_strength + fog_overcast * 0.7, 0.0, 1.5)));
	sky_col = mix(sky_col, hor_col, mist_band * clamp(haze_strength + fog_overcast * 0.6, 0.0, 0.95));

	// Below-horizon ocean bounce color (for realistic lower-hemisphere reflections)
	if (dir.y < 0.0) {
		float down_t = smoothstep(0.0, -0.35, dir.y);
		vec3 deep_bounce = mix(ocean_ground_color * 0.35, ocean_ground_color, day_factor);
		sky_col = mix(hor_col, deep_bounce, down_t);
	}

	COLOR = sky_col * exposure_scale;
}

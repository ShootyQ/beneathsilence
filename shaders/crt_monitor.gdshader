shader_type spatial;
render_mode unshaded;

uniform sampler2D feed_texture : source_color, filter_linear;
uniform float instrument_brightness : hint_range(0.0, 1.0) = 1.0;
uniform float power_on : hint_range(0.0, 1.0) = 1.0;
uniform int display_mode = 0; // 0 = Low-Light Cyan/Mono, 1 = Night Vision Green, 2 = High-Contrast Amber/Thermal
uniform float snap_flash : hint_range(0.0, 1.0) = 0.0;
uniform float static_amount : hint_range(0.0, 1.0) = 0.08;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	// Subtle CRT barrel warp
	vec2 centered = UV * 2.0 - 1.0;
	vec2 warp = centered * (1.0 + dot(centered, centered) * 0.012);
	vec2 uv = warp * 0.5 + 0.5;

	// Rounded dark glass bezel edge
	float inside = step(0.0, uv.x) * step(uv.x, 1.0) * step(0.0, uv.y) * step(uv.y, 1.0);
	float vignette = clamp(1.0 - dot(centered, centered) * 0.14, 0.0, 1.0);

	if (power_on < 0.05 || inside < 0.5) {
		// Unpowered dark CRT glass
		float refl = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0) * 0.08;
		ALBEDO = vec3(0.015, 0.022, 0.024) + vec3(refl);
	} else {
		vec3 raw = texture(feed_texture, uv).rgb;
		float lum = dot(raw, vec3(0.299, 0.587, 0.114));

		vec3 graded;
		if (display_mode == 0) {
			// Vintage monochrome deep-sea CCTV with slight cyan-teal phosphor tint
			float boosted = pow(clamp(lum * 1.45, 0.0, 1.0), 0.85);
			graded = mix(vec3(0.03, 0.07, 0.08), vec3(0.76, 0.94, 0.90), boosted);
			graded = mix(graded, raw * 1.25, 0.28);
		} else if (display_mode == 1) {
			// Bright phosphor-green night vision amplifier for dark exploration
			float nv = pow(clamp(lum * 3.1 + 0.04, 0.0, 1.0), 0.72);
			graded = mix(vec3(0.01, 0.05, 0.02), vec3(0.45, 1.0, 0.52), nv);
		} else {
			// High-contrast thermal/edge inspection mode
			float hc = smoothstep(0.04, 0.65, lum * 2.2);
			graded = mix(vec3(0.04, 0.08, 0.16), vec3(1.0, 0.72, 0.25), hc);
			graded = mix(graded, vec3(1.0, 0.98, 0.92), smoothstep(0.75, 1.0, hc));
		}

		// Classic CRT horizontal scanlines + subtle rolling hum bar
		float scan = 0.98 + 0.02 * sin(uv.y * 240.0 * 3.14159);
		float hum_bar = 1.0 + 0.01 * sin(uv.y * 9.0 - TIME * 1.8);
		float grain = (hash12(floor(uv * vec2(textureSize(feed_texture, 0))) + fract(TIME * 37.0)) - 0.5) * static_amount;

		vec3 col = (graded * scan * hum_bar + vec3(grain)) * vignette * power_on;
		col = mix(col, vec3(0.95, 1.0, 0.98), snap_flash);
		ALBEDO = instrument_brightness * clamp(col, 0.0, 1.4);
	}
}

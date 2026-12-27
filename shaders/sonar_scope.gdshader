shader_type spatial;
render_mode unshaded;

uniform float instrument_brightness : hint_range(0.0, 1.0) = 1.0;
uniform float power_on : hint_range(0.0, 1.0) = 1.0;
uniform int sonar_mode = 2; // 0=Off, 1=Passive, 2=Active Auto, 3=Manual
uniform float sweep_angle = 0.0; // radians [0, TAU]
uniform float ping_ring_radius : hint_range(-0.2, 1.5) = -0.2;
uniform float sonar_gain : hint_range(0.0, 1.0) = 0.65;
uniform int blip_count = 0;
// Each blip: vec4(norm_x, norm_z, strength_0_to_1, kind_0terrain_1poi)
// norm_x = right (-1..+1), norm_z = forward (-1..+1 where -1 is top/ahead)
uniform vec4 blips[32];

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0; // (-1..+1), p.y = -1 is UP (ahead of sub)
	float r = length(p);

	if (r > 0.985) {
		ALBEDO = vec3(0.03, 0.035, 0.035);
	} else if (power_on < 0.05 || sonar_mode == 0) {
		float sheen = smoothstep(0.95, 0.3, r) * 0.035;
		ALBEDO = vec3(0.012, 0.025, 0.018) + vec3(sheen * 0.5, sheen, sheen * 0.7);
	} else {
		// Deep phosphor CRT glass background
		vec3 col = vec3(0.012, 0.052, 0.030) * (1.0 - r * 0.35);

		// Concentric range rings (4 rings)
		float ring_f = fract(r * 4.0);
		float rings = smoothstep(0.045, 0.0, min(ring_f, 1.0 - ring_f));
		// Crosshairs + 45 deg diagonals
		float cross_h = smoothstep(0.012, 0.0, abs(p.y));
		float cross_v = smoothstep(0.012, 0.0, abs(p.x));
		float diag1 = smoothstep(0.010, 0.0, abs(p.x - p.y) * 0.707) * 0.45;
		float diag2 = smoothstep(0.010, 0.0, abs(p.x + p.y) * 0.707) * 0.45;
		float grid = clamp(rings * 0.55 + max(cross_h, cross_v) * 0.45 + max(diag1, diag2), 0.0, 1.0);
		col += vec3(0.06, 0.36, 0.18) * grid;

		// Forward FOV indicator wedge (ahead = -Y in UV space)
		float ang_from_fwd = atan(p.x, -p.y); // 0 = straight ahead, [-PI, PI]
		float wedge_edge = smoothstep(0.022, 0.0, abs(abs(ang_from_fwd) - 0.52));
		col += vec3(0.08, 0.28, 0.16) * wedge_edge * 0.5;

		// Center submarine dot
		col += vec3(0.5, 1.0, 0.65) * smoothstep(0.042, 0.015, r);

		// Rotating active sweep line + phosphor persistence trail
		float pix_ang = mod(atan(p.x, -p.y) + 6.2831853, 6.2831853);
		float s_ang = mod(sweep_angle, 6.2831853);
		float delta_a = mod(s_ang - pix_ang + 6.2831853, 6.2831853);

		if (sonar_mode == 2 || sonar_mode == 3) {
			float trail_len = (sonar_mode == 2) ? 1.15 : 0.45;
			float trail = smoothstep(trail_len, 0.0, delta_a) * (1.0 - smoothstep(0.95, 0.985, r));
			float beam = smoothstep(0.032, 0.0, delta_a);
			col += vec3(0.06, 0.52, 0.22) * trail * 0.48;
			col += vec3(0.55, 1.0, 0.68) * beam * 0.95;
		}

		// Expanding active ping shockwave ring
		if (ping_ring_radius > 0.0 && ping_ring_radius < 1.15) {
			float pr = abs(r - ping_ring_radius);
			float ring_glow = smoothstep(0.048, 0.0, pr) * (1.0 - ping_ring_radius * 0.85);
			col += vec3(0.45, 1.0, 0.72) * ring_glow * 1.15;
		}

		// Real 3D sonar blips (terrain echoes in phosphor green, POIs/wrecks in bright amber-green)
		float gain_boost = 0.55 + sonar_gain * 0.95;
		for (int i = 0; i < 32; i++) {
			if (i >= blip_count) {
				break;
			}
			vec4 b = blips[i];
			float strength = b.z;
			if (strength <= 0.01) {
				continue;
			}
			vec2 bp = b.xy;
			float d = length(p - bp);
			float is_poi = b.w;
			float radius = mix(0.048, 0.072, is_poi);
			float dot_glow = exp(-(d * d) / (radius * radius * 0.35)) * strength * gain_boost;
			vec3 b_col = mix(vec3(0.28, 1.0, 0.46), vec3(0.95, 0.92, 0.32), is_poi);
			col += b_col * dot_glow;

			// Passive mode shows soft directional bearing arc for POIs
			if (sonar_mode == 1 && is_poi > 0.5) {
				float b_ang = mod(atan(bp.x, -bp.y) + 6.2831853, 6.2831853);
				float ad = abs(pix_ang - b_ang);
				ad = min(ad, 6.2831853 - ad);
				float arc = smoothstep(0.14, 0.0, ad) * smoothstep(0.12, 0.0, abs(r - 0.86));
				col += vec3(0.85, 0.82, 0.25) * arc * strength * 0.75;
			}
		}

		// Subtle gain-dependent sonar clutter noise & CRT scanlines
		float clutter = hash21(floor(p * 64.0) + floor(TIME * 12.0));
		float clutter_mask = smoothstep(0.94 - sonar_gain * 0.08, 1.0, clutter);
		col += vec3(0.08, 0.32, 0.16) * clutter_mask * sonar_gain * 0.55;

		float scan = 0.90 + 0.10 * sin(UV.y * 140.0 * 3.14159);
		float edge_fade = smoothstep(0.985, 0.90, r);
		ALBEDO = instrument_brightness * clamp(col * scan * edge_fade * power_on, 0.0, 1.5);
	}
}

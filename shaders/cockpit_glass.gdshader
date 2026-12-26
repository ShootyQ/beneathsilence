shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform sampler2D grime_texture : source_color, filter_linear_mipmap;
uniform float condensation : hint_range(0.0, 1.0) = 0.14;
uniform float glass_opacity : hint_range(0.0, 0.3) = 0.035;
uniform vec3 tint_color : source_color = vec3(0.65, 0.82, 0.88);

void fragment() {
	vec4 grime = texture(grime_texture, UV);
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.2);

	// Keep center glass razor-clear; show only delicate perimeter moisture when defogger is off
	float fog_alpha = grime.a * condensation * 0.55;
	float final_alpha = clamp(fog_alpha + glass_opacity * (0.25 + fresnel * 1.2), 0.0, 0.36);

	ALBEDO = mix(tint_color, grime.rgb, clamp(fog_alpha * 1.4, 0.0, 1.0));
	ROUGHNESS = 0.12;
	ALPHA = final_alpha;
}

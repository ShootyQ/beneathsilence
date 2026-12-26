shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled;

uniform sampler2D grime_texture : source_color, filter_linear_mipmap;
uniform float condensation : hint_range(0.0, 1.0) = 0.42;
uniform float glass_opacity : hint_range(0.0, 0.4) = 0.09;
uniform vec3 tint_color : source_color = vec3(0.55, 0.74, 0.78);

void fragment() {
	vec4 grime = texture(grime_texture, UV);
	float fresnel = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.0);

	float fog_alpha = grime.a * condensation;
	float final_alpha = clamp(fog_alpha + glass_opacity * (0.35 + fresnel * 1.4), 0.0, 0.72);

	ALBEDO = mix(tint_color, grime.rgb, clamp(fog_alpha * 1.5, 0.0, 1.0));
	ROUGHNESS = mix(0.08, 0.55, clamp(fog_alpha * 2.0, 0.0, 1.0));
	SPECULAR = 0.5;
	ALPHA = final_alpha;
}

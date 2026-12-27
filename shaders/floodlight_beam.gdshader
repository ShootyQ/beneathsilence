shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, unshaded;

// Volumetric submarine floodlight cone shader:
//   - Soft Fresnel silhouette fade (no hard cylinder borders)
//   - Smooth lamp-lens entry & exponential reach into dark deep water
//   - Subtle underwater Tyndall scatter shimmer (zero square particles)

uniform sampler2D scatter_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 beam_color : source_color = vec3(0.68, 0.90, 0.96);
uniform float beam_intensity : hint_range(0.0, 1.0) = 0.14;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	// CylinderMesh UV.y goes 0 (narrow lamp lens) -> 1 (wide far end)
	float along = clamp(UV.y, 0.0, 1.0);
	float lens_fade = smoothstep(0.0, 0.08, along);
	float dist_fade = pow(1.0 - along, 2.25);

	// Grazing-angle fade makes the cone look truly volumetric from the pilot seat
	float ndv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float fresnel = pow(clamp(ndv, 0.0, 1.0), 1.85);

	// Subtle murky water scatter shimmer drifting gently through the headlight beam
	vec2 s_uv = v_world_pos.xz * 0.11 + vec2(TIME * 0.025, -TIME * 0.018);
	float mist = mix(0.74, 1.26, texture(scatter_tex, s_uv).r);

	float alpha = lens_fade * dist_fade * fresnel * mist * beam_intensity;
	ALBEDO = beam_color * alpha;
	ALPHA = clamp(alpha, 0.0, 1.0);
}

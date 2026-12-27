shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// No texture or per-particle nodes; a soft disc with physically tiny sizes.
uniform vec3 field_center;
uniform float water_surface_y = 0.0;
uniform float strength = 0.4;
varying vec3 mote_world;
varying float mote_tint;

void vertex() {
	// Instance offsets are world-lattice seeds. Wrapping occurs only at the
	// invisible edge; particles don't look like dust glued to the camera.
	vec3 seed_pos = MODEL_MATRIX[3].xyz - field_center;
	vec3 drift = vec3(TIME * 0.075, sin(TIME * 0.36 + INSTANCE_CUSTOM.r * 6.28) * 0.24, TIME * 0.045);
	vec3 delta = mod(seed_pos + drift - field_center + vec3(24.0), vec3(48.0)) - vec3(24.0);
	mote_world = field_center + delta;
	vec3 view_center = (VIEW_MATRIX * vec4(mote_world, 1.0)).xyz;
	float size = mix(0.018, 0.060, INSTANCE_CUSTOM.g);
	VERTEX.xy *= size;
	MODELVIEW_MATRIX = mat4(
		vec4(1.0, 0.0, 0.0, 0.0), vec4(0.0, 1.0, 0.0, 0.0),
		vec4(0.0, 0.0, 1.0, 0.0), vec4(view_center, 1.0)
	);
	mote_tint = INSTANCE_CUSTOM.b;
}

void fragment() {
	float dist = length(CAMERA_POSITION_WORLD - mote_world);
	float near_fade = smoothstep(3.5, 7.0, dist);
	float far_fade = 1.0 - smoothstep(15.0, 22.0, dist);
	float water_fade = smoothstep(0.3, 2.0, water_surface_y - mote_world.y);
	float disc = 1.0 - smoothstep(0.05, 1.0, length(UV * 2.0 - 1.0));
	ALBEDO = mix(vec3(0.46, 0.72, 0.72), vec3(0.90, 0.88, 0.69), mote_tint);
	ALPHA = disc * disc * near_fade * far_fade * water_fade * strength * mix(0.16, 0.43, mote_tint);
}

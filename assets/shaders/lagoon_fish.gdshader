shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

varying vec3 v_world_pos;
varying float v_dorsal;

void vertex() {
	// Head at +Z (z=+0.16), forked tail at -Z (z=-0.18)
	float phase = INSTANCE_CUSTOM.x;
	float freq = max(INSTANCE_CUSTOM.y, 2.0);
	float turn = INSTANCE_CUSTOM.z;

	float body_t = clamp((0.14 - VERTEX.z) / 0.32, 0.0, 1.0);
	float swim_wave = sin(TIME * freq + phase - body_t * 4.2);
	float sway_amp = 0.012 + 0.048 * body_t * body_t;
	VERTEX.x += swim_wave * sway_amp + turn * body_t * body_t * 0.08;

	v_dorsal = clamp(NORMAL.y * 0.5 + 0.5, 0.0, 1.0);
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base_col = COLOR.rgb;
	// Subtle animated underwater caustic glint along the fish's dorsal ridge
	float c1 = sin(v_world_pos.x * 5.2 + v_world_pos.z * 3.7 + TIME * 2.1);
	float c2 = cos(v_world_pos.x * 3.8 - v_world_pos.z * 5.6 - TIME * 1.7);
	float shimmer = smoothstep(0.45, 0.98, (c1 * c2) * 0.5 + 0.5) * smoothstep(0.55, 0.95, v_dorsal);

	ALBEDO = base_col + vec3(0.18, 0.24, 0.22) * shimmer * 0.35;
	ROUGHNESS = 0.24;
	SPECULAR = 0.72;
	METALLIC = 0.12;
}

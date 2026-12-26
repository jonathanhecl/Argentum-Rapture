shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform vec3 base_color : source_color = vec3(1.0, 0.86, 0.34);
uniform vec3 mid_color : source_color = vec3(1.0, 0.42, 0.06);
uniform vec3 tip_color : source_color = vec3(0.92, 0.14, 0.02);
uniform float wake_intensity : hint_range(0.1, 3.0) = 1.15;
uniform float flow_speed : hint_range(0.5, 10.0) = 3.8;
uniform float ominous_intensity : hint_range(0.0, 1.0) = 0.0;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm_wake(vec2 p) {
	vec2 q = p;
	float v = 0.0;
	float amp = 0.52;
	for (int i = 0; i < 4; i++) {
		v += amp * value_noise(q);
		q *= 2.05;
		amp *= 0.5;
	}
	return v;
}

void fragment() {
	// QuadMesh UV.y: 1.0 at bottom (near sun), 0.0 at top (sky trail).
	float up_t = clamp(1.0 - UV.y, 0.0, 1.0);
	float speed = flow_speed * (1.0 + 0.65 * ominous_intensity);

	// Tapered flame plume envelope guaranteed to reach 0.0 before all quad borders.
	float base_fade = smoothstep(0.0, 0.14, up_t);
	float top_fade = smoothstep(0.98, 0.22, up_t);
	float half_w = mix(0.43, 0.13, pow(up_t, 0.85));

	// Lateral turbulent flutter makes the fiery plume lick and tear upward.
	float flutter = (fbm_wake(vec2(UV.x * 4.0, up_t * 3.5 - TIME * speed * 0.45)) - 0.5) * 0.14 * up_t;
	float x_norm = abs((UV.x - 0.5) + flutter) / max(half_w, 0.01);
	float side_fade = smoothstep(1.0, 0.16, x_norm);

	// Streaming atmospheric re-entry fire streaks rushing upward.
	float n1 = fbm_wake(vec2(UV.x * 9.0, up_t * 5.0 - TIME * speed));
	float n2 = fbm_wake(vec2(UV.x * 16.0 + 3.1, up_t * 9.0 - TIME * speed * 1.45));
	float streaks = smoothstep(0.24, 0.86, n1 * 0.62 + n2 * 0.38);

	// Color gradient from blazing gold-white near the sun to orange-crimson along the wake.
	vec3 col = mix(base_color, mid_color, smoothstep(0.05, 0.48, up_t));
	vec3 active_tip = mix(tip_color, vec3(0.98, 0.08, 0.01), ominous_intensity * 0.6);
	col = mix(col, active_tip, smoothstep(0.35, 0.92, up_t));

	float energy = wake_intensity * (1.0 + 0.55 * ominous_intensity);
	float alpha = clamp(base_fade * top_fade * side_fade * (0.28 + 0.88 * streaks) * energy, 0.0, 1.0);
	ALBEDO = col * alpha;
	ALPHA = alpha;
}

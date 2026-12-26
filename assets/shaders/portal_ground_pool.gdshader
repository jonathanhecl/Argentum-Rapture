shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform float surge : hint_range(0.0, 1.5) = 0.0;
uniform float proximity : hint_range(0.0, 1.0) = 0.0;
uniform float time_offset = 0.0;
uniform float pull_stretch : hint_range(0.0, 1.0) = 0.45;
uniform vec3 outer_color : source_color = vec3(0.10, 0.48, 1.0);
uniform vec3 core_color : source_color = vec3(0.92, 0.98, 1.0);

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(127.1, 311.7));
	q += dot(q, q + 41.3);
	return fract(q.x * q.y);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void fragment() {
	// UV.y > 0.5 corresponds to +Z (pulled side toward twin portal) when GroundEssence matches WormholeAxis yaw
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float forward_mask = smoothstep(0.0, 0.75, p.y);
	vec2 p_stretched = vec2(
		p.x * (1.0 + forward_mask * pull_stretch * 0.42),
		p.y * mix(1.0, 1.0 - pull_stretch * 0.46, forward_mask)
	);
	float r = length(p_stretched);
	float t = TIME + time_offset;

	// Soft radial boundary guaranteed to hit 0 before quad edges
	float quad_safe = smoothstep(0.97, 0.72, length(p));
	float outer_fade = smoothstep(0.95, 0.20, r) * quad_safe;
	float n = value_noise(p_stretched * 4.2 + vec2(0.0, -t * 0.55));

	// Bright icy twin-glint core directly beneath the portal throat
	vec2 glint_a = p_stretched - vec2(-0.075, 0.02);
	vec2 glint_b = p_stretched - vec2(0.075, -0.02);
	float twin_spark = exp(-dot(glint_a, glint_a) * 65.0) * (0.85 + 0.15 * sin(t * 4.2))
		+ exp(-dot(glint_b, glint_b) * 75.0) * (0.85 + 0.15 * cos(t * 3.7 + 1.2));
	float center_pool = exp(-r * r * 12.0);

	// Directional light ripples pulled from suction side (-Z) toward twin portal (+Z)
	float ripple_wave = 0.5 + 0.5 * sin(r * 20.0 - t * 3.6 - p.y * 3.2 + n * 2.2);
	float ripples = ripple_wave * smoothstep(0.92, 0.18, r) * smoothstep(0.08, 0.24, r) * quad_safe;

	// Soft forward wake along +Z pull axis
	float pull_wake = exp(-pow(p.x * 2.4, 2.0)) * smoothstep(-0.05, 0.32, p.y) * smoothstep(0.96, 0.35, p.y);

	float boost = 1.0 + surge * 1.15 + proximity * 0.30;
	vec3 col = outer_color * (outer_fade * 0.36 + ripples * 0.36 + pull_wake * 0.38)
		+ mix(outer_color, core_color, 0.72) * (center_pool * 0.72 + pull_wake * 0.25)
		+ core_color * twin_spark * 1.35;

	float alpha = clamp((outer_fade * 0.28 + ripples * 0.26 + pull_wake * 0.28 + center_pool * 0.55 + twin_spark * 0.85) * boost, 0.0, 1.0);
	ALBEDO = col * boost * 1.35;
	ALPHA = alpha;
}

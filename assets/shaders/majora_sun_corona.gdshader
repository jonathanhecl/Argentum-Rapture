shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform vec3 inner_color : source_color = vec3(1.0, 0.74, 0.22);
uniform vec3 outer_color : source_color = vec3(1.0, 0.32, 0.04);
uniform float corona_intensity : hint_range(0.1, 3.0) = 0.92;
uniform float ominous_intensity : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 centered = UV - vec2(0.5);
	float r = length(centered) * 2.0;
	float angle = atan(centered.y, centered.x);

	// Radial falloff guaranteed to reach 0.0 well inside the quad edges.
	float radial_mask = smoothstep(0.96, 0.30, r);
	float ring_boost = smoothstep(0.28, 0.48, r) * smoothstep(0.94, 0.48, r);

	float streak_a = 0.5 + 0.5 * sin(angle * 12.0 + TIME * 0.45);
	float streak_b = 0.5 + 0.5 * cos(angle * 24.0 - TIME * 0.32);
	float streaks = mix(0.68, 1.24, streak_a * 0.65 + streak_b * 0.35);
	float pulse = 0.92 + 0.08 * sin(TIME * 1.8);

	vec3 active_outer = mix(outer_color, vec3(0.95, 0.14, 0.02), ominous_intensity * 0.7);
	vec3 col = mix(inner_color, active_outer, clamp(r, 0.0, 1.0));

	float alpha = clamp((radial_mask * 0.42 + ring_boost * 0.58) * streaks * pulse * corona_intensity, 0.0, 1.0);
	ALBEDO = col * alpha;
	ALPHA = alpha;
}

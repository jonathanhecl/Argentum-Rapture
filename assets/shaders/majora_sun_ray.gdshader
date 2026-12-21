shader_type spatial;
render_mode fog_disabled, cull_disabled;

uniform vec3 root_color : source_color = vec3(1.0, 0.9, 0.38);
uniform vec3 tip_color : source_color = vec3(1.0, 0.28, 0.04);
uniform float emission_energy : hint_range(0.5, 4.0) = 1.45;
uniform float wave_speed : hint_range(0.0, 8.0) = 2.2;
uniform float wave_amp : hint_range(0.0, 0.2) = 0.035;
uniform float ominous_intensity : hint_range(0.0, 1.0) = 0.0;

void vertex() {
	float tip_weight = clamp(UV.y, 0.0, 1.0);
	float phase = VERTEX.x * 4.5 + VERTEX.y * 4.5;
	float spd = wave_speed * (1.0 + 0.45 * ominous_intensity);
	float amp = wave_amp * (1.0 + 0.90 * ominous_intensity);
	float sway = sin(TIME * spd + phase) * amp * tip_weight * tip_weight;
	VERTEX.z += sway;
	VERTEX.x += cos(TIME * spd * 0.8 + phase) * sway * 0.45;
}

void fragment() {
	float t = clamp(UV.y, 0.0, 1.0);
	vec3 active_tip = mix(tip_color, vec3(0.95, 0.12, 0.02), ominous_intensity * 0.65);
	vec3 grad_col = mix(root_color, active_tip, pow(t, 0.85));
	float shimmer = 0.90 + 0.14 * sin(TIME * 3.1 - t * 6.0 + UV.x * 8.0);

	ALBEDO = grad_col * 0.22;
	ROUGHNESS = 0.35;
	EMISSION = grad_col * emission_energy * shimmer * (1.0 + 0.25 * ominous_intensity);
}

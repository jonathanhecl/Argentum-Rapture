shader_type spatial;
render_mode unshaded, fog_disabled, blend_add, depth_draw_never, cull_disabled;

uniform float surge : hint_range(0.0, 1.5) = 0.0;
uniform float proximity : hint_range(0.0, 1.0) = 0.0;
uniform float time_offset = 0.0;

uniform vec3 outer_color : source_color = vec3(0.08, 0.52, 1.0);
uniform vec3 core_color : source_color = vec3(0.95, 0.99, 1.0);

uniform vec3 cutout_target_pos = vec3(0.0);
uniform vec3 cutout_camera_pos = vec3(0.0);
uniform float cutout_active = 0.0;
uniform float cutout_inner_radius = 1.10;
uniform float cutout_outer_radius = 1.45;

float compute_cutout_visibility(vec3 world_pos) {
	if (cutout_active <= 0.001) {
		return 1.0;
	}
	float base_vis = mix(1.0, 0.22, cutout_active);
	vec3 cam_to_target = cutout_target_pos - cutout_camera_pos;
	float cam_dist = length(cam_to_target);
	if (cam_dist <= 0.15) {
		return base_vis;
	}
	vec3 ray_dir = cam_to_target / cam_dist;
	float proj = dot(world_pos - cutout_camera_pos, ray_dir);
	if (proj <= 0.0 || proj >= cam_dist - 0.08) {
		return base_vis;
	}
	float depth_mask = 1.0 - smoothstep(cam_dist - 0.45, cam_dist - 0.10, proj);
	vec3 perp = (world_pos - cutout_camera_pos) - ray_dir * proj;
	float projected_dist = length(perp) * (cam_dist / max(proj, 0.35));
	float radial_mask = 1.0 - smoothstep(cutout_inner_radius, cutout_outer_radius, projected_dist);
	float circle_clear = depth_mask * radial_mask * cutout_active;
	return clamp(base_vis * (1.0 - circle_clear), 0.0, 1.0);
}

void vertex() {
	float t = TIME * 2.1 + time_offset;
	float pull_u = clamp((UV.y - 0.38) / 0.62, 0.0, 1.0);
	VERTEX.z += pow(pull_u, 1.35) * (0.20 * (1.0 + 0.14 * sin(t * 2.1) + 0.25 * proximity + 0.55 * surge));
	VERTEX.xy *= mix(1.0, 0.88 - 0.10 * proximity - 0.14 * surge, smoothstep(0.38, 1.0, UV.y));
}

void fragment() {
	float t = TIME * (1.85 + surge * 0.85) + time_offset;

	// Soft across-ribbon profile and tapered suction/tip fades
	float cross_fade = pow(max(0.0, sin(UV.x * 3.14159265)), 1.7);
	float tip_fade = smoothstep(0.0, 0.14, UV.y) * smoothstep(1.0, 0.82, UV.y);

	// Bright comet pulses racing continuously from suction mouth (0) -> throat -> pulled tip (1)
	float pulse_a = pow(0.5 + 0.5 * sin(UV.y * 16.0 - t * 4.8), 3.0);
	float pulse_b = pow(0.5 + 0.5 * sin(UV.y * 26.0 - t * 6.9 + 1.9), 4.0);
	float stream = 0.24 + 0.72 * pulse_a + 0.55 * pulse_b;

	// Extra glow passing through the oval throat waist
	float throat_boost = 1.0 + 0.75 * exp(-pow((UV.y - 0.40) / 0.10, 2.0));

	vec3 col = mix(outer_color, core_color, clamp(pulse_a * 0.65 + pulse_b * 0.55, 0.0, 1.0));
	float boost = (1.15 + surge * 1.1 + proximity * 0.3) * throat_boost;
	float alpha = clamp(cross_fade * tip_fade * stream * 0.85, 0.0, 1.0);

	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float vis = compute_cutout_visibility(world_pos);
	ALBEDO = col * alpha * boost * 1.6 * vis;
	ALPHA = alpha * vis;
}

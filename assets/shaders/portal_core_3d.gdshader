shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never, cull_disabled;

uniform float surge : hint_range(0.0, 1.5) = 0.0;
uniform float proximity : hint_range(0.0, 1.0) = 0.0;
uniform float time_offset = 0.0;

uniform vec3 outer_color : source_color = vec3(0.04, 0.36, 1.0);
uniform vec3 mid_color : source_color = vec3(0.20, 0.74, 1.0);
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

varying float v_r;
varying float v_angle;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(234.34, 435.345));
	q += dot(q, q + 34.23);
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

float fbm(vec2 p) {
	vec2 q = p;
	float sum = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.8, -0.6), vec2(0.6, 0.8));
	for (int i = 0; i < 4; i++) {
		sum += amp * value_noise(q);
		q = rot * q * 2.05 + vec2(11.3, -7.7);
		amp *= 0.5;
	}
	return sum;
}

void vertex() {
	float t = TIME * 1.6 + time_offset;
	v_angle = UV.x * 6.2831853;
	v_r = UV.y;

	// Pull central singularity apex forward (+Z) toward the linked twin portal
	float center_pull = pow(max(0.0, 1.0 - v_r), 1.6);
	float pulse = 0.08 * sin(t * 2.1) + 0.12 * proximity + 0.24 * surge;
	VERTEX.z += center_pull * pulse;
}

void fragment() {
	float t = TIME * 1.55 + time_offset;
	float swirl_a = v_angle - log(max(v_r, 0.06)) * 2.5 - t * (1.7 + surge * 0.7);
	vec2 swirl_dir = vec2(cos(swirl_a), sin(swirl_a));

	float n1 = fbm(swirl_dir * (1.8 + v_r * 2.2) + vec2(t * 0.25, -t * 0.35));
	float n2 = fbm(swirl_dir * 4.2 + vec2(n1 * 1.5, -t * 0.6));

	// Pulsing central white-cyan heart singularity
	float center_spark = exp(-pow(v_r / (0.24 + 0.05 * surge + 0.02 * sin(t * 3.4)), 2.0));
	float center_bloom = exp(-pow(v_r / 0.48, 2.0));
	float rim_blend = smoothstep(1.0, 0.74, v_r);

	vec3 col = mix(outer_color * 0.75, mid_color * 1.15, smoothstep(0.28, 0.78, n1));
	col = mix(col, core_color, smoothstep(0.55, 0.88, n2) * 0.55);
	col = mix(col, core_color, clamp(center_bloom * 0.52 + center_spark * 0.98, 0.0, 1.0));

	float hdr = mix(1.05, 2.65 + surge * 1.2, clamp(center_spark + n2 * 0.3, 0.0, 1.0));
	ALBEDO = col * hdr * (1.0 + surge * 0.75 + proximity * 0.22);

	// Translucent swirling vortex windows so the world softly shows through
	float mist_alpha = mix(0.36, 0.76, n1 * 0.65 + n2 * 0.35);
	float alpha = max(mist_alpha, center_spark * 0.96) * rim_blend;
	vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float vis = compute_cutout_visibility(world_pos);
	ALPHA = clamp(alpha, 0.0, 0.95) * vis;
}
